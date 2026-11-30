output "id" {
  description = "Terraform resource ID of the VM."
  value       = proxmox_virtual_environment_vm.this.id
}

output "vm_id" {
  description = "Numeric Proxmox VMID."
  value       = proxmox_virtual_environment_vm.this.vm_id
}

output "name" {
  value = proxmox_virtual_environment_vm.this.name
}

output "node_name" {
  value = proxmox_virtual_environment_vm.this.node_name
}

output "ipv4_addresses" {
  description = "All IPv4 addresses reported by the QEMU guest agent (list per interface). Empty until the agent reports."
  value       = proxmox_virtual_environment_vm.this.ipv4_addresses
}

output "ipv4_address" {
  description = "Single usable IPv4 address: the static one when configured, otherwise the first non-loopback address reported by the guest agent. Null when using DHCP and the agent has not reported yet (re-run apply/refresh to update)."
  value = var.ipv4_address != "dhcp" ? split("/", var.ipv4_address)[0] : try(
    [for addr in flatten(proxmox_virtual_environment_vm.this.ipv4_addresses) : addr if addr != "127.0.0.1"][0],
    null
  )
}

output "user_data_file_id" {
  description = "Volume ID of the uploaded cloud-init user-data snippet, or null when native cloud-init is used."
  value       = var.user_data != null ? try(proxmox_virtual_environment_file.user_data[0].id, null) : null
}
