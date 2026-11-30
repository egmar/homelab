# --- Identity -------------------------------------------------------------

variable "node_name" {
  description = "Proxmox VE node the VM is created on."
  type        = string
}

variable "name" {
  description = "VM name."
  type        = string
}

variable "vm_id" {
  description = "Numeric VMID. When null, Proxmox assigns the next free ID."
  type        = number
  default     = null
}

variable "description" {
  description = "VM description shown in the Proxmox UI."
  type        = string
  default     = ""
}

variable "tags" {
  description = "Tags applied to the VM."
  type        = list(string)
  default     = []
}

variable "on_boot" {
  description = "Start the VM when the Proxmox node boots."
  type        = bool
  default     = true
}

variable "started" {
  description = "Start the VM immediately after creation."
  type        = bool
  default     = true
}

# --- Compute ---------------------------------------------------------------

variable "cpu_cores" {
  type    = number
  default = 2
}

variable "cpu_sockets" {
  type    = number
  default = 1
}

variable "cpu_type" {
  description = "CPU type, e.g. 'x86-64-v2-AES' or 'host'. Null uses the Proxmox default."
  type        = string
  default     = null
}

variable "memory_dedicated" {
  description = "Dedicated memory in MiB."
  type        = number
  default     = 2048
}

variable "memory_floating" {
  description = "Balloon floor in MiB. Zero disables memory ballooning; otherwise must be lower than dedicated memory."
  type        = number
  default     = 0
}

variable "os_type" {
  description = "Guest OS type passed to QEMU. 'l26' is the generic modern-Linux type."
  type        = string
  default     = "l26"
}

variable "machine" {
  description = "Machine type."
  type        = string
  default     = "q35"
}

# --- Disk / image ----------------------------------------------------------

variable "datastore_id" {
  description = "Datastore for the VM disks (e.g. 'local-lvm')."
  type        = string
  default     = "local-lvm"
}

variable "image_file_id" {
  description = "Volume ID of the cloud image to import, e.g. output of the proxmox-image module ('local:import/ubuntu-...qcow2'). Used by the disk's import_from attribute (API-only)."
  type        = string
}

variable "disk_interface" {
  description = "Disk bus/interface, e.g. 'scsi0'."
  type        = string
  default     = "scsi0"
}

variable "disk_size" {
  description = "Disk size in GiB. Must be greater than or equal to the image size."
  type        = number
  default     = 20
}

variable "disk_ssd" {
  description = "Expose the virtual disk as an SSD to the guest, enabling TRIM/discard and avoiding rotational-disk detection."
  type        = bool
  default     = true
}

# --- Network ---------------------------------------------------------------

variable "bridge" {
  type    = string
  default = "vmbr0"
}

variable "network_model" {
  type    = string
  default = "virtio"
}

variable "vlan_tag" {
  description = "802.1Q VLAN tag for the primary NIC. Null disables tagging."
  type        = number
  default     = null
}

variable "additional_network_interfaces" {
  description = <<-EOT
    Optional extra NICs, keyed by guest interface label ('net1', 'net2', ...).
    Entries are applied in lexical key order AFTER the primary NIC, so keys map
    to net1, net2, ... in that order; zero-pad if you ever need more than 9
    ('net01'..'net09'). Each entry gets one ip_config entry in the same order as
    network_device (Proxmox ipconfig0..N map positionally to net0..N).
    Set ipv4_gateway on at most one interface per VM (the default route); leave
    it null on the others for on-link-only routing.
  EOT
  type = map(object({
    bridge       = string
    model        = optional(string, "virtio")
    vlan_tag     = optional(number)
    ipv4_address = optional(string, "dhcp")
    ipv4_gateway = optional(string)
  }))
  default = {}

  validation {
    condition     = alltrue([for key in keys(var.additional_network_interfaces) : can(regex("^net[0-9]+$", key))])
    error_message = "Keys of additional_network_interfaces must look like 'net1', 'net2', ... (zero-pad beyond 9: 'net01'..'net09')."
  }
}

# --- Cloud-Init ------------------------------------------------------------

variable "cloudinit_datastore_id" {
  description = "Datastore for the generated cloud-init drive. Null = same as the VM disk datastore (var.datastore_id)."
  type        = string
  default     = null
}

variable "snippets_datastore_id" {
  description = "Datastore that holds the custom cloud-init user-data snippet. Must have the 'snippets' content type enabled in Datacenter > Storage."
  type        = string
  default     = "local"
}

variable "user_data" {
  description = <<-EOT
    Custom cloud-init user-data (the rendered cloud-config). When null, only
    Proxmox's native cloud-init fields are used (user_account, ip_config, dns).
    When set, the module uploads it as a snippet and references it through
    initialization.user_data_file_id.
  EOT
  type        = string
  sensitive   = true
  default     = null
}

variable "cloudinit_interface" {
  description = "Device the cloud-init drive is attached to."
  type        = string
  default     = "ide2"
}

variable "ipv4_address" {
  description = "'dhcp', or a static CIDR such as '192.168.1.50/24'."
  type        = string
  default     = "dhcp"
}

variable "ipv4_gateway" {
  description = "IPv4 gateway. Required when ipv4_address is static."
  type        = string
  default     = null
}

variable "dns_servers" {
  description = "DNS servers for the guest. Null/empty = 'use host settings': Proxmox leaves nameservers unset and copies the host's /etc/resolv.conf into the guest's cloud-init network config (same as the PVE UI radio button)."
  type        = list(string)
  default     = null
}

variable "dns_domain" {
  description = "DNS search domain for the guest."
  type        = string
  default     = null
}

variable "ssh_user" {
  description = "User account created by cloud-init. Must match the image's default cloud user for key injection to work."
  type        = string
  default     = "ubuntu"
}

variable "ssh_authorized_keys" {
  description = "Public SSH keys authorized for ssh_user."
  type        = list(string)
  default     = []
}

variable "ssh_password" {
  description = "Optional login password for ssh_user (cloud-init 'cipassword'). Null disables password login."
  type        = string
  sensitive   = true
  default     = null
}


variable "agent_enabled" {
  description = "Enable the QEMU guest agent (required for the ipv4_addresses output to be populated)."
  type        = bool
  default     = true
}
