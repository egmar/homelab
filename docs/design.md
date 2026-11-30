# Design

All addresses, domains, and hostnames in the committed documentation are placeholders. The examples use RFC 5737 documentation ranges (`192.0.2.0/24`, `198.51.100.0/24`, `203.0.113.0/24`) and the reserved `lab.example.com` domain. Real environment values belong only in the gitignored `terraform.tfvars`.

## Architecture

```mermaid
flowchart TB
  subgraph LAN["external VLAN — 192.0.2.0/24"]
    Clients["kubectl clients"]
    Browsers["ingress clients"]
    APIVIP["API VIP<br/>192.0.2.100"]
    INGVIP["Ingress VIP<br/>192.0.2.101"]
  end

  subgraph HOST["pve1 — 32 CPU / 60 GB"]
    VMBR1["vmbr1"]
    INTERNAL["SDN vnet internal<br/>198.51.100.0/24"]

    subgraph MGMT["mgmt pool — node-pool=mgmt / NoSchedule"]
      S1["k3s-server-01<br/>2 vCPU / 4 GB"]
      S2["k3s-server-02<br/>2 vCPU / 4 GB"]
      S3["k3s-server-03<br/>2 vCPU / 4 GB"]
      KV["kube-vip DaemonSet"]
    end

    subgraph APPS["apps pool — node-pool=apps"]
      W1["k3s-agent-01<br/>6 vCPU / 16 GB"]
      W2["k3s-agent-02<br/>6 vCPU / 16 GB"]
      TR["Traefik"]
    end
  end

  Clients -->|":6443"| APIVIP
  Browsers -->|":80 / :443"| INGVIP
  APIVIP --> KV
  INGVIP --> KV
  KV --> TR
  KV --> S1
  S1 --> INTERNAL
  S2 --> INTERNAL
  S3 --> INTERNAL
  W1 --> INTERNAL
  W2 --> INTERNAL
  S1 --> VMBR1
  S2 --> VMBR1
  S3 --> VMBR1
  W1 --> VMBR1
  W2 --> VMBR1
```

Each VM has two NICs. `net0` is on `vmbr1` and uses a static external address from the reserved `192.0.2.20–.24` block with gateway `192.0.2.1`; this removes DHCP/MAC churn and carries egress plus kube-vip ARP traffic. `net1` is on the Proxmox SDN vnet `internal` and carries the static `198.51.100.0/24` K3s address with no gateway. The full `.20–.24` block plus `.100/.101` VIPs must be excluded from external DHCP.

The API VIP and ingress VIP are separate addresses. Kube-vip runs only on the three management nodes and owns both. Traefik runs on the apps pool and receives its ingress VIP through the `kube-vip.io/loadbalancerIPs` Service annotation. K3s ServiceLB is disabled so two controllers never fight over LoadBalancer addresses.

## Layout

```
terraform/
├── cloud-init/
│   └── k3s-node.yaml              # cloud-config rendered per node
├── manifests/
│   ├── kube-vip-rbac.yaml
│   ├── kube-vip-daemonset.yaml.tftpl
│   └── traefik-config.yaml.tftpl
├── modules/
│   ├── proxmox-image/
│   └── proxmox-vm/
└── environments/
    └── homelab/
        ├── main.tf
        ├── variables.tf / locals.tf / outputs.tf
        ├── tests/
        └── terraform.tfvars.example
```

## Execution

```sh
cd terraform/environments/homelab
terraform init
terraform validate
terraform test
terraform plan
terraform apply
```

State is local and gitignored. The `bpg/proxmox` provider is constrained to `~> 0.123` so routine initialization does not introduce unreviewed 0.x schema changes.

## Role and node pools

| Role | K3s mode | Pool | Taint | Purpose |
|---|---|---|---|---|
| `mixed` | `server` | `mgmt` | `node-pool=mgmt:NoSchedule` | Embedded etcd/control plane; only explicitly tolerating management add-ons |
| `worker` | `agent` | `apps` | none | General workloads; Traefik ingress |
| `master` | `server --disable-agent` | `mgmt` | `node-pool=mgmt:NoSchedule` | Experimental single-node control-plane-only mode |

The deployed topology is three `mixed` servers and two workers. Labels communicate intent, but the taint is what enforces separation. Kube-vip tolerates mgmt. Traefik selects apps. A management add-on such as cert-manager must explicitly set `nodeSelector: { node-pool: mgmt }` and tolerate `node-pool=mgmt:NoSchedule`.

K3s built-in add-ons that do not tolerate the custom taint run on app workers. This is intentional: worker failure reduces ingress/DNS capacity but does not remove the API or etcd quorum.

## K3s bootstrap and kube-vip lifecycle

