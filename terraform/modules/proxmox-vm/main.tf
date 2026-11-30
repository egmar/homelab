locals {
  network_device = concat(
    [
      {
        bridge       = var.bridge
        model        = var.network_model
        vlan_id      = var.vlan_tag
        enabled      = null # deprecated in bpg/proxmox 0.122; null = default (enabled)
        firewall     = false
        disconnected = false
        mac_address  = null
        mtu          = null
        queues       = null
        rate_limit   = null
        trunks       = null
      }
    ],
    [
      for key, iface in var.additional_network_interfaces : {
        bridge       = iface.bridge
        model        = iface.model
        vlan_id      = iface.vlan_tag
        enabled      = null
        firewall     = false
        disconnected = false
        mac_address  = null
        mtu          = null
        queues       = null
        rate_limit   = null
        trunks       = null
      }
    ]
  )

  # One ip_config per NIC, in the same order as network_device above
  # (Proxmox maps ipconfig0..N positionally to net0..N).
  ip_config = concat(
    [
      {
        ipv4_address = var.ipv4_address
        ipv4_gateway = var.ipv4_gateway
      }
    ],
    [
      for key, iface in var.additional_network_interfaces : {
        ipv4_address = iface.ipv4_address
        ipv4_gateway = iface.ipv4_gateway
      }
    ]
  )
}

# Custom cloud-init user-data. Proxmox only accepts custom user-data as a
# snippet, so it is uploaded first and referenced by the VM's initialization
# block. One snippet per VM keeps nodes from overwriting each other.
resource "proxmox_virtual_environment_file" "user_data" {
  count = var.user_data != null ? 1 : 0

  node_name    = var.node_name
  datastore_id = var.snippets_datastore_id
  content_type = "snippets"

  source_raw {
    data      = var.user_data
    file_name = "${var.name}-user-data.yaml"
  }
}

resource "proxmox_virtual_environment_vm" "this" {
  node_name   = var.node_name
  name        = var.name
  vm_id       = var.vm_id
  description = var.description
  tags        = var.tags
  on_boot     = var.on_boot
  started     = var.started

  machine = var.machine

  agent {
    enabled = var.agent_enabled
  }

  cpu {
    cores   = var.cpu_cores
    sockets = var.cpu_sockets
    type    = var.cpu_type
  }

  memory {
    dedicated = var.memory_dedicated
    floating  = var.memory_floating
  }

  operating_system {
    type = var.os_type
  }

  boot_order = [var.disk_interface]

  disk {
    datastore_id = var.datastore_id
    import_from  = var.image_file_id
    interface    = var.disk_interface
    size         = var.disk_size
    discard      = "on"
    ssd          = var.disk_ssd
  }

  network_device = local.network_device

  initialization {
    datastore_id = var.cloudinit_datastore_id != null ? var.cloudinit_datastore_id : var.datastore_id
    interface    = var.cloudinit_interface

    dynamic "ip_config" {
      for_each = local.ip_config

      content {
        ipv4 {
          address = ip_config.value.ipv4_address
          gateway = ip_config.value.ipv4_gateway
        }
      }
    }

    dns {
      domain  = var.dns_domain
      servers = var.dns_servers
    }

    dynamic "user_account" {
      for_each = var.user_data == null ? [1] : []

      content {
        username = var.ssh_user
        password = var.ssh_password
        keys     = var.ssh_authorized_keys
      }
    }

    user_data_file_id = var.user_data != null ? proxmox_virtual_environment_file.user_data[0].id : null
  }

  # Proxmox requires the broad Sys.Modify privilege to change startup order.
  # Startup ordering is applied and maintained by the PVE root CLI instead.
  lifecycle {
    ignore_changes = [startup]
  }
}
