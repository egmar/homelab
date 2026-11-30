# Implementation / runbook

Deploy the five-node K3s homelab from Proxmox VE with Terraform and cloud-init. The committed addresses and `lab.example.com` names are documentation placeholders; put real values only in the gitignored `terraform.tfvars`.

## 1. Prerequisites

- Terraform >= 1.10 (validated with 1.17.2).
- Proxmox VE 8.x/9.x reachable over HTTPS.
- A guest SSH public key for `ssh_authorized_keys`.
- Outbound HTTPS from every VM for Ubuntu packages, K3s, and the kube-vip image.
- These addresses excluded from the external DHCP pool:
  - `192.0.2.20–.24` — static external addresses for the five nodes
  - `192.0.2.100` — Kubernetes API VIP
  - `192.0.2.101` — Traefik ingress VIP
- Static gateway and DNS server: `192.0.2.1`.
- DNS records, created in external:
  - `k8s.lab.example.com` → `192.0.2.100`
  - `*.apps.lab.example.com` → `192.0.2.101`

The API is also reachable through the literal VIP before DNS exists. This phase is IPv4-only. The VMs may still receive IPv6 addresses from external, but the cluster and kube-vip do not depend on them.

## 2. Proxmox one-time preparation

Create an API token on the PVE shell:

```sh
pveum role add Terraform -privs "VM.Allocate VM.Audit VM.Clone VM.Config.CDROM VM.Config.CPU VM.Config.Cloudinit VM.Config.Disk VM.Config.HWType VM.Config.Memory VM.Config.Network VM.Config.Options VM.GuestAgent.Audit VM.PowerMgmt Datastore.Allocate Datastore.AllocateSpace Datastore.AllocateTemplate Datastore.Audit SDN.Use Sys.AccessNetwork Sys.Audit"
pveum user add terraform@pam
pveum aclmod / -user terraform@pam -role Terraform
pveum user token add terraform@pam homelab --privsep=0
# token ID: terraform@pam!homelab
# secret: printed once
```

Enable these content types under **Datacenter > Storage**:

- **Import** on `pm_image_datastore_id` (default `local`).
- **Snippets** on `pm_snippets_datastore_id` (default `local`).

The `download-url` API used to import the cloud image also requires `Sys.AccessNetwork` on the node (preferred) or the broader `Sys.Modify` on `/`. VM creation on the SDN-backed `vmbr1` additionally requires `SDN.Use`. `VM.GuestAgent.Audit` lets the provider wait for guest-agent interfaces.

### Snippet upload transport

Proxmox has no API endpoint for snippet uploads, so the provider uses SSH to the PVE host. Load a key for the PVE host into ssh-agent, or use `PROXMOX_VE_SSH_PRIVATE_KEY` / `PROXMOX_VE_SSH_PASSWORD`. This is separate from guest SSH.

## 3. Configure the environment

```sh
cd terraform/environments/homelab
cp terraform.tfvars.example terraform.tfvars
$EDITOR terraform.tfvars
```

Important values:

- `pm_bridge = "vmbr1"` for the external ingress/egress VLAN.
- `net0` addresses `192.0.2.20–.24/24`, gateway `192.0.2.1`, and DNS `192.0.2.1`; these are static, not DHCP.
- `k3s_api_endpoint = "192.0.2.100"` so joining servers/workers use the kube-vip API VIP.
- `kube_vip_version = "v1.3.2"`, the API VIP, ingress VIP, and `k8s_api_hostname`.
- `k3s_version = "v1.37.2+k3s1"`, the shared token, and `k3s_cluster_init = true`.
- `vm_cpu_type = "host"`, `vm_disk_ssd = true`.
- Three `mixed` nodes and two `worker` nodes; worker memory uses `memory_floating_mb = 4096` while servers keep a zero balloon floor.

The deployed node pools and VIPs are documented in [design.md](design.md). Do not use the `master` role for HA.

## 4. Validate before changing infrastructure

```sh
terraform fmt -recursive ../..
terraform init
terraform validate
terraform test
terraform plan
```

The tests render all five cloud-init documents, including the kube-vip and Traefik seed manifests. A normal plan should show three server replacements and two worker creations; the cloud image must not be replaced. Back up local state and, if the old cluster has workloads, take an etcd snapshot before rebuilding.

