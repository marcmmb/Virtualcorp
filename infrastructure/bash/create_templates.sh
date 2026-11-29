#!/usr/bin/env bash
# Crea els templates Debian Server i Desktop amb instal·lació desatesa
set -eo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/common.sh"
source "$SCRIPT_DIR/iso_lib.sh"
source "$SCRIPT_DIR/vbox_lib.sh"

check_template_prereqs() {
    local c f
    for c in xorriso curl sha256sum ssh; do
        command -v "$c" >/dev/null || { log_error "Falta l'eina '$c'"; exit 1; }
    done
    for f in "$AUDIT_PUB_KEY_FILE" "$SYSADMIN_PUB_KEY_FILE" "$SYSADMIN_PRIVATE_KEY_FILE" \
             "${CONFIGS_DIR}/preseed/preseed.cfg.tpl"; do
        [[ -f "$f" ]] || { log_error "No existeix $f"; exit 1; }
    done
    [[ -f "${CONFIGS_DIR}/secrets.env" ]] || {
        log_error "Falta configs/secrets.env (copia secrets.env.example)"; exit 1; }
    SYSADMIN_PASSWORD_HASH="$(sed -n "s/^SYSADMIN_PASSWORD_HASH='\(.*\)'\$/\1/p" "${CONFIGS_DIR}/secrets.env")"
    [[ "${SYSADMIN_PASSWORD_HASH:0:3}" == "\$6\$" ]] || {
        log_error "Llegit de ${CONFIGS_DIR}/secrets.env: inici=[${SYSADMIN_PASSWORD_HASH:0:3}] longitud=${#SYSADMIN_PASSWORD_HASH}"; exit 1; }
    mkdir -p "$BUILD_DIR"
}

verify_template() {
    local name="$1"
    local opts=(-o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null
                -o LogLevel=ERROR -i "$SYSADMIN_PRIVATE_KEY_FILE" -p "$TPL_VERIFY_PORT")

    log_info "Verificant '$name' per SSH (NAT temporal, port $TPL_VERIFY_PORT)"
    "$VBOXMANAGE_BIN" modifyvm "$name" --natpf1 "verify,tcp,127.0.0.1,${TPL_VERIFY_PORT},,22"
    "$VBOXMANAGE_BIN" startvm "$name" --type headless
    wait_ssh 127.0.0.1 "$TPL_VERIFY_PORT" 300
    sleep 5

    ssh "${opts[@]}" sysadmin@127.0.0.1 '
        echo "== Template";             cat /etc/vcorp-template
        echo "== Claus autoritzades";   ssh-keygen -lf ~/.ssh/authorized_keys
        echo "== Xarxa";                grep dhcp /etc/network/interfaces
        echo "== sudo";                 sudo -n true && echo "sudo OK"
        echo "== Paquets escriptori";   dpkg -l lxqt-core falkon sddm 2>/dev/null | grep ^ii || echo "(cap: template server)"
        echo "== Paquets no desitjats"; dpkg -l | grep -E "^ii +(firefox|libreoffice)" || echo "OK: ni firefox ni libreoffice"
        echo "== Disc";                 df -h /
    ' | tee "${BUILD_DIR}/${name}/verify.txt"

    # Tornar a deixar el template "verge" per clonar
    ssh "${opts[@]}" sysadmin@127.0.0.1 \
        'sudo rm -f /etc/ssh/ssh_host_*; sudo truncate -s 0 /etc/machine-id; sudo rm -f /var/lib/dbus/machine-id; sudo poweroff' || true
    wait_poweroff "$name" 300
    "$VBOXMANAGE_BIN" modifyvm "$name" --natpf1 delete verify
    log_ok "Verificació de '$name' desada a build/${name}/verify.txt"
}

build_template() {
    local name="$1" disk_mb="$2" packages="$3" recommends="$4"

    if has_snapshot "$name" "$TPL_SNAPSHOT"; then
        log_ok "El template '$name' ja existeix. S'omet."
        return 0
    fi
    if vm_exists "$name"; then
        log_error "'$name' existeix però sense snapshot '$TPL_SNAPSHOT'. Esborra-la: make delete_templates"
        return 1
    fi

    log_info "=========================================="
    log_info "Creant template: $name"
    log_info "=========================================="

    build_debian_auto_iso "$name" "$packages" "$recommends"
    create_install_vm "$name" "$VM_TEMPLATES_GROUP" "$TPL_INSTALL_MEMORY" \
        "$TPL_INSTALL_CPUS" "$disk_mb" "${BUILD_DIR}/${name}/${name}.iso"

    log_info "Instal·lació desatesa en curs (pot trigar 15-40 min)"
    "$VBOXMANAGE_BIN" startvm "$name" --type headless
    wait_poweroff "$name" 5400

    detach_dvd "$name"
    if [[ "$TPL_VERIFY" == "1" ]]; then
        verify_template "$name"
    fi

    # El template no queda connectat a cap xarxa (cap NAT fora de router0)
    "$VBOXMANAGE_BIN" modifyvm "$name" --nic1 null
    "$VBOXMANAGE_BIN" snapshot "$name" take "$TPL_SNAPSHOT" \
        --description "Debian ${DEBIAN_VERSION} - base per a clons enllaçats"
    log_ok "Template '$name' creat"
}

check_template_prereqs
fetch_iso "$DEBIAN_URL" "$DEBIAN_ISO" "$DEBIAN_SHA256"

build_template "$TPL_SERVER"  "$TPL_SERVER_DISK_MB"  "$TPL_SERVER_PACKAGES"  false
build_template "$TPL_DESKTOP" "$TPL_DESKTOP_DISK_MB" "$TPL_DESKTOP_PACKAGES" true

log_ok "Templates creats: $TPL_SERVER, $TPL_DESKTOP"
