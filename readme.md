# AKS Node Auto Provisioning

This example deploys an AKS cluster in West US 3 with Node Auto Provisioning (NAP) and Cluster Autoscaler (CAS) running side by side. It uses separate pools and scheduling rules so the two autoscalers do not respond to the same pending pods.

## Quickstart

```powershell
# create the cluster and node pools
.\setup.ps1

# deploy the NAP and CAS workloads
kubectl apply -f .\workload-nap.yaml
kubectl apply -f .\workload-cas.yaml
```

The setup commands are unconditional. Rerunning the script can produce expected errors for resources that already exist; later commands continue unless Azure is still processing an earlier operation.

## Node Pools

### NAP creation flags

- `--node-provisioning-mode Auto` enables NAP and its managed Karpenter controller for the cluster. Setting it to `Manual` disables NAP.
- `--node-provisioning-default-pools None` prevents AKS from creating the standard `default` and `system-surge` Karpenter NodePools and their backing AKSNodeClasses. A custom NodePool therefore cannot reference `AKSNodeClass/default`; it must define and reference its own AKSNodeClass. The default value, `Auto`, creates the standard NAP resources.

With automatic NAP pools enabled, AKS normally creates two Karpenter [`NodePool`](https://karpenter.sh/docs/concepts/nodepools/) resources:

- `default` provisions general-purpose Linux nodes.
- `system-surge` provisions additional capacity for system workloads.

This setup uses `--node-provisioning-default-pools None` because CAS coexistence does not support those automatic pools. It creates these pools instead:

- `linux` is a custom Karpenter NodePool and AKSNodeClass defined in `nodepool-linux.yaml`. It provisions on-demand, AMD64 Ubuntu nodes.
- `casnodepool` is a standard Linux AKS node pool managed by CAS. It uses `Standard_D2s_v5`, is eligible for zones 1, 2, and 3, starts with one node, and can scale to three nodes.
- `win01` is a standard AKS Windows node pool backed by a Virtual Machine Scale Set. It contains one `Standard_D2s_v5` node and is not managed by Karpenter.

### Linux SKU allowlist

`nodepool-linux.yaml` restricts the `linux` NodePool to these six West US 3 SKUs:

- `Standard_D2as_v5`
- `Standard_D4as_v5`
- `Standard_D8as_v5`
- `Standard_D2s_v5`
- `Standard_D4s_v5`
- `Standard_D8s_v5`

### Workload placement

`workload-nap.yaml` requires `karpenter.sh/nodepool: linux` and tolerates only `autoscaling.azure.com/nap-block=true:NoSchedule`. Its six replicas use a required zone spread with `maxSkew: 1`, preferred pod anti-affinity by hostname, and best-effort hostname spreading.

`workload-cas.yaml` selects `agentpool: casnodepool` and tolerates only `autoscaling.azure.com/cas-block=true:NoSchedule`. It applies the same zone and hostname spread rules to the CAS workload. The separate pool selectors and tolerations prevent both autoscalers from responding to the same pending pods.

Both workloads use `topology.kubernetes.io/zone` with `whenUnsatisfiable: DoNotSchedule`, so pod counts across available zones cannot differ by more than one. The pool's `--zones 1 2 3` setting makes those zones eligible but does not guarantee that AKS creates one node in each zone.

### Cluster Autoscaler

The setup script registers the `Microsoft.ContainerService/AllowClusterAutoscalerAndNAP` subscription feature and creates the cluster with automatic NAP pools disabled. This feature is intended for migration scenarios; running both scalers indefinitely can cause unpredictable scaling unless their workloads are isolated.

`casnodepool` has the taint `autoscaling.azure.com/cas-block=true:NoSchedule`, while the custom NAP NodePool has `autoscaling.azure.com/nap-block=true:NoSchedule`. Workloads intended for either pool must tolerate only that pool's taint. These mutually exclusive scheduling rules prevent CAS and NAP from responding to the same pending pods.

## Karpenter Resources

An Azure [`AKSNodeClass`](https://karpenter.sh/docs/concepts/nodeclasses/) defines provider-specific node settings such as the OS image and disk configuration. A NodePool references an AKSNodeClass and adds scheduling, capacity, and disruption requirements.

A [`NodeClaim`](https://karpenter.sh/docs/concepts/nodeclaims/) represents a node requested by Karpenter. Its labels show the selected VM SKU, zone, capacity type, and owning NodePool.

Because automatic NAP pools are disabled, `AKSNodeClass/default` does not exist. `nodepool-linux.yaml` therefore defines an Ubuntu `AKSNodeClass/linux`, and the custom `NodePool/linux` references it. If the NodePool references `default` instead, it reports `NodeClassNotFound` and cannot create NodeClaims.

## Consolidation

Karpenter replaces nodes during consolidation only when the replacement is strictly cheaper and satisfies all workload and topology constraints. Within the same VM family, two D2s VMs cost roughly the same as one D4s VM. Equal cost is not cheaper, so Karpenter does not consolidate two D2s nodes into one D4s node solely to reduce node count. Pricing differences across SKU families can change the decision.

## Verify Behavior

View all pools and node placement:

```powershell
az aks nodepool list -g rg-aks-nap --cluster-name napcluster -o table
kubectl get nodepools,nodeclaims,aksnodeclasses
kubectl get nodes -L agentpool,karpenter.sh/nodepool,topology.kubernetes.io/zone
```

Stream Karpenter events to observe scaling and consolidation decisions:

```powershell
kubectl get events -A --watch `
    --field-selector involvedObject.apiVersion=karpenter.sh/v1
```

Watch NodeClaims and the VM SKU and zone selected for each node:

```powershell
kubectl get nodeclaims --watch `
    -o custom-columns='NAME:.metadata.name,SKU:.metadata.labels.node\.kubernetes\.io/instance-type,ZONE:.metadata.labels.topology\.kubernetes\.io/zone,READY:.status.conditions[-1].status'
```

## Notes

- The AKS system node pool cannot be deleted.
- The system pool is tainted with `CriticalAddonsOnly=true:NoSchedule`, which keeps both sample workloads on their intended user pools.
- NAP does not require a specific Linux OS SKU such as Azure Linux.
- `--network-plugin-mode overlay` and `--network-dataplane cilium` are not required for NAP.