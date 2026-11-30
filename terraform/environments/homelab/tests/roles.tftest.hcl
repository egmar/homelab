mock_provider "proxmox" {
  override_during = plan
}

variables {
  pm_api_url               = "https://proxmox.test:8006/"
  pm_api_token_id          = "terraform@pam!test"
  pm_api_token_secret      = "test-api-secret"
  cloud_image_url          = "https://cloud-images.ubuntu.com/releases/24.04/release/ubuntu-24.04-server-cloudimg-amd64.img"
  ssh_authorized_keys      = ["ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAITestKey test@example.test"]
  k3s_token                = "test-cluster-token"
  k3s_version              = "v1.37.2+k3s1"
  k3s_api_endpoint         = "192.0.2.100"
  k3s_bootstrap_node       = "k3s-server-01"
  k3s_cluster_init         = true
  kube_vip_api_address     = "192.0.2.100"
  kube_vip_ingress_address = "192.0.2.101"
  k8s_api_hostname         = "k8s.lab.example.com"

  nodes = {
    "k3s-server-01" = {
      role         = "mixed"
      vm_id        = 9100
      ipv4_address = "192.0.2.20/24"
      ipv4_gateway = "192.0.2.1"
      k3s_node_ip  = "198.51.100.10"
      additional_interfaces = {
        net1 = {
          bridge       = "internal"
          ipv4_address = "198.51.100.10/24"
        }
      }
    }
    "k3s-server-02" = {
      role         = "mixed"
      vm_id        = 9101
      ipv4_address = "192.0.2.21/24"
      ipv4_gateway = "192.0.2.1"
      k3s_node_ip  = "198.51.100.11"
      additional_interfaces = {
        net1 = {
          bridge       = "internal"
          ipv4_address = "198.51.100.11/24"
        }
      }
    }
    "k3s-server-03" = {
      role         = "mixed"
      vm_id        = 9102
      ipv4_address = "192.0.2.22/24"
      ipv4_gateway = "192.0.2.1"
      k3s_node_ip  = "198.51.100.12"
      additional_interfaces = {
        net1 = {
          bridge       = "internal"
          ipv4_address = "198.51.100.12/24"
        }
      }
    }
    "k3s-agent-01" = {
      role               = "worker"
      vm_id              = 9110
      ipv4_address       = "192.0.2.23/24"
      ipv4_gateway       = "192.0.2.1"
      k3s_node_ip        = "198.51.100.20"
      cpu_cores          = 6
      memory_mb          = 16384
      memory_floating_mb = 4096
      disk_size_gb       = 48
      additional_interfaces = {
        net1 = {
          bridge       = "internal"
          ipv4_address = "198.51.100.20/24"
        }
      }
    }
    "k3s-agent-02" = {
      role               = "worker"
      vm_id              = 9111
      ipv4_address       = "192.0.2.24/24"
      ipv4_gateway       = "192.0.2.1"
      k3s_node_ip        = "198.51.100.21"
      cpu_cores          = 6
      memory_mb          = 16384
      memory_floating_mb = 4096
      disk_size_gb       = 48
      additional_interfaces = {
        net1 = {
          bridge       = "internal"
          ipv4_address = "198.51.100.21/24"
        }
      }
    }
  }
}

