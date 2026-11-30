# ============================================================================
# homelab environment - classic Terraform (local runs, no HCP needed)
#
# Uploads the cloud image once, then creates one Cloud-Init VM per entry in
# var.nodes. Run from this directory:
#   terraform init && terraform plan && terraform apply
# State is local (terraform.tfstate here, gitignored).
#
# Image download and disk import are API-only. The k3s install is expressed as
# custom cloud-init user-data: Proxmox stores that as a snippet, so it is
# uploaded with proxmox_virtual_environment_file and attached through
# initialization.user_data_file_id.
# ============================================================================

terraform {
  required_version = ">= 1.10"

  required_providers {
    proxmox = {
      source  = "bpg/proxmox"
      version = "~> 0.123"
    }
  }
}

provider "proxmox" {
  # bpg/proxmox >= 0.66 schema: endpoint + api_token ("<token-id>=<secret>")
  endpoint  = var.pm_api_url
  api_token = "${var.pm_api_token_id}=${var.pm_api_token_secret}"
  insecure  = var.pm_tls_insecure

  # Proxmox has no API endpoint for snippet uploads, so bpg/proxmox writes the
  # cloud-init user-data through its SSH transport. No SSH is configured for
  # the guest VMs. Use ssh-agent with a key for the PVE node, or set
  # PROXMOX_VE_SSH_PRIVATE_KEY / PROXMOX_VE_SSH_PASSWORD.
  ssh {
    agent    = true
    username = var.pm_ssh_username
  }
}

module "cloud_image" {
  source = "../../modules/proxmox-image"

  node_name    = var.pm_node_name
  datastore_id = var.pm_image_datastore_id
  url          = var.cloud_image_url
}

module "node" {
  for_each = var.nodes

  source = "../../modules/proxmox-vm"

  node_name                     = var.pm_node_name
  name                          = each.key
  vm_id                         = each.value.vm_id
  description                   = "k3s ${local.node_role[each.key]} node - managed by terraform (environments/homelab)"
  tags                          = ["k3s", local.node_role[each.key], "terraform"]
  datastore_id                  = var.pm_vm_datastore_id
  image_file_id                 = module.cloud_image.file_id
  bridge                        = var.pm_bridge
  vlan_tag                      = var.pm_vlan_tag
  additional_network_interfaces = each.value.additional_interfaces
  cpu_cores                     = each.value.cpu_cores
  cpu_type                      = var.vm_cpu_type
  memory_dedicated              = each.value.memory_mb
  memory_floating               = each.value.memory_floating_mb
  disk_size                     = each.value.disk_size_gb
  disk_ssd                      = var.vm_disk_ssd
  ipv4_address                  = each.value.ipv4_address
  ipv4_gateway                  = each.value.ipv4_gateway
  dns_servers                   = var.dns_servers
  dns_domain                    = var.dns_domain
  ssh_user                      = var.ssh_user
  ssh_authorized_keys           = var.ssh_authorized_keys
  snippets_datastore_id         = var.pm_snippets_datastore_id
  user_data = templatefile("${path.root}/../../cloud-init/k3s-node.yaml", {
    hostname            = each.key
    fqdn                = "${each.key}.${var.domain}"
    ssh_user            = var.ssh_user
    ssh_authorized_keys = var.ssh_authorized_keys
    k3s_config_json     = jsonencode(local.k3s_config[each.key])
    k3s_install_cmd     = local.k3s_install_cmd[each.key]
    k3s_wait_url        = local.k3s_wait_url[each.key]
    k3s_mode            = local.k3s_mode[each.key]
    k3s_manifests       = local.k3s_mode[each.key] == "server" ? local.kube_vip_manifests : {}
  })
}
