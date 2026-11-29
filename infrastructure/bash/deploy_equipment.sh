#!/usr/bin/env bash
# Desplega els equips de la delegació a partir dels templates (clons enllaçats)
# Ús: deploy_equipment.sh            -> desplega
#     BOOT_TEST=1 deploy_equipment.sh -> desplega i prova l'arrencada de cada clon
#     deploy_equipment.sh --delete   -> esborra els equips de l'inventari
set -eo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/common.sh"
source "$SCRIPT_DIR/vbox_lib.sh"

INVENTORY="${CONFIGS_DIR}/equipment.csv"
BOOT_TEST="${BOOT_TEST:-0}"

check_equipment_prereqs() {
    [[ -f "$INVENTORY" ]] || { log_error "No existeix $INVENTORY"; exit 1; }
    local t
    for t in "$TPL_SERVER" "$TPL_DESKTOP"; do
        has_snapshot "$t" "$TPL_SNAPSHOT" || {
            log_error "Falta el template '$t' (executa: make create_templates)"; exit 1; }
    done
    mkdir -p "${BUILD_DIR}/screenshots"
}

boot_test() {
    local name="$1"
    log_info "Prova d'arrencada de '$name'"
    "$VBOXMANAGE_BIN" startvm "$name" --type headless
    sleep 90
    "$VBOXMANAGE_BIN" controlvm "$name" screenshotpng "${BUILD_DIR}/screenshots/${name}.png" || true
    "$VBOXMANAGE_BIN" controlvm "$name" acpipowerbutton || true
    wait_poweroff "$name" 120 || "$VBOXMANAGE_BIN" controlvm "$name" poweroff
    log_ok "'$name' arrenca correctament (captura a build/screenshots/${name}.png)"
}

deploy_clone() {
    local name="$1" kind="$2" ram="$3" cpus="$4" net="$5" mac="$6"
    local tpl group

    case "$kind" in
        server)  tpl="$TPL_SERVER";  group="$VM_SERVERS_GROUP" ;;
        printer) tpl="$TPL_SERVER";  group="$VM_PRINTERS_GROUP" ;;
        desktop) tpl="$TPL_DESKTOP"; group="$VM_DESKTOPS_GROUP" ;;
        *) log_error "Tipus desconegut '$kind' per a '$name'"; return 1 ;;
    esac

    if vm_exists "$name"; then
        log_warn "'$name' ja existeix. S'omet."
        return 0
    fi

    log_info "Clonant '$name' <- $tpl (enllaçat) | $net | $mac"
    "$VBOXMANAGE_BIN" clonevm "$tpl" --snapshot "$TPL_SNAPSHOT" --options link \
        --name "$name" --groups "$group" --register

    "$VBOXMANAGE_BIN" modifyvm "$name" \
        --memory "$ram" --cpus "$cpus" \
        --nic1 intnet --intnet1 "$net" --macaddress1 "$mac" --cableconnected1 on

    # El hostname del clon s'obté del número de sèrie DMI (vcorp-firstboot)
    "$VBOXMANAGE_BIN" setextradata "$name" \
        "VBoxInternal/Devices/pcbios/0/Config/DmiSystemSerial" "$name"

    if [[ "$BOOT_TEST" == "1" ]]; then
        boot_test "$name"
    fi
    log_ok "'$name' desplegat"
}

delete_equipment() {
    local name rest
    while IFS=';' read -r -u 3 name rest; do
        [[ -z "$name" || "$name" == \#* ]] && continue
        if vm_exists "$name"; then
            [[ "$(vm_state "$name")" == "running" ]] && "$VBOXMANAGE_BIN" controlvm "$name" poweroff || true
            "$VBOXMANAGE_BIN" unregistervm "$name" --delete
            log_ok "'$name' esborrat"
        fi
    done 3< "$INVENTORY"
}

if [[ "${1:-}" == "--delete" ]]; then
    delete_equipment
    exit 0
fi

check_equipment_prereqs

while IFS=';' read -r -u 3 name kind ram cpus net mac ip desc; do
    [[ -z "$name" || "$name" == \#* ]] && continue
    deploy_clone "$name" "$kind" "$ram" "$cpus" "$net" "$mac"
done 3< "$INVENTORY"

# pve01 (Proxmox VE): instal·lació específica, no parteix de cap template
if [[ -x "$SCRIPT_DIR/deploy_pve01.sh" ]]; then
    "$SCRIPT_DIR/deploy_pve01.sh"
else
    log_warn "deploy_pve01.sh encara no existeix: s'omet pve01"
fi

log_ok "Desplegament d'equips completat"