run "five_node_ha" {
  command = plan

  assert {
    condition = (
      output.k3s_bootstrap_node == "k3s-server-01" &&
      output.k3s_join_url == "https://192.0.2.100:6443" &&
      output.kubeconfig_server == "https://k8s.lab.example.com:6443"
    )
    error_message = "The bootstrap, kube-vip join VIP, and direct API hostname must be consistent."
  }

  assert {
    condition = (
      alltrue([
        for name in ["k3s-server-01", "k3s-server-02", "k3s-server-03"] : output.k3s_roles[name] == "mixed"
      ]) &&
      alltrue([
        for name in ["k3s-agent-01", "k3s-agent-02"] : output.k3s_roles[name] == "worker"
      ]) &&
      length(output.schedulable_nodes) == 5 &&
      length(output.mgmt_nodes) == 3 &&
      output.app_nodes == ["k3s-agent-01", "k3s-agent-02"]
    )
    error_message = "The topology must contain three mixed mgmt nodes and two app workers."
  }

  assert {
    condition = alltrue([
      for name in local.control_plane :
      nonsensitive(local.k3s_config[name])["node-ip"] == local.k3s_node_ip[name] &&
      nonsensitive(local.k3s_config[name])["flannel-iface"] == "eth1" &&
      nonsensitive(local.k3s_config[name])["advertise-address"] == local.k3s_node_ip[name] &&
      contains(nonsensitive(local.k3s_config[name])["tls-san"], local.k3s_node_ip[name]) &&
      contains(nonsensitive(local.k3s_config[name])["tls-san"], local.k8s_api_hostname) &&
      contains(nonsensitive(local.k3s_config[name])["tls-san"], "192.0.2.100") &&
      contains(nonsensitive(local.k3s_config[name])["node-label"], "node-pool=mgmt") &&
      contains(nonsensitive(local.k3s_config[name])["node-taint"], "node-pool=mgmt:NoSchedule") &&
      nonsensitive(local.k3s_config[name])["secrets-encryption"] == true &&
      contains(nonsensitive(local.k3s_config[name])["disable"], "servicelb")
    ])
    error_message = "Mgmt servers need internal networking, API VIP/hostname SANs, the mgmt taint, secrets encryption, and ServiceLB disabled."
  }

  assert {
    condition = alltrue([
      for name in keys(var.nodes) :
      local.node_pool[name] == "apps" ? (
        nonsensitive(local.k3s_config[name])["node-ip"] == local.k3s_node_ip[name] &&
        nonsensitive(local.k3s_config[name])["flannel-iface"] == "eth1" &&
        nonsensitive(local.k3s_config[name])["node-label"] == ["node-pool=apps"] &&
        !contains(keys(nonsensitive(local.k3s_config[name])), "node-taint") &&
        !contains(keys(nonsensitive(local.k3s_config[name])), "secrets-encryption") &&
        nonsensitive(local.k3s_config[name])["server"] == "https://192.0.2.100:6443"
      ) : true
    ])
    error_message = "Workers must be untainted apps-pool members joining the kube-vip API address."
  }

  assert {
    condition = (
      nonsensitive(local.k3s_config["k3s-server-01"])["cluster-init"] == true &&
      !contains(keys(nonsensitive(local.k3s_config["k3s-server-01"])), "server") &&
      nonsensitive(local.k3s_config["k3s-server-01"])["write-kubeconfig-mode"] == "600"
    )
    error_message = "The bootstrap must initialize etcd without joining another server or exposing its kubeconfig."
  }

  assert {
    condition = alltrue([
      for name in ["k3s-server-02", "k3s-server-03"] :
      nonsensitive(local.k3s_config[name])["server"] == "https://192.0.2.100:6443" &&
      !contains(keys(nonsensitive(local.k3s_config[name])), "cluster-init")
    ])
    error_message = "Only joining servers must use the registration URL; they must not initialize a second cluster."
  }

  assert {
    condition = alltrue([
      for name in keys(var.nodes) :
      !strcontains(local.k3s_install_cmd[name], nonsensitive(var.k3s_token)) &&
      strcontains(local.k3s_install_cmd[name], "INSTALL_K3S_VERSION=v1.37.2+k3s1") &&
      strcontains(local.k3s_install_cmd[name], "sh /tmp/k3s-install.sh ${local.k3s_mode[name]}") &&
      !strcontains(local.k3s_install_cmd[name], " -s -")
    ])
    error_message = "Install commands must pin the release, use the right server/agent mode, and keep the token in the root-only config file."
  }

  assert {
    condition = (
      strcontains(local.kube_vip_manifests["10-kube-vip-daemonset.yaml"], "ghcr.io/kube-vip/kube-vip:v1.3.2") &&
      strcontains(local.kube_vip_manifests["10-kube-vip-daemonset.yaml"], "192.0.2.100") &&
      strcontains(local.kube_vip_manifests["10-kube-vip-daemonset.yaml"], "node-pool") &&
      strcontains(local.kube_vip_manifests["10-kube-vip-daemonset.yaml"], "svc_enable") &&
      strcontains(local.kube_vip_manifests["20-traefik-config.yaml"], "192.0.2.101") &&
      strcontains(local.kube_vip_manifests["20-traefik-config.yaml"], "node-pool: apps") &&
      can(yamldecode(local.kube_vip_manifests["10-kube-vip-daemonset.yaml"])) &&
      can(yamldecode(local.kube_vip_manifests["20-traefik-config.yaml"]))
    )
    error_message = "Kube-vip and Traefik seed manifests must be valid and contain the pinned VIPs and pool selectors."
  }

  assert {
    condition = alltrue([
      for name in keys(var.nodes) : can(yamldecode(templatefile("${path.root}/../../cloud-init/k3s-node.yaml", {
        hostname            = name
        fqdn                = "${name}.lab.example.com"
        ssh_user            = "ubuntu"
        ssh_authorized_keys = var.ssh_authorized_keys
        k3s_config_json     = jsonencode(nonsensitive(local.k3s_config[name]))
        k3s_install_cmd     = local.k3s_install_cmd[name]
        k3s_wait_url        = local.k3s_wait_url[name]
        k3s_mode            = local.k3s_mode[name]
        k3s_manifests       = local.k3s_mode[name] == "server" ? local.kube_vip_manifests : {}
      })))
    ])
    error_message = "Rendered cloud-init with kube-vip manifests must be valid YAML."
  }
}

