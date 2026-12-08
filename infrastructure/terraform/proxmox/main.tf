# VirtualCorp - Delegació 15 - Infraestructura Proxmox gestionada amb Terraform

terraform {
  required_version = ">= 1.6.0"

  required_providers {
    proxmox = {
      source  = "bpg/proxmox"
      version = "~> 0.112.0"
    }
    local = {
      source  = "hashicorp/local"
      version = "~> 2.5"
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
# IP estàtica: el servidor DHCP no pot dependre de si mateix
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

# ---------------------------------------------------------------
# dns01: contenidor LXC Debian 13 sense privilegis per a BIND9
# IPv4 per DHCP: Kea li dona 10.15.0.137 per reserva de la MAC fixa
# ---------------------------------------------------------------
resource "proxmox_virtual_environment_container" "dns01" {
  node_name     = var.proxmox_node
  vm_id         = var.dns01.vm_id
  description   = "VirtualCorp delegació 15 - BIND9 DNS. Gestionat per Terraform. IP per reserva DHCP."
  tags          = ["vcorp", "dns", "terraform"]
  unprivileged  = true
  started       = true
  start_on_boot = true

  features {
    nesting = true
  }

  operating_system {
    template_file_id = var.lxc_template
    type             = "debian"
  }

  cpu {
    cores = var.dns01.cores
  }

  memory {
    dedicated = var.dns01.memory_mb
    swap      = var.dns01.swap_mb
  }

  disk {
    datastore_id = var.lxc_datastore
    size         = var.dns01.disk_gb
  }

  # MAC local fixa (02:...) perquè Kea la reservi: 0x89 = 137
  network_interface {
    name        = "eth0"
    bridge      = var.lxc_bridge
    mac_address = var.dns01.mac_address
  }

  initialization {
    hostname = var.dns01.hostname

    ip_config {
      ipv4 {
        address = "dhcp"
      }
    }

    user_account {
      keys = local.ssh_public_keys
    }
  }
}

# ---------------------------------------------------------------
# Inventari Ansible dels serveis (generat; no s'edita a mà)
# ---------------------------------------------------------------
locals {
  ansible_inventory = {
    all = {
      children = {
        proxmox_lxc = {
          vars = {
            proxmox_node = var.proxmox_node
          }
          children = {
            terraform_services = {
              hosts = {
                (var.dhcp01.hostname) = {
                  hostname          = var.dhcp01.hostname
                  vcorp_vmid        = proxmox_virtual_environment_container.dhcp01.vm_id
                  vcorp_mac_address = lower(proxmox_virtual_environment_container.dhcp01.network_interface[0].mac_address)
                  vcorp_network     = "privada"
                  vcorp_ipv4_cidr   = var.dhcp01.ipv4
                  ansible_host      = split("/", var.dhcp01.ipv4)[0]
                }
                (var.dns01.hostname) = {
                  hostname          = var.dns01.hostname
                  vcorp_vmid        = proxmox_virtual_environment_container.dns01.vm_id
                  vcorp_mac_address = lower(proxmox_virtual_environment_container.dns01.network_interface[0].mac_address)
                  vcorp_network     = "privada"
                  # Sense IP: Kea l'assigna per reserva (terraform_service_ip_assignments)
                }
              }
            }
            kea_dhcp = {
              hosts = { (var.dhcp01.hostname) = {} }
            }
            bind_dns = {
              hosts = { (var.dns01.hostname) = {} }
            }
          }
        }
      }
    }
  }
}

resource "local_file" "ansible_inventory" {
  filename        = "${path.module}/../../../automation/ansible/inventories/proxmox_lxc.yml"
  content         = yamlencode(local.ansible_inventory)
  file_permission = "0644"

  depends_on = [
    proxmox_virtual_environment_container.dhcp01,
    proxmox_virtual_environment_container.dns01,
  ]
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

output "dns01" {
  description = "Dades del contenidor dns01"
  value = {
    vm_id       = proxmox_virtual_environment_container.dns01.vm_id
    hostname    = var.dns01.hostname
    mac_address = var.dns01.mac_address
    ipv4        = "dhcp (reserva Kea: vegeu terraform_service_ip_assignments)"
    bridge      = var.lxc_bridge
  }
}
