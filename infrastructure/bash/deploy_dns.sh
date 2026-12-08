#!/usr/bin/env bash
# VirtualCorp - Desplegament complet del servei DNS (target make deploy_dns)
# Terraform (dhcp01 + dns01 + inventari) -> Ansible (Kea + lease de dns01 + BIND9 + relays) -> comprovació
set -eo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/common.sh"

DNS_IP="${DNS_IP:-10.15.0.137}"
DOMAIN="${DNS_DOMAIN:-marcmalavefp23}"

# Mateix flux que deploy_dhcp: routers, pve01, Terraform i playbook de serveis (inclou BIND9)
"$SCRIPT_DIR/deploy_dhcp.sh"

log_info "Comprovant el servei DNS a ${DNS_IP}"
for q in "websrv.${DOMAIN}.com" "dbsrv.${DOMAIN}.lan" "printer.planta02.${DOMAIN}.lan" "example.com"; do
    ans="$(dig +short @"${DNS_IP}" "$q" A | tail -1)"
    [[ -n "$ans" ]] || { log_error "Sense resposta per a $q"; exit 1; }
    log_ok "$q -> $ans"
done
log_ok "Servei DNS desplegat"
