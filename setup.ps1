$cluster = "napcluster"
$group = "rg-aks-nap"

# create the group
az group create -n $group -l eastus2

# create the cluster (with taints)
az aks create -n $cluster -g $group `
    --node-provisioning-mode auto `
    -c 1 `
    --os-sku AzureLinux `
    --network-plugin azure `
    --network-plugin-mode overlay `
    --network-dataplane cilium `
    --node-resource-group "$group-infra" `
    --nodepool-taints CriticalAddonsOnly=true:NoSchedule

# get credentials
az aks get-credentials -n $cluster -g $group --overwrite-existing