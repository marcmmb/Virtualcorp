ifeq ($(wildcard .env),)
$(error Missing .env; create it from .env.example with: cp .env.example .env)
endif

include .env

export PROJECT_ROOT ARTIFACTS_DIR CONFIGS_DIR SSH_PUBLIC_KEY_DIR SSH_PRIVATE_KEY_DIR
export ROUTEROS_VERSION ROUTEROS_VDI_FILENAME ROUTEROS_VDI_PATH ROUTEROS_BOX_NAME ROUTEROS_BOX_FILE
export VBOX_ROOT_GROUP VM_ROUTERS_GROUP VM_TEMPLATES_GROUP VBOXMANAGE_BIN

BASH_DIR := $(PROJECT_ROOT)/infrastructure/bash
BOOTSTRAP_DIR := $(PROJECT_ROOT)/automation/scripts/bootstrap

.PHONY: help deploy-routers delete-routers reset-routers reset_routers ssh-keys routeros-box create_templates delete_templates deploy_equipment delete_equipment deploy_pve01 deploy_dhcp deploy_dns

help:
	@printf '%s\n' \
	  'Targets:' \
	  '  deploy-routers  Create and configure the router VMs' \
	  '  delete-routers  Delete the router VM group' \
	  '  reset-routers   Delete and redeploy the router VMs' \
	  '  ssh-keys        Generate the project SSH keys' \
	  '  routeros-box    Build the RouterOS Vagrant box'

deploy-routers:
	"$(BASH_DIR)/deploy_routers.sh"

delete-routers:
	"$(BASH_DIR)/del_vbox_group.sh" --routers

reset-routers:
	"$(BASH_DIR)/del_vbox_group.sh" --routers
	"$(BASH_DIR)/deploy_routers.sh"

# Keep the original target name available for existing callers.
reset_routers: reset-routers

ssh-keys:
	"$(BOOTSTRAP_DIR)/create_ssh_keys.sh"

routeros-box:
	"$(BOOTSTRAP_DIR)/create_mikrotik_box.sh"

# Crea els dos templates Debian (server i desktop)
create_templates:
	"$(BASH_DIR)/create_templates.sh"

# Esborra els templates (només si no tenen clons enllaçats)
delete_templates:
	-VBoxManage unregistervm tpl-debian-server --delete
	-VBoxManage unregistervm tpl-debian-desktop --delete

# Desplega servidors, impressores, escriptoris i pve01
deploy_equipment: create_templates
	"$(BASH_DIR)/deploy_equipment.sh"

# Esborra els equips desplegats (no els templates)
delete_equipment:
	"$(BASH_DIR)/deploy_equipment.sh" --delete

# Instal·lació desatesa de Proxmox VE a pve01
deploy_pve01:
	"$(BASH_DIR)/deploy_pve01.sh"

# Desplegament complet del servei DHCP (Terraform dhcp01 + Ansible Kea i relays)
deploy_dhcp:
	"$(BASH_DIR)/deploy_dhcp.sh"

# Desplegament complet del servei DNS (Terraform dhcp01+dns01, Kea, BIND9 i relays)
deploy_dns:
	"$(BASH_DIR)/deploy_dns.sh"
