# --- Derived values ----------------------------------------------------------

locals {
  node_role = {
    for name, node in var.nodes : name => lookup({
      server = "mixed"
      agent  = "worker"
    }, node.role, node.role)
  }

  control_plane = [
    for name, node in var.nodes : name
    if contains(["master", "mixed"], local.node_role[name])
  ]
  schedulable = [
    for name, node in var.nodes : name
    if contains(["mixed", "worker"], local.node_role[name])
  ]
  node_pool = {
    for name, node in var.nodes : name => local.node_role[name] == "worker" ? "apps" : "mgmt"
  }

  # map iteration is in key order, so the fallback is deterministic
  bootstrap_node = var.k3s_bootstrap_node != null ? var.k3s_bootstrap_node : try(local.control_plane[0], null)

  k8s_api_hostname = var.k8s_api_hostname != null ? var.k8s_api_hostname : "k8s.${var.domain}"
  ingress_hostname = "*.apps.${var.domain}"

  k3s_node_ip = {
    for name, node in var.nodes : name => (
      node.k3s_node_ip != null ? node.k3s_node_ip :
      node.ipv4_address != "dhcp" ? split("/", node.ipv4_address)[0] : null
    )
  }

  tls_sans = {
    for name, node in var.nodes : name => distinct(concat(
      var.k3s_tls_sans,
      var.k3s_api_endpoint != null ? [var.k3s_api_endpoint] : [],
      [local.k8s_api_hostname],
      local.k3s_node_ip[name] != null ? [local.k3s_node_ip[name]] : [],
      [for iface in node.additional_interfaces : split("/", iface.ipv4_address)[0] if iface.ipv4_address != "dhcp"],
      [name, "${name}.${var.domain}"]
    ))
  }

  k3s_api_endpoint = var.k3s_api_endpoint != null ? var.k3s_api_endpoint : (
    local.bootstrap_node != null ? local.k3s_node_ip[local.bootstrap_node] : null
  )
  k3s_join_url      = local.k3s_api_endpoint != null ? "https://${local.k3s_api_endpoint}:6443" : null
  kubeconfig_server = "https://${local.k8s_api_hostname}:6443"

  k3s_mode = {
    for name in keys(var.nodes) : name => local.node_role[name] == "worker" ? "agent" : "server"
  }

  k3s_wait_url = {
    for name in keys(var.nodes) : name => name != local.bootstrap_node ? local.k3s_join_url : ""
  }

  k3s_config = {
    for name, node in var.nodes : name => {
      for key, value in {
        token                   = var.k3s_token
        "node-ip"               = local.node_role[name] != "master" ? local.k3s_node_ip[name] : null
        "flannel-iface"         = "eth1"
        "node-label"            = ["node-pool=${local.node_pool[name]}"]
        "node-taint"            = contains(["master", "mixed"], local.node_role[name]) ? ["node-pool=mgmt:NoSchedule"] : null
        "advertise-address"     = contains(["master", "mixed"], local.node_role[name]) ? local.k3s_node_ip[name] : null
        "secrets-encryption"    = contains(["master", "mixed"], local.node_role[name]) ? true : null
        disable                 = contains(["master", "mixed"], local.node_role[name]) ? ["servicelb"] : null
        "write-kubeconfig-mode" = contains(["master", "mixed"], local.node_role[name]) ? "600" : null
        "tls-san"               = contains(["master", "mixed"], local.node_role[name]) ? local.tls_sans[name] : null
        "cluster-init"          = name == local.bootstrap_node && var.k3s_cluster_init ? true : null
        server                  = name != local.bootstrap_node ? local.k3s_join_url : null
        "disable-agent"         = local.node_role[name] == "master" ? true : null
      } : key => value if value != null
    }
  }

  kube_vip_manifests = {
    "00-kube-vip-rbac.yaml" = file("${path.root}/../../manifests/kube-vip-rbac.yaml")
    "10-kube-vip-daemonset.yaml" = templatefile("${path.root}/../../manifests/kube-vip-daemonset.yaml.tftpl", {
      kube_vip_version = var.kube_vip_version
      api_address      = var.kube_vip_api_address
    })
    "20-traefik-config.yaml" = templatefile("${path.root}/../../manifests/traefik-config.yaml.tftpl", {
      ingress_address = var.kube_vip_ingress_address
    })
  }

  # The installer is downloaded separately so cloud-init can retry both the
  # download and execution without hiding curl failures behind a pipe.
  k3s_install_cmd = {
    for name, node in var.nodes : name => join(" ", compact([
      var.k3s_version != null ? "INSTALL_K3S_VERSION=${var.k3s_version}" : "INSTALL_K3S_CHANNEL=${var.k3s_channel}",
      "sh /tmp/k3s-install.sh",
      local.k3s_mode[name],
      local.node_role[name] == "worker" ? var.k3s_agent_args : var.k3s_server_args
    ]))
  }
}
