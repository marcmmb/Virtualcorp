#!/usr/bin/env bash
# Instal·lació desatesa de Proxmox VE a pve01 (no parteix de cap template)
set -eo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/common.sh"
source "$SCRIPT_DIR/iso_lib.sh"
source "$SCRIPT_DIR/vbox_lib.sh"

PVE_BUILD="${BUILD_DIR}/${PVE_NAME}"
PVE_AUTO_ISO="${PVE_BUILD}/${PVE_NAME}-auto.iso"

check_pve_prereqs() {
    command -v proxmox-auto-install-assistant >/dev/null || {
        log_error "Falta proxmox-auto-install-assistant"; exit 1; }
    [[ "$PVE_SHA256" =~ ^[0-9a-f]{64}$ ]] || {
        log_error "PVE_SHA256 no és vàlid a configs/vcorp.conf"; exit 1; }
    SYSADMIN_PASSWORD_HASH="$(sed -n "s/^SYSADMIN_PASSWORD_HASH='\(.*\)'\$/\1/p" "${CONFIGS_DIR}/secrets.env")"
    [[ "${SYSADMIN_PASSWORD_HASH:0:3}" == "\$6\$" ]] || {
        log_error "Hash de contrasenya no vàlid a configs/secrets.env"; exit 1; }
}

build_answer_file() {
    local keys="" k f
    for f in "$AUDIT_PUB_KEY_FILE" "$SYSADMIN_PUB_KEY_FILE"; do
        k="$(head -n1 "$f" | tr -d '\r\n')"
        keys+="\"${k}\", "
    done
    keys="[${keys%, }]"

    mkdir -p "$PVE_BUILD"
    sed -e "s|@@FQDN@@|${PVE_NAME}.${DOMAIN}|" \
        -e "s|@@MAILTO@@|sysadmin@${DOMAIN}|" \
        -e "s|@@ROOT_HASH@@|${SYSADMIN_PASSWORD_HASH}|" \
        -e "s|@@ROOT_SSH_KEYS@@|${keys}|" \
        -e "s|@@CIDR@@|${PVE_CIDR}|" \
        -e "s|@@GW@@|${PVE_GW}|" \
        -e "s|@@DNS@@|${PVE_DNS}|" \
        "${CONFIGS_DIR}/proxmox/answer.toml.tpl" > "${PVE_BUILD}/answer.toml"

    if grep -q '@@[A-Z_]*@@' "${PVE_BUILD}/answer.toml"; then
        log_error "Queden marcadors sense substituir a ${PVE_BUILD}/answer.toml"; return 1
    fi

    log_info "Validant answer.toml"
    proxmox-auto-install-assistant validate-answer "${PVE_BUILD}/answer.toml"
}

build_pve_iso() {
    log_info "Generant ISO desatesa de Proxmox VE"
    rm -f "$PVE_AUTO_ISO"
    proxmox-auto-install-assistant prepare-iso "${ISO_DIR}/${PVE_ISO}" \
        --fetch-from iso \
        --answer-file "${PVE_BUILD}/answer.toml" \
        --output "$PVE_AUTO_ISO"
    log_ok "ISO generada: $PVE_AUTO_ISO"
}

create_pve_vm() {
    create_install_vm "$PVE_NAME" "$VM_SERVERS_GROUP" "$PVE_MEMORY" \
        "$PVE_CPUS" "$PVE_DISK_MB" "$PVE_AUTO_ISO"

    # Xarxa privada (sense NAT), MAC fixa, mode promiscu per al bridge vmbr0
    # i virtualització anidada per a KVM
    "$VBOXMANAGE_BIN" modifyvm "$PVE_NAME" \
        --nic1 intnet --intnet1 privada --macaddress1 "$PVE_MAC" \
        --nicpromisc1 allow-all --cableconnected1 on \
        --nested-hw-virt on --ioapic on

    "$VBOXMANAGE_BIN" showvminfo "$PVE_NAME" --machinereadable | grep -q '^nested-hw-virt="on"' || {
        log_error "No s'ha pogut activar la virtualització anidada a $PVE_NAME"; return 1; }
    log_ok "Virtualització anidada activada a $PVE_NAME"
}

# ---------------------------------------------------------------
if vm_exists "$PVE_NAME"; then
    log_warn "'$PVE_NAME' ja existeix. S'omet."
    exit 0
fi

log_info "=========================================="
log_info "Desplegant $PVE_NAME (Proxmox VE $PVE_VERSION)"
log_info "=========================================="

check_pve_prereqs
fetch_iso "$PVE_URL" "$PVE_ISO" "$PVE_SHA256"
build_answer_file
build_pve_iso
create_pve_vm

log_info "Instal·lació desatesa de Proxmox en curs (10-20 min)"
"$VBOXMANAGE_BIN" startvm "$PVE_NAME" --type headless
wait_poweroff "$PVE_NAME" 3600

detach_dvd "$PVE_NAME"
log_info "Arrencant $PVE_NAME des del disc"
"$VBOXMANAGE_BIN" startvm "$PVE_NAME" --type headless

log_ok "$PVE_NAME instal·lat: https://${PVE_IP}:8006 (des de la xarxa interna)"
