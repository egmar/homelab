locals {
  url_basename = basename(var.url)

  # Proxmox validates the extension against the content type:
  #   import -> .qcow2 / .raw / .vmdk   (cloud images are qcow2)
  #   iso    -> .iso
  file_name = var.file_name != null ? var.file_name : (
    var.content_type == "import" && !can(regex("\\.(qcow2|raw|vmdk)$", local.url_basename))
    ? "${replace(local.url_basename, "/\\.[^./]+$/", "")}.qcow2"
    : var.content_type == "iso" && !endswith(local.url_basename, ".iso")
    ? "${replace(local.url_basename, "/\\.[^./]+$/", "")}.iso"
    : local.url_basename
  )
}

# Proxmox downloads the file server-side through the API (no local copy and no
# SSH). With content_type "import" the resulting volume is used by the VM disk
# `import_from` attribute, which also goes through the API - no SSH anywhere.
resource "proxmox_download_file" "this" {
  node_name    = var.node_name
  datastore_id = var.datastore_id
  content_type = var.content_type
  url          = var.url
  file_name    = local.file_name

  # Avoid re-querying the remote URL on every refresh; with overwrite enabled,
  # an unreachable or slow upstream can stall plans even after the image exists.
  overwrite = false
}
