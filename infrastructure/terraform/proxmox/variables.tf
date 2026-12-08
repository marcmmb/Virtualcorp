# VirtualCorp - Delegació 15 - Variables del projecte Terraform (Proxmox)
# Els valors secrets (token) es passen amb terraform.local.tfvars (ignorat per Git)
# o amb variables d'entorn TF_VAR_...

variable "proxmox_endpoint" {
  description = "URL de l'API de Proxmox VE (accessible per la VPN WireGuard)"
  type        = string
  default     = "https://10.15.0.133:8006/"
}

variable "proxmox_insecure" {
  description = "Acceptar el certificat autosignat de pve01 (laboratori)"
  type        = bool
  default     = true
}

variable "proxmox_node" {
  description = "Nom del node Proxmox"
  type        = string
  default     = "pve01"
}

variable "proxmox_api_token_id" {
  description = "Identificador del token API (usuari@realm!token)"
  type        = string
  default     = "terraform@pve!tf"
}

variable "proxmox_api_token_secret" {
  description = "Secret del token API. NO es versiona."
  type        = string
  sensitive   = true
}

variable "ssh_public_key_files" {
  description = "Claus públiques SSH autoritzades a root dels contenidors"
  type        = list(string)
  default = [
    "../../../configs/ssh/vcorp_auditor.pub",
    "../../../configs/ssh/vcorp_sysadmin.pub",
  ]
}

variable "lxc_template" {
  description = "Plantilla LXC Debian 13 carregada al node (pveam download local ...)"
  type        = string
  default     = "local:vztmpl/debian-13-standard_13.6-1_amd64.tar.zst"
}

variable "lxc_bridge" {
  description = "Bridge de Proxmox connectat a la xarxa interna privada (VirtualBox intnet privada)"
  type        = string
  default     = "vmbr0"
}

variable "lxc_datastore" {
  description = "Emmagatzematge dels discos dels contenidors"
  type        = string
  default     = "local-lvm"
}

variable "domain" {
  description = "Domini intern de VirtualCorp"
  type        = string
  default     = "virtualcorp.lan"
}

# Pla d'adreçament i recursos del contenidor dhcp01
variable "dhcp01" {
  description = "Contenidor Kea DHCP"
  type = object({
    vm_id       = number
    hostname    = string
    ipv4        = string
    gateway     = string
    dns_servers = list(string)
    cores       = number
    memory_mb   = number
    swap_mb     = number
    disk_gb     = number
  })
  default = {
    vm_id       = 201
    hostname    = "dhcp01"
    ipv4        = "10.15.0.136/26"
    gateway     = "10.15.0.129"
    dns_servers = ["8.8.8.8"] # provisional fins que existeixi dns01 (10.15.0.137)
    cores       = 1
    memory_mb   = 512
    swap_mb     = 512
    disk_gb     = 6
  }
}

# Pla i recursos del contenidor dns01 (IPv4 per DHCP amb MAC fixa)
variable "dns01" {
  description = "Contenidor BIND9 DNS"
  type = object({
    vm_id       = number
    hostname    = string
    mac_address = string
    cores       = number
    memory_mb   = number
    swap_mb     = number
    disk_gb     = number
  })
  default = {
    vm_id       = 202
    hostname    = "dns01"
    mac_address = "02:00:00:00:00:89" # local (bit 0x02), fixa; 0x89 = 137 -> 10.15.0.137
    cores       = 1
    memory_mb   = 512
    swap_mb     = 512
    disk_gb     = 6
  }
}