run "single_mixed" {
  command = plan

  variables {
    k3s_version        = null
    k3s_channel        = "stable"
    k3s_api_endpoint   = null
    k3s_bootstrap_node = null
    k3s_cluster_init   = false
    nodes = {
      "k3s-single" = {
        role = "mixed"
      }
    }
  }

  assert {
    condition = (
      output.k3s_bootstrap_node == "k3s-single" &&
      output.k3s_join_url == null &&
      !contains(keys(nonsensitive(local.k3s_config["k3s-single"])), "server") &&
      !contains(keys(nonsensitive(local.k3s_config["k3s-single"])), "cluster-init") &&
      !contains(keys(nonsensitive(local.k3s_config["k3s-single"])), "node-ip")
    )
    error_message = "A DHCP single node must render without null join or node-IP settings."
  }
}

run "master_and_worker" {
  command = plan

  variables {
    k3s_version        = null
    k3s_api_endpoint   = null
    k3s_bootstrap_node = null
    k3s_cluster_init   = false
    nodes = {
      "k3s-master" = {
        role         = "master"
        ipv4_address = "198.51.100.30/24"
        ipv4_gateway = "198.51.100.1"
      }
      "k3s-worker" = {
        role         = "worker"
        ipv4_address = "198.51.100.31/24"
        ipv4_gateway = "198.51.100.1"
      }
    }
  }

  assert {
    condition = (
      output.k3s_roles["k3s-master"] == "master" && output.k3s_roles["k3s-worker"] == "worker" &&
      output.schedulable_nodes == ["k3s-worker"] &&
      nonsensitive(local.k3s_config["k3s-master"])["disable-agent"] == true &&
      !contains(keys(nonsensitive(local.k3s_config["k3s-master"])), "node-ip") &&
      nonsensitive(local.k3s_config["k3s-worker"])["server"] == "https://198.51.100.30:6443"
    )
    error_message = "A dedicated master must disable its agent and the worker must join its static address."
  }
}

run "legacy_aliases" {
  command = plan

  variables {
    k3s_version        = null
    k3s_api_endpoint   = null
    k3s_bootstrap_node = null
    k3s_cluster_init   = false
    nodes = {
      "k3s-server" = {
        role         = "server"
        ipv4_address = "198.51.100.40/24"
        ipv4_gateway = "198.51.100.1"
      }
      "k3s-agent" = {
        role         = "agent"
        ipv4_address = "198.51.100.41/24"
        ipv4_gateway = "198.51.100.1"
      }
    }
  }

  assert {
    condition = (
      output.k3s_roles["k3s-server"] == "mixed" && output.k3s_roles["k3s-agent"] == "worker" &&
      output.k3s_bootstrap_node == "k3s-server" &&
      output.k3s_join_url == "https://198.51.100.40:6443" &&
      local.k3s_mode["k3s-server"] == "server" &&
      local.k3s_mode["k3s-agent"] == "agent"
    )
    error_message = "Legacy server/agent roles must normalize to mixed/worker and install server/agent modes."
  }
}

run "unknown_role" {
  command = plan

  variables {
    k3s_api_endpoint   = null
    k3s_bootstrap_node = null
    k3s_cluster_init   = false
    nodes = {
      "invalid" = { role = "unknown" }
    }
  }

  expect_failures = [var.nodes]
}

run "no_schedulable_node" {
  command = plan

  variables {
    k3s_version        = null
    k3s_api_endpoint   = null
    k3s_bootstrap_node = null
    k3s_cluster_init   = false
    nodes = {
      "k3s-master" = {
        role         = "master"
        ipv4_address = "198.51.100.30/24"
        ipv4_gateway = "198.51.100.1"
      }
    }
  }

  expect_failures = [var.nodes]
}

run "ha_without_cluster_init" {
  command = plan

  variables {
    k3s_cluster_init = false
  }

  expect_failures = [var.nodes]
}

run "even_ha_control_plane" {
  command = plan

  variables {
    nodes = {
      "k3s-server-01" = {
        role         = "mixed"
        ipv4_address = "198.51.100.10/24"
        ipv4_gateway = "198.51.100.1"
      }
      "k3s-server-02" = {
        role         = "mixed"
        ipv4_address = "198.51.100.11/24"
        ipv4_gateway = "198.51.100.1"
      }
    }
  }

  expect_failures = [var.nodes]
}

run "ha_without_version_pin" {
  command = plan

  variables {
    k3s_version = null
  }

  expect_failures = [var.nodes]
}

run "unknown_bootstrap_node" {
  command = plan

  variables {
    k3s_bootstrap_node = "missing"
  }

  expect_failures = [var.nodes]
}

run "empty_token" {
  command = plan

  variables {
    k3s_token = ""
  }

  expect_failures = [var.k3s_token]
}