## 5. Staged rebuild

Cloud-init and cloud-init-seeded manifests only run on first boot. Because the API VIP and secrets encryption require new server boot configuration, replace the servers rather than trying to patch running guests.

The safe sequence is:

1. Destroy the old control-plane VMs only, leaving the image and snippets.
2. Apply only `module.node["k3s-server-01"]`.
3. Wait until kube-vip owns `192.0.2.100` and the API responds.
4. Apply the full configuration: the remaining servers join through the VIP and the two workers join after them.

```sh
# 1. Remove the previous servers; this cluster has no application workloads.
terraform destroy -auto-approve \
  -target='module.node["k3s-server-01"].proxmox_virtual_environment_vm.this' \
  -target='module.node["k3s-server-02"].proxmox_virtual_environment_vm.this' \
  -target='module.node["k3s-server-03"].proxmox_virtual_environment_vm.this'

# 2. Bootstrap the first server and seed kube-vip.
terraform apply -auto-approve -target='module.node["k3s-server-01"]'

# 3. Check the VIP/API before starting other servers.
curl -k https://192.0.2.100:6443/version
ssh ubuntu@192.0.2.20 'sudo k3s kubectl -n kube-system get pods,svc'

# 4. Add the remaining servers and workers.
terraform apply -auto-approve
```

If starting from empty state, steps 2 and 4 are enough; skip the destroy.

## 6. Verify cluster and pools

Wait for cloud-init on all nodes:

```sh
for ip in 192.0.2.20 192.0.2.21 192.0.2.22 192.0.2.23 192.0.2.24; do
  ssh "ubuntu@$ip" 'cloud-init status --wait'
done
```

Check nodes, pools, taints, and system workloads:

```sh
kubectl get nodes -o wide -L node-pool
kubectl get nodes -o custom-columns=NAME:.metadata.name,TAINTS:.spec.taints
kubectl -n kube-system get pods -o wide
kubectl -n kube-system get pods -l app.kubernetes.io/name=kube-vip -o wide
kubectl -n kube-system get svc traefik
```

Expected:

- Three nodes are `control-plane,etcd` in pool `mgmt` with `node-pool=mgmt:NoSchedule`.
- Two nodes are pool `apps` without the mgmt taint.
- Kube-vip pods run on mgmt.
- Traefik runs on apps.
- Traefik has external IP `192.0.2.101`.

## 7. Direct API access

The API is exposed by kube-vip at `k8s.lab.example.com:6443` and `192.0.2.100:6443`. Copy the admin kubeconfig once through SSH, then use it directly without a tunnel:

```sh
ssh ubuntu@192.0.2.20 \
  'sudo cat /etc/rancher/k3s/k3s.yaml' > kubeconfig
chmod 600 kubeconfig
kubectl --kubeconfig=kubeconfig config set-cluster default \
  --server=https://k8s.lab.example.com:6443
export KUBECONFIG="$PWD/kubeconfig"

kubectl get nodes -o wide
kubectl get --raw=/readyz
```

If DNS is not ready, use `https://192.0.2.100:6443`; the VIP is in the API server certificate. `kubeconfig`, `kubeconfig.*`, tfstate, tfvars, and plan files are gitignored.

## 8. Verify ingress

Wait for the Traefik Service to receive `.231`, then create a temporary workload:

```sh
kubectl create deployment whoami --image=traefik/whoami --replicas=2
kubectl expose deployment whoami --port=80
kubectl create ingress whoami \
  --rule='whoami.apps.lab.example.com/*=whoami:80'
curl -H 'Host: whoami.apps.lab.example.com' http://192.0.2.101/
kubectl delete ingress whoami
kubectl delete service whoami
kubectl delete deployment whoami
```

The ingress controller is on the apps pool; normal workloads are rejected by mgmt taints unless they explicitly tolerate `node-pool=mgmt:NoSchedule`. Certificates are not automated yet; HTTPS uses Traefik's default certificate.

## 9. Verify kube-vip, encryption, and efficiency

Find the API VIP leader and delete its pod:

```sh
kubectl -n kube-system get lease plndr-cp-lock -o jsonpath='{.spec.holderIdentity}{"\n"}'
kubectl -n kube-system delete pod -l app.kubernetes.io/name=kube-vip --field-selector spec.nodeName='<leader-node>'
curl -k https://192.0.2.100:6443/version
```

