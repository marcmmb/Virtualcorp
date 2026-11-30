# VirtualCorp - Delegació 15 - Instal·lació desatesa de Proxmox VE (pve01)
# Els marcadors els omple deploy_pve01.sh a partir de configs/vcorp.conf

[global]
keyboard = "es"
country = "es"
fqdn = "@@FQDN@@"
mailto = "@@MAILTO@@"
timezone = "Europe/Madrid"
root-password-hashed = "@@ROOT_HASH@@"
root-ssh-keys = @@ROOT_SSH_KEYS@@
reboot-mode = "power-off"

[network]
source = "from-answer"
cidr = "@@CIDR@@"
gateway = "@@GW@@"
dns = "@@DNS@@"
filter.ID_NET_NAME = "enp0s3"

[disk-setup]
filesystem = "ext4"
disk-list = ["sda"]
