# ============================================================================
# homelab environment - input variables
#
# Provide values via (in order of precedence):
#   1. -var / -var-file flags on terraform commands
#   2. TF_VAR_<name> environment variables
#   3. terraform.tfvars / *.auto.tfvars in this directory (gitignored)
#      see terraform.tfvars.example
# ============================================================================

# --- Proxmox connection -----------------------------------------------------

variable "pm_api_url" {
  description = "Proxmox API base URL, e.g. 'https://192.168.1.10:8006/'. Do not append /api2/json."
  type        = string
}

variable "pm_api_token_id" {
  description = "API token ID, e.g. 'terraform@pam!homelab'."
  type        = string
}

variable "pm_api_token_secret" {
  description = "API token secret."
  type        = string
  sensitive   = true
}

variable "pm_tls_insecure" {
  description = "Skip TLS verification of the Proxmox API (self-signed certs)."
  type        = bool
  default     = true
}

variable "pm_ssh_username" {
  description = "PAM user the provider uses for the snippet upload over SSH (cloud-init user-data). This is not used for the guest VMs."
  type        = string
  default     = "root"
}

# --- Proxmox targets --------------------------------------------------------

variable "pm_node_name" {
  description = "Proxmox node to deploy to."
  type        = string
  default     = "pve"
}

variable "pm_vm_datastore_id" {
  description = "Datastore for VM disks."
  type        = string
  default     = "local-lvm"
}

variable "pm_image_datastore_id" {
  description = "Datastore for the downloaded cloud image (content type 'import'). Enable Import under Datacenter > Storage for this datastore."
  type        = string
  default     = "local"
}

variable "pm_snippets_datastore_id" {
  description = "Datastore for the cloud-init user-data snippets. Enable Snippets under Datacenter > Storage for this datastore."
  type        = string
  default     = "local"
}

variable "pm_bridge" {
  description = "Linux bridge for the primary VM NICs (ingress/egress)."
  type        = string
  default     = "vmbr0"
}

variable "vm_disk_ssd" {
  description = "Expose each VM disk as an SSD to the guest, enabling TRIM/discard and non-rotational I/O detection."
  type        = bool
  default     = true
}

variable "vm_cpu_type" {
  description = "Proxmox CPU model for all guest VMs. 'host' exposes the host feature set; use a portable model before adding heterogeneous Proxmox hosts."
  type        = string
  default     = "host"
}

variable "pm_vlan_tag" {
  description = "VLAN tag for the primary VM NICs. Null = untagged."
  type        = number
  default     = null
}

# --- Cloud image ------------------------------------------------------------

variable "cloud_image_url" {
  description = "HTTP(S) URL of the Ubuntu cloud image, e.g. 'https://cloud-images.ubuntu.com/releases/24.04/release/ubuntu-24.04-server-cloudimg-amd64.img'. Proxmox downloads it server-side via the API (download_file) - no local file needed."
  type        = string
}

# --- Cluster-wide guest settings --------------------------------------------

variable "domain" {
  description = "DNS domain used for node FQDNs (<node>.<domain>)."
  type        = string
  default     = "lan"
}

variable "dns_servers" {
  description = "DNS servers for all nodes. Null = 'use host settings': VMs inherit the DNS servers from the Proxmox host's /etc/resolv.conf (same as the Cloud-Init option in the PVE UI). Set an explicit list (e.g. your router) to override."
  type        = list(string)
  default     = null
}

variable "dns_domain" {
  type    = string
  default = "lan"
}

variable "ssh_user" {
  description = "User account created by cloud-init on every node."
  type        = string
  default     = "ubuntu"
}

variable "ssh_authorized_keys" {
  description = "Public SSH keys authorized on every node (written into the cloud-init user-data)."
  type        = list(string)
}

# --- k3s cluster ------------------------------------------------------------

variable "k3s_version" {
  description = "Exact k3s version to install, e.g. 'v1.37.2+k3s1'. Required for multi-server HA; null uses k3s_channel for single-server clusters."
  type        = string
  default     = null
}

