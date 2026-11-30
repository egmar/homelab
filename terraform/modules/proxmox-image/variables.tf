variable "node_name" {
  description = "Proxmox VE node to download the file on."
  type        = string
}

variable "datastore_id" {
  description = "Datastore that holds the content type. It must allow the selected content type in Datacenter > Storage."
  type        = string
  default     = "local"
}

variable "content_type" {
  description = <<-EOT
    Proxmox content type. "import" (default) stores the cloud image in its
    native qcow2 format so the VM disk can consume it through `import_from`
    (Proxmox API only). "iso" keeps the legacy behaviour of storing the image
    under iso content.
  EOT
  type        = string
  default     = "import"

  validation {
    condition     = contains(["import", "iso", "vztmpl"], var.content_type)
    error_message = "content_type must be one of: import, iso, vztmpl."
  }
}

variable "url" {
  description = "HTTP(S) URL of the file, e.g. an Ubuntu cloud image. Proxmox downloads it server-side via the API - no local file and no SSH to the PVE node."
  type        = string
}

variable "file_name" {
  description = <<-EOT
    Name to store the file as. Null = basename of the URL. For content_type
    "import" the extension is forced to .qcow2 unless it already ends in
    .qcow2/.raw/.vmdk; for "iso" it is forced to .iso. Proxmox rejects
    extensions that do not match the content type.
  EOT
  type        = string
  default     = null
}
