output "cloud_image_file_id" {
  description = "Uploaded cloud image file ID."
  value       = module.cloud_image.file_id
}

output "nodes" {
  description = "Connection and role information per node, keyed by node name. additional_ipv4 maps each extra NIC label to its static IP or 'dhcp'."
  value = {
    for name, node in module.node : name => {
      role        = local.node_role[name]
      k3s_mode    = local.k3s_mode[name]
      node_pool   = local.node_pool[name]
      schedulable = contains(local.schedulable, name)
      vm_id       = node.vm_id
      name        = node.name
      node_name   = node.node_name
      ipv4        = node.ipv4_address
      k3s_ip      = local.k3s_node_ip[name]
      additional_ipv4 = {
        for key, iface in var.nodes[name].additional_interfaces :
        key => iface.ipv4_address == "dhcp" ? "dhcp" : split("/", iface.ipv4_address)[0]
      }
    }
  }
}

output "k3s_roles" {
  description = "Canonical K3s role for each node."
  value       = local.node_role
}

output "schedulable_nodes" {
  description = "Nodes whose kubelet is schedulable. Mgmt nodes are tainted so only explicitly tolerating workloads use them."
  value       = local.schedulable
}

output "app_nodes" {
  description = "Worker nodes in the apps pool that accept ordinary workloads."
  value       = [for name, pool in local.node_pool : name if pool == "apps"]
}

output "mgmt_nodes" {
  description = "Control-plane/mixed nodes in the mgmt pool; they carry node-pool=mgmt:NoSchedule."
  value       = [for name, pool in local.node_pool : name if pool == "mgmt"]
}

output "k3s_bootstrap_node" {
  description = "Control-plane node responsible for embedded-etcd initialization."
  value       = local.bootstrap_node
}

output "k3s_api_endpoint" {
  description = "Hostname or IP used for K3s registration and kubectl access."
  value       = local.k3s_api_endpoint
}

output "k3s_join_url" {
  description = "K3s registration URL used by joining servers and workers."
  value       = local.k3s_join_url
}

output "k8s_api_hostname" {
  description = "DNS name clients should use for the Kubernetes API."
  value       = local.k8s_api_hostname
}

output "kubeconfig_server" {
  description = "API server URL to use in a retrieved kubeconfig."
  value       = local.kubeconfig_server
}

output "kube_vip_api_address" {
  description = "Kube-vip control-plane VIP for the Kubernetes API."
  value       = var.kube_vip_api_address
}

output "kube_vip_ingress_address" {
  description = "Kube-vip service VIP for Traefik ingress."
  value       = var.kube_vip_ingress_address
}

output "ingress_hostname" {
  description = "Wildcard DNS name expected to resolve to the ingress VIP."
  value       = local.ingress_hostname
}

output "kubeconfig_hint" {
  description = "Location of the admin kubeconfig on the bootstrap node. Copy it with the configured SSH user and sudo; no kubeconfig is stored in Terraform outputs."
  value       = "${local.bootstrap_node}: /etc/rancher/k3s/k3s.yaml (SSH user: ${var.ssh_user})"
}