```mermaid
sequenceDiagram
  autonumber
  participant TF as Terraform
  participant PVE as Proxmox
  participant CI as cloud-init
  participant S1 as k3s-server-01
  participant KV as kube-vip
  participant S23 as servers 02/03
  participant W as agent nodes

  TF->>PVE: create server-01 only
  PVE->>CI: boot server-01
  CI->>S1: write K3s config and manifests
  CI->>S1: install K3s (cluster-init)
  S1->>KV: auto-apply kube-vip manifests
  KV-->>S1: advertise API VIP 192.0.2.100
  TF->>PVE: create servers 02/03 and workers
  PVE->>CI: boot remaining nodes
  CI->>S23: wait for API VIP, then join
  CI->>W: wait for API VIP, then join
  W-->>KV: Traefik LoadBalancer gets ingress VIP 192.0.2.101
```

Cloud-init writes three YAML files into `/var/lib/rancher/k3s/server/manifests/` only on management nodes:

- `00-kube-vip-rbac.yaml`
- `10-kube-vip-daemonset.yaml`
- `20-traefik-config.yaml`

K3s applies this directory after the API starts. The objects are persisted in etcd, so kube-vip is a normal cluster DaemonSet after first boot. Cloud-init is only the initial delivery mechanism. If the VIP version/address or manifest changes later, update the source manifests and apply them with `kubectl apply`; changing the Terraform snippet alone does not rewrite a running guest's files. Rebuilding the management VMs is the other clean path.

The bootstrap server does not join a VIP that does not exist yet: it starts with `cluster-init` and a local advertise address. Kube-vip then publishes `.230`. Only the joining servers and workers use the VIP registration URL. The API certificate includes the VIP, API DNS name, internal node IPs, hostnames, and FQDNs.

## API and ingress access

```mermaid
flowchart LR
  K["kubectl / CI"] -->|"k8s.lab.example.com:6443"| A["API VIP<br/>192.0.2.100"]
  A --> API["kube-apiserver"]
  B["browser"] -->|"*.apps.lab.example.com:80/443"| I["Ingress VIP<br/>192.0.2.101"]
  I --> T["Traefik"]
  T --> P["application pods on apps nodes"]
```

Required DNS records, created outside Terraform:

- `k8s.lab.example.com` → `192.0.2.100`
- `*.apps.lab.example.com` → `192.0.2.101`

The node block `.20–.24` and both VIPs must be reserved outside the external DHCP pool. `https://192.0.2.100:6443` is also valid before DNS exists because the IP is in the API certificate. The old node FQDN remains a temporary fallback. Cert-manager/certificate automation is not part of this phase; Traefik HTTPS uses its default certificate until ingress TLS is configured.

## Compute and networking

Control planes use 2 vCPU/4 GB. Workers use 6 vCPU/16 GB, a 48 GB thin disk, and a Proxmox balloon floor of 4 GB (`memory.floating`). Servers keep memory fixed for etcd stability. The final allocation is 18 vCPU and 44 GB, leaving headroom on the 32-CPU/60-GB host.

The VM CPU model is `host`, but vCPUs are time-sliced scheduling entitlements, not pinned cores. Use a portable CPU model before adding heterogeneous Proxmox hosts. Disks are thin-provisioned and exposed as SSDs with discard enabled. Virtual disk capacity exceeds the thin pool, so monitor actual thin-pool usage.

K3s uses `flannel-iface=eth1`, internal `node-ip`, and internal `advertise-address`, so external addressing and the default route do not affect cluster traffic. Kube-vip uses `eth0` because both VIPs must be reachable on the external VLAN.

Required connectivity:

- TCP `6443` for the API and registration VIP.
- TCP `2379-2380` for embedded etcd on the internal network.
- TCP `10250` for kubelet.
- UDP `8472` for Flannel VXLAN on the internal network.
- TCP `80/443` on the ingress VIP.
- Outbound HTTPS on `net0` for packages, K3s, kube-vip, and release assets.

This phase is IPv4-only. The external NIC may also receive IPv6 addresses, but no Kubernetes or kube-vip behavior depends on them. The Proxmox host's `internal` address remains useful as an SSH jump path to the private K3s network.

## Secrets

`pm_api_token_secret`, `k3s_token`, and optional guest passwords are sensitive variables. Local tfvars, state, plans, and retrieved kubeconfigs are gitignored. Sensitivity only redacts normal command output: rendered secrets still exist in Proxmox snippets and Terraform state/plan files and backups. Generate the K3s token once and keep it stable. Secrets encryption at rest is enabled for the rebuilt cluster.

## Day-2 behavior

Adding a worker entry works normally. Changing a role, token, encryption setting, K3s version, taint/label, bootstrap, or manifest requires a deliberate server rebuild or a separate guest-configuration process because cloud-init runs only on first boot.

Replacing an embedded-etcd server is not the same as adding a worker. Follow the K3s member-removal/replacement procedure and make the replacement join a healthy existing server. Do not boot a fresh cluster-init server alongside an existing cluster.
