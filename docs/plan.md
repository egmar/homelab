# Plan

## Goal

Run a K3s homelab with a highly available control plane, direct IP-based API access, kube-vip API/ingress VIPs, separated management and application workloads, and predictable Terraform/cloud-init provisioning.

## Current topology

| Pool | Nodes | Role | Resources | Scheduling |
|---|---|---|---|---|
| mgmt | `k3s-server-01..03` | 3× mixed control-plane/etcd | 2 vCPU, 4 GB, 32 GB each | `node-pool=mgmt:NoSchedule` |
| apps | `k3s-agent-01..02` | 2× workers | 6 vCPU, 16 GB, 48 GB each | `node-pool=apps`, no taint |

All VMs currently run on `pve1` (32 CPU / 60 GB). This is VM-level HA, not physical-host HA.

Network layout:

- `net0` — external VLAN via `vmbr1`, static IPv4 `.20–.24` with gateway `192.0.2.1`, ingress/egress and kube-vip ARP.
- `net1` — Proxmox SDN vnet `internal`, static `198.51.100.0/24`, K3s node/etcd traffic.
- API VIP — `192.0.2.100` (`k8s.lab.example.com`).
- Ingress VIP — `192.0.2.101` (`*.apps.lab.example.com`).

The node block `.20–.24` and both VIPs `.100/.101` must be excluded from the external DHCP pool. The API and ingress share the kube-vip DaemonSet but use separate addresses.

## Implemented scope

1. Reusable Proxmox image and VM modules with SSD disks and optional memory ballooning.
2. Three-server embedded-etcd HA, direct API DNS, kube-vip API VIP, and kube-vip-managed Traefik ingress VIP.
3. Three management servers plus two larger app workers, with enforced mgmt/app scheduling separation.
4. IPv4-only cluster networking; K3s pinned to `v1.37.2+k3s1`.
5. Secrets encryption at rest, ServiceLB disabled, and kube-vip manifests seeded through cloud-init.
6. Mocked Terraform tests and a staged deployment/verification runbook.
7. Mermaid diagrams for architecture, bootstrap, and API/ingress paths.

## Non-goals (for now)

- Kubernetes/IPv6 dual-stack or kube-vip IPv6 VIPs.
- Physical-host HA across multiple Proxmox nodes.
- Certificate automation/cert-manager; Traefik uses its default certificate for HTTPS for now.
- ArgoCD/GitOps, shared storage, off-site backups, remote state, and CI/CD.
- Automatic day-2 rewrites of guest configuration or embedded-etcd member replacement.

## Roadmap

| Phase | What |
|---|---|
| 1 | Image + VM modules and initial K3s server |
| 2 | Three-server embedded-etcd HA |
| 3 | Kube-vip API/ingress VIPs, worker pool, secrets encryption, node-pool isolation |
| 4 | Certificate management and application onboarding |
| 5 | Multi-host placement, off-host backups, monitoring |

## Success criteria

- `terraform validate` and `terraform test` pass.
- A staged apply creates the bootstrap server first, then joins the remaining servers and workers after the API VIP is live.
- Three control-plane/etcd nodes and two app workers are `Ready`; mgmt nodes carry `node-pool=mgmt:NoSchedule`.
- `k8s.lab.example.com` and `https://192.0.2.100:6443` reach the API without a tunnel.
- `kubectl -n kube-system get svc traefik` exposes `192.0.2.101`; an app can be reached through `*.apps.lab.example.com`.
- Deleting the active kube-vip pod or losing its node moves both VIPs to another mgmt node.
- A final `terraform plan` reports no drift.