variable "k3s_channel" {
  description = "k3s install channel used when k3s_version is null ('stable', 'latest', ...)."
  type        = string
  default     = "stable"
}

variable "k3s_token" {
  description = "k3s cluster token (shared secret for server/agent join). Generate once with: openssl rand -hex 32"
  type        = string
  sensitive   = true

  validation {
    condition     = trimspace(var.k3s_token) != ""
    error_message = "k3s_token must not be empty; all servers and agents must use the same persistent token."
  }
}

variable "kube_vip_version" {
  description = "Pinned kube-vip image version, e.g. 'v1.3.2'."
  type        = string
  default     = "v1.3.2"

  validation {
    condition     = can(regex("^v[0-9]+\\.[0-9]+\\.[0-9]+$", var.kube_vip_version))
    error_message = "kube_vip_version must be an exact tag such as v1.3.2."
  }
}

variable "kube_vip_api_address" {
  description = "Fixed IPv4 address advertised by kube-vip for the Kubernetes API. Reserve it outside DHCP."
  type        = string
  validation {
    condition     = can(regex("^\\d{1,3}(\\.\\d{1,3}){3}$", var.kube_vip_api_address))
    error_message = "kube_vip_api_address must be a bare IPv4 address."
  }
}

variable "kube_vip_ingress_address" {
  description = "Fixed IPv4 address advertised by kube-vip for the Traefik ingress Service. Reserve it outside DHCP."
  type        = string
  validation {
    condition     = can(regex("^\\d{1,3}(\\.\\d{1,3}){3}$", var.kube_vip_ingress_address)) && var.kube_vip_ingress_address != var.kube_vip_api_address
    error_message = "kube_vip_ingress_address must be a bare IPv4 address distinct from kube_vip_api_address."
  }
}

variable "k8s_api_hostname" {
  description = "External DNS name for the Kubernetes API, added to the API server certificate. Null derives k8s.<domain>."
  type        = string
  default     = null

  validation {
    condition     = var.k8s_api_hostname == null || can(regex("^[A-Za-z0-9]([A-Za-z0-9.-]*[A-Za-z0-9])?$", var.k8s_api_hostname))
    error_message = "k8s_api_hostname must be a hostname without a scheme, port, or path."
  }
}

