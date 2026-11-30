# Homelab — Proxmox + K3s

Terraform and cloud-init provision a highly available K3s cluster on Proxmox VE.

The example topology is:

- Three `mixed` management nodes running the embedded-etcd control plane
- Two larger `apps` worker nodes
- Static dual-homed networking: an external VLAN and a private cluster network
- kube-vip-managed Kubernetes API and Traefik ingress VIPs
- Traefik enabled without K3s ServiceLB
- Enforced `mgmt`/`apps` node pools using labels and taints
- Secrets encryption at rest, SSD-backed disks, and worker memory ballooning

All committed addresses, domains, and hostnames are documentation placeholders. Real environment values belong only in the gitignored `terraform.tfvars`; Terraform state, plans, kubeconfigs, and planning notes are also ignored.

## Quickstart

```sh
cd terraform/environments/homelab
cp terraform.tfvars.example terraform.tfvars
$EDITOR terraform.tfvars
terraform init
terraform validate
terraform test
terraform plan
```

Review the plan before applying. The cluster uses a staged bootstrap: create the bootstrap server first, verify the kube-vip API VIP, then add the remaining servers and workers. See the [implementation runbook](docs/implementation.md) for the full procedure, Proxmox prerequisites, verification, and kubeconfig retrieval.

## Documentation

- [Architecture and Mermaid diagrams](docs/design.md)
- [Topology, scope, and roadmap](docs/plan.md)
- [Deployment and operations runbook](docs/implementation.md)

## Repository layout

```text
.
├── docs/                    # architecture and operations documentation
└── terraform/
    ├── cloud-init/          # K3s cloud-config rendered per node
    ├── manifests/           # kube-vip and Traefik cluster manifests
    ├── modules/
    │   ├── proxmox-image/   # cloud image download
    │   └── proxmox-vm/      # Cloud-Init VM + cloud-init snippet
    └── environments/
        └── homelab/
            ├── main.tf
            ├── variables.tf / locals.tf / outputs.tf
            ├── tests/
            └── terraform.tfvars.example
```

## Requirements

- Terraform >= 1.10
- Proxmox VE 8.x or 9.x with API access and SSH access for snippet uploads
- A cloud image datastore supporting `import`
- A datastore supporting `snippets`
- Reserved static node addresses and VIPs outside the external DHCP pool
- DNS records for the API and ingress VIPs if name-based access is required
