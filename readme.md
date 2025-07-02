# AKS Node Autoprovisioner

## Quickstart

```powershell
# invokte setup
.\setup.ps1

# deploy the workload
kubectl apply -f .\workload.yaml
```

## [NodePool](https://karpenter.sh/docs/concepts/nodepools/)

In a default NAP cluster, there are two `NodePool` resources created: "default" and "system-surge". The "default" node pool is the standard pool created for general purpose pods and "system-surge" is for only the system pool. NodePool defines the broader provisioning strategy, including constraints on where and how nodes should be created.

## [NodeClass](https://karpenter.sh/docs/concepts/nodeclasses/) (AKSNodeClass)

NodeClass (AKSNodeClass in Azure) defines the specific attributes of the nodes that can be created. This includes details like VM size, OS image, disk size, etc. It is referenced by the NodePool. Multiple NodePools may point to the same NodeClass.

## [NodeClaim](https://karpenter.sh/docs/concepts/nodeclaims/)

Manages the lifecycle of the underlying node on the cloud provider. 

### Differences
- Disruption budget:
    - **default** - 100%
    - **system-surge** - 10%
- `nodeClassRef`: 
    - **default** - "default"
    - **system-surge** - "system-surge"

These `NodeClass` references are actually for type `AKSNodeClass` (in Azure) which is provider-specific and tells Karpenter how to provision the VMs. 

## Notes/Observations
- The system node pool cannot be deleted.
- The default node pool(s) don't expand, but will leverage NAP for expanding the system and user node pools.
- Taint added to the system node pool are optional - as this will force the workload onto the NAP pools
- Parameters `--network-plugin-mode overlay` and `--network-dataplane cilium` are not required, as these were previously a constraint while in public preview.
- NAP does not require a specific Linux OS SKU (e.g., `AzureLinux`)