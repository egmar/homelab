output "id" {
  description = "Volume ID in the form '<datastore_id>:<content_type>/<file_name>'."
  value       = proxmox_download_file.this.id
}

output "file_id" {
  description = "Alias of 'id', to be passed to the VM disk 'import_from' attribute."
  value       = proxmox_download_file.this.id
}

output "file_name" {
  description = "Name the file is stored under (extension normalised for the content type)."
  value       = local.file_name
}

output "datastore_id" {
  value = proxmox_download_file.this.datastore_id
}

output "content_type" {
  value = proxmox_download_file.this.content_type
}
