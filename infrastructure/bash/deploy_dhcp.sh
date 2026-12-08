#!/usr/bin/env bash
# VirtualCorp - Desplegament complet del servei DHCP (target make deploy_dhcp)
#   1. Inicia els routers (Ansible)            4. Terraform: plan + apply (dhcp01)
#   2. Inicia pve01 si cal (VirtualBox)        5. Ansible: Kea + relays RouterOS
#   3. Comprova l'accés a pve01 per la VPN
set -eo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/common.sh"

TF_DIR="${PROJECT_ROOT}/infrastructure/terraform/proxmox"
ANSIBLE_DIR="${PROJECT_ROOT}/automation/ansible"
PVE_IP="${PVE_IP:-10.15.0.133}"

log_info "1/5 Iniciant els routers"
(cd "$ANSIBLE_DIR" && ansible-playbook playbooks/start_routers.yml)

log_info "2/5 Iniciant pve01 si està aturat"
"$VBOXMANAGE_BIN" list runningvms | grep -q '"pve01"' || "$VBOXMANAGE_BIN" startvm pve01 --type headless

log_info "3/5 Esperant l'API de Proxmox a https://${PVE_IP}:8006 (via VPN)"
for _ in $(seq 1 40); do
    curl -ks --max-time 3 "https://${PVE_IP}:8006/" >/dev/null && break
    sleep 5
done
curl -ks --max-time 3 "https://${PVE_IP}:8006/" >/dev/null || {
    log_error "pve01 no és accessible. Activa la VPN: sudo wg-quick up vcorp-wg"; exit 1; }
[[ -f "$TF_DIR/terraform.local.tfvars" ]] || {
    log_error "Falta $TF_DIR/terraform.local.tfvars (vegeu el README de Terraform)"; exit 1; }

log_info "4/5 Terraform: contenidor dhcp01"
cd "$TF_DIR"
terraform init -input=false
terraform validate
terraform plan -input=false -var-file=terraform.local.tfvars -out=tfplan
terraform apply -input=false tfplan
rm -f tfplan

log_info "5/5 Ansible: Kea DHCP a dhcp01 i relays a RouterOS"
cd "$ANSIBLE_DIR"
ansible-galaxy collection install -r requirements.yml
ansible-playbook --syntax-check playbooks/configure_dhcp_dns.yml
ansible-playbook playbooks/configure_dhcp_dns.yml

log_ok "Servei DHCP desplegat"
