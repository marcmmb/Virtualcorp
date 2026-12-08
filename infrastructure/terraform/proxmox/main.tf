# VirtualCorp - Delegació 15 - Infraestructura Proxmox gestionada amb Terraform

terraform {
  required_version = ">= 1.6.0"

  required_providers {
    proxmox = {
      source  = "bpg/proxmox"
      version = "~> 0.112.0"
    }
  }
}

provider "proxmox" {
  endpoint  = var.proxmox_endpoint
  api_token = "${var.proxmox_api_token_id}=${var.proxmox_api_token_secret}"
  insecure  = var.proxmox_insecure
}

locals {
  ssh_public_keys = [for f in var.ssh_public_key_files : trimspace(file("${path.module}/${f}"))]
}

# ---------------------------------------------------------------
# dhcp01: contenidor LXC Debian 13 sense privilegis per a Kea DHCP
# ---------------------------------------------------------------
resource "proxmox_virtual_environment_container" "dhcp01" {
  node_name     = var.proxmox_node
  vm_id         = var.dhcp01.vm_id
  description   = "VirtualCorp delegació 15 - Kea DHCPv4. Gestionat per Terraform."
  tags          = ["vcorp", "dhcp", "terraform"]
  unprivileged  = true
  started       = true
  start_on_boot = true

  # Debian 13 amb systemd necessita nesting en contenidors sense privilegis
  features {
    nesting = true
  }

  operating_system {
    template_file_id = var.lxc_template
    type             = "debian"
  }

  cpu {
    cores = var.dhcp01.cores
  }

  memory {
    dedicated = var.dhcp01.memory_mb
    swap      = var.dhcp01.swap_mb
  }

  disk {
    datastore_id = var.lxc_datastore
    size         = var.dhcp01.disk_gb
  }

  network_interface {
    name   = "eth0"
    bridge = var.lxc_bridge
  }

  initialization {
    hostname = var.dhcp01.hostname

    ip_config {
      ipv4 {
        address = var.dhcp01.ipv4
        gateway = var.dhcp01.gateway
      }
    }

    dns {
      domain  = var.domain
      servers = var.dhcp01.dns_servers
    }

    user_account {
      keys = local.ssh_public_keys
    }
  }
}

output "dhcp01" {
  description = "Dades del contenidor dhcp01"
  value = {
    vm_id    = proxmox_virtual_environment_container.dhcp01.vm_id
    hostname = var.dhcp01.hostname
    ipv4     = var.dhcp01.ipv4
    gateway  = var.dhcp01.gateway
    bridge   = var.lxc_bridge
    template = var.lxc_template
  }
}
