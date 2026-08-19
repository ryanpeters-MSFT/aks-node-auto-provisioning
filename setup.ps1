$cluster = "napcluster"
$group = "rg-aks-nap"
$location = "westus3"
$vnet = "vnet-aks-nap-westus3"
$nodeSubnet = "snet-aks-nodes"
$windowsPool = "win01"
$casPool = "casnodepool"
$casNapFeature = "AllowClusterAutoscalerAndNAP"

# allow CAS and NAP to run side by side
az feature register --namespace Microsoft.ContainerService -n $casNapFeature
do {
    Start-Sleep -Seconds 10
    $featureState = az feature show --namespace Microsoft.ContainerService -n $casNapFeature --query properties.state -o tsv
} until ($featureState -eq "Registered")
az provider register --namespace Microsoft.ContainerService

# create the group
az group create -n $group -l $location

# create the network
az network vnet create -g $group -n $vnet -l $location --address-prefixes 10.0.0.0/16
$nodeSubnetId = az network vnet subnet create -g $group --vnet-name $vnet -n $nodeSubnet `
    --address-prefixes 10.0.0.0/22 `
    --query id `
    -o tsv

# create the cluster (with taints)
az aks create -n $cluster -g $group -l $location `
    --node-provisioning-mode auto `
    --node-provisioning-default-pools None `
    -c 1 `
    --network-plugin azure `
    --vnet-subnet-id $nodeSubnetId `
    --service-cidr 10.1.0.0/16 `
    --dns-service-ip 10.1.0.10 `
    --max-pods 250 `
    --node-resource-group "$group-infra" `
    --nodepool-taints CriticalAddonsOnly=true:NoSchedule

# get credentials
az aks get-credentials -n $cluster -g $group --overwrite-existing

# use only custom NAP node pools when CAS and NAP coexist
kubectl apply -f "$PSScriptRoot\nodepool-linux.yaml"

# create a fixed-size Windows VMSS node pool
az aks nodepool add -n $windowsPool -g $group --cluster-name $cluster `
    -c 1 `
    --node-vm-size Standard_D2s_v5 `
    --os-type Windows `
    --mode User `
    --vnet-subnet-id $nodeSubnetId

# create a Linux node pool managed by Cluster Autoscaler
az aks nodepool add -n $casPool -g $group --cluster-name $cluster `
    -c 1 `
    --node-vm-size Standard_D2s_v5 `
    --os-type Linux `
    --mode User `
    --zones 1 2 3 `
    --vnet-subnet-id $nodeSubnetId `
    --enable-cluster-autoscaler `
    --min-count 1 `
    --max-count 3 `
    --node-taints autoscaling.azure.com/cas-block=true:NoSchedule