variable "k3s_api_endpoint" {
  description = <<-EOT
    Bare hostname or IPv4 address that workers and additional control-plane
    nodes join via (https://<endpoint>:6443). It is also added to every
    control-plane --tls-san. Use the bootstrap node's static IP, a DNS name
    that resolves inside the guest network, or a future LB/VIP. Do not include
    a scheme, port or path. Null = derive it from the bootstrap node's
    k3s_node_ip/static ipv4_address; single-node clusters do not need it.
  EOT
  type        = string
  default     = null

  validation {
    condition     = var.k3s_api_endpoint == null || can(regex("^[A-Za-z0-9]([A-Za-z0-9.-]*[A-Za-z0-9])?$", var.k3s_api_endpoint))
    error_message = "k3s_api_endpoint must be a bare hostname or IPv4 address (no scheme, port or path)."
  }
}

variable "k3s_bootstrap_node" {
  description = "Name (key in var.nodes) of the control-plane node that others join and that may run --cluster-init. Null = first control-plane node in lexical key order."
  type        = string
  default     = null

  validation {
    condition     = var.k3s_bootstrap_node == null || can(regex("^[A-Za-z0-9][A-Za-z0-9.-]*$", var.k3s_bootstrap_node))
    error_message = "k3s_bootstrap_node must be a node name (letters, digits, dots, hyphens)."
  }
}

variable "k3s_cluster_init" {
  description = "Pass --cluster-init (embedded etcd) to the bootstrap control-plane node. Required for more than one control-plane node; the count must then be odd."
  type        = bool
  default     = false
}

variable "k3s_tls_sans" {
  description = "Extra --tls-san entries for control-plane nodes (e.g. a future load-balancer VIP). Node IPs/hostname/FQDN/endpoint are added automatically."
  type        = list(string)
  default     = []
}

variable "k3s_server_args" {
  description = "Extra raw arguments appended to 'k3s server', e.g. '--disable=traefik --disable=servicelb'."
  type        = string
  default     = ""
}

variable "k3s_agent_args" {
  description = "Extra raw arguments appended to 'k3s agent'."
  type        = string
  default     = ""
}

# --- Nodes ------------------------------------------------------------------

variable "nodes" {
  description = <<-EOT
    k3s nodes to create, keyed by VM/host name (e.g. "k3s-mixed-01").

    role         = "master" (control plane only: k3s server --disable-agent),
                   "mixed"  (control plane + workloads: k3s server),
                   "worker" (k3s agent)
                   Legacy aliases: "server" = mixed, "agent" = worker.
    vm_id        = Proxmox VMID (unique per Proxmox node); null = auto-assign
    ipv4_address = "dhcp" or static CIDR e.g. "198.51.100.10/24" (primary NIC, on pm_bridge)
    ipv4_gateway = gateway for the primary NIC; see the gateway rules below
    k3s_node_ip  = optional bare IPv4 passed to k3s as --node-ip. Default: the
                   static primary address (when ipv4_address is a CIDR). Set it
                   on multi-NIC nodes whose primary NIC is DHCP.
    cpu_cores / memory_mb / disk_size_gb = VM sizing
    memory_floating_mb = Proxmox balloon floor in MiB; 0 disables ballooning
                          and must otherwise be lower than memory_mb
    additional_interfaces = optional extra NICs keyed by 'net1', 'net2', ...
      each: bridge (required), vlan_tag, ipv4_address ("dhcp" or CIDR), ipv4_gateway
      e.g. a public-VLAN NIC for ingress/egress:
        net1 = { bridge = "vmbr1", vlan_tag = 6, ipv4_address = "192.0.2.20/24" }

    Role rules:
      - at least one control-plane node (master/mixed/server) is required;
      - at least one schedulable node (mixed/worker/server/agent) is required;
      - "master" is experimental (no kubelet, cannot join embedded etcd): it is
        only valid as the sole control-plane node with k3s_cluster_init = false;
      - more than one control-plane node requires k3s_cluster_init = true and an
        odd control-plane count (3 or 5).

    Gateway rules (a VM has exactly one default route): set ipv4_gateway on at
    most ONE interface per node. When the primary ipv4_address is static, some
    interface must carry a gateway; the others stay on-link only (gateway null).
  EOT
  type = map(object({
    role               = string
    vm_id              = optional(number)
    ipv4_address       = optional(string, "dhcp")
    ipv4_gateway       = optional(string)
    k3s_node_ip        = optional(string)
    cpu_cores          = optional(number, 2)
    memory_mb          = optional(number, 4096)
    memory_floating_mb = optional(number, 0)
    disk_size_gb       = optional(number, 32)
    additional_interfaces = optional(map(object({
      bridge       = string
      vlan_tag     = optional(number)
      ipv4_address = optional(string, "dhcp")
      ipv4_gateway = optional(string)
    })), {})
  }))

  validation {
    condition = alltrue([
      for name, node in var.nodes :
      contains(["master", "mixed", "worker", "server", "agent"], node.role)
    ])
    error_message = "Each node's role must be 'master', 'mixed' or 'worker' ('server' and 'agent' are legacy aliases)."
  }

  validation {
    condition = length([
      for name, node in var.nodes : name
      if contains(["master", "mixed", "server"], node.role)
    ]) >= 1
    error_message = "At least one control-plane node is required: role 'master', 'mixed' or 'server'."
  }

  validation {
    condition = length([
      for name, node in var.nodes : name
      if contains(["mixed", "worker", "server", "agent"], node.role)
    ]) >= 1
    error_message = "At least one schedulable node is required: role 'mixed', 'worker', 'server' or 'agent'."
  }

  validation {
    condition = (
      length([for name, node in var.nodes : name if node.role == "master"]) == 0 ||
      (
        length([for name, node in var.nodes : name if contains(["master", "mixed", "server"], node.role)]) == 1 &&
        !var.k3s_cluster_init
      )
    )
    error_message = "'master' (k3s server --disable-agent) is experimental and cannot join an embedded-etcd cluster: it is only valid as the sole control-plane node with k3s_cluster_init = false. Use 'mixed' for HA control planes."
  }

  validation {
    condition = (
      length([for name, node in var.nodes : name if contains(["master", "mixed", "server"], node.role)]) <= 1 ||
      (
        var.k3s_cluster_init &&
        length([for name, node in var.nodes : name if contains(["master", "mixed", "server"], node.role)]) % 2 == 1
      )
    )
    error_message = "More than one control-plane node requires k3s_cluster_init = true and an odd control-plane count (3 or 5; an even etcd cluster has no failure tolerance)."
  }

  validation {
    condition = (
      length([for name, node in var.nodes : name if contains(["master", "mixed", "server"], node.role)]) <= 1 ||
      var.k3s_version != null
    )
    error_message = "Multi-server embedded-etcd clusters require an exact k3s_version so every control-plane node installs the same release."
  }

  validation {
    condition = var.k3s_bootstrap_node == null || contains(
      [for name, node in var.nodes : name if contains(["master", "mixed", "server"], node.role)],
      var.k3s_bootstrap_node
    )
    error_message = "k3s_bootstrap_node must name a node whose role is 'master', 'mixed' or 'server'."
  }

  validation {
    condition = (
      (
        length([for name, node in var.nodes : name if contains(["worker", "agent"], node.role)]) == 0 &&
        length([for name, node in var.nodes : name if contains(["master", "mixed", "server"], node.role)]) <= 1
      ) ||
      var.k3s_api_endpoint != null ||
      try(
        [for name, node in var.nodes : (
          node.k3s_node_ip != null || node.ipv4_address != "dhcp"
          ) if name == (
          var.k3s_bootstrap_node != null
          ? var.k3s_bootstrap_node
          : [for n, other in var.nodes : n if contains(["master", "mixed", "server"], other.role)][0]
        )][0],
        false
      )
    )
    error_message = "A join address is required when there are workers or more than one control-plane node: set k3s_api_endpoint, or give the bootstrap node a static ipv4_address or k3s_node_ip."
  }

  validation {
    condition = alltrue([
      for name, node in var.nodes :
      node.k3s_node_ip == null || can(regex("^\\d{1,3}(\\.\\d{1,3}){3}$", node.k3s_node_ip))
    ])
    error_message = "k3s_node_ip must be a bare IPv4 address (no CIDR suffix)."
  }

  validation {
    condition = alltrue([for name, node in var.nodes :
      node.memory_floating_mb == 0 ||
      (node.memory_floating_mb >= 512 && node.memory_floating_mb < node.memory_mb)
    ])
    error_message = "memory_floating_mb must be 0 (disabled) or at least 512 MiB and lower than memory_mb."
  }

  validation {
    condition = alltrue([for name, node in var.nodes :
      node.ipv4_address == "dhcp" ||
      node.ipv4_gateway != null ||
      anytrue([for iface in node.additional_interfaces : iface.ipv4_gateway != null])
    ])
    error_message = "When a node's primary ipv4_address is static, a gateway must be set on the primary or on one additional interface (the VM's default route)."
  }

  validation {
    condition = alltrue([for name, node in var.nodes :
      (node.ipv4_gateway != null ? 1 : 0) +
      length([for iface in node.additional_interfaces : true if iface.ipv4_gateway != null]) <= 1
    ])
    error_message = "Set ipv4_gateway on at most one interface per node - it becomes the default route; leave it null on the others (on-link only)."
  }

  default = {
    "k3s-mixed-01" = {
      role = "mixed"
    }
  }
}