A surviving kube-vip pod should take the lease and keep both VIPs reachable. For a stronger test, power off the owning Proxmox VM and confirm `.230`/`.231` move to another management node.

Check encryption and guest sizing on a server/PVE host:

```sh
ssh ubuntu@192.0.2.20 'sudo k3s secrets-encrypt status'
ssh root@203.0.113.10 'qm config 9110 | grep -E "^(cpu|cores|memory|balloon):"'
```

Workers should show `cpu: host`, six cores, 16 GB memory, and a 4096 MB balloon floor. Control-plane memory stays fixed.

## 10. Nightly host shutdown and morning startup

`pve1` has a persistent systemd timer for a nightly host shutdown at 22:00 local time:

```sh
systemctl list-timers nightly-poweroff.timer
journalctl -u nightly-poweroff.service -u nightly-poweroff.timer
```

The timer's service runs a normal host shutdown. Proxmox's `pve-guests.service` then calls `stopall`, which sends a graceful guest shutdown to the VMs. The BIOS RTC wake schedule starts the host in the morning; all VMs have `on_boot=true`.

Startup order is configured directly in Proxmox because the Terraform API token does not have the broad `Sys.Modify` privilege Proxmox requires for the startup property:

```sh
qm set 9100 --startup order=1,up=30   # bootstrap server
qm set 9101 --startup order=2,up=20
qm set 9102 --startup order=3,up=20
qm set 9110 --startup order=4,up=10
qm set 9111 --startup order=5,up=10
```

Terraform intentionally ignores Proxmox's startup property via `lifecycle.ignore_changes`, so a plan stays clean after these manual settings. A VM recreated by Terraform starts with Proxmox defaults; reapply the `qm set` commands above. To manage startup order through Terraform instead, the API token must be granted the broad `Sys.Modify` privilege and the ignore rule removed.

## 11. Day-2 operations

- **Kube-vip/VIP changes:** edit `terraform/manifests/kube-vip-daemonset.yaml.tftpl` or `traefik-config.yaml.tftpl`, then apply the rendered manifests with `kubectl apply -f` or rebuild the affected management VMs. A Terraform snippet change alone does not rewrite `/var/lib/rancher/k3s/server/manifests/` in a running guest.
- **Traefik Service updates:** the `HelmChartConfig` owns the kube-vip annotation. If a manual patch is overwritten by Helm, reapply the HelmChartConfig.
- **Workloads:** normal resources go to `node-pool=apps`. Management add-ons such as cert-manager must explicitly select `node-pool=mgmt` and tolerate the taint.
- **K3s upgrade:** change the exact version and follow the supported rolling server upgrade process; do not edit only snippets on running nodes.
- **Node replacement:** follow K3s embedded-etcd member-removal/replacement steps. Never start a fresh `cluster-init` node beside an existing cluster.
- **Teardown:** review `terraform destroy` carefully; it removes all five VMs, snippets, and the image. Back up anything that matters first.

## 11. Troubleshooting

- **VIP not reachable:** confirm kube-vip pods are Running on mgmt, inspect leases, check `eth0` ARP on the external VLAN, and verify `.100/.101` are outside DHCP.
- **Joiners stuck:** check `https://192.0.2.100:6443/ping`, kube-vip pod logs, and the bootstrap server's `/var/log/cloud-init-output.log`.
- **Traefik has no external IP:** verify ServiceLB is disabled, the HelmChartConfig was applied, and the Traefik Service carries `kube-vip.io/loadbalancerIPs=192.0.2.101`.
- **Pods Pending on mgmt:** the `node-pool=mgmt:NoSchedule` taint is working. Add a nodeSelector/toleration only for true management add-ons.
- **Cloud-init errors:** `/var/log/cloud-init-output.log`, `journalctl -u k3s`, and `journalctl -u k3s-agent`.
- **No guest IP:** confirm QEMU guest agent packages are installed and the provider has `VM.GuestAgent.Audit`.
- **Provider privileges:** `403` on storage download means `Sys.AccessNetwork`; `SDN.Use` is needed for the SDN-backed bridge; `Datastore.AllocateTemplate` is needed for import.
