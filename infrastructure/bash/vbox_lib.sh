#!/usr/bin/env bash
# Funcions comunes de VirtualBox (templates i desplegament)

vm_exists() { "$VBOXMANAGE_BIN" showvminfo "$1" &>/dev/null; }

vm_state() {
    "$VBOXMANAGE_BIN" showvminfo "$1" --machinereadable | grep '^VMState=' | cut -d'"' -f2
}

vm_dir() {
    dirname "$("$VBOXMANAGE_BIN" showvminfo "$1" --machinereadable | grep '^CfgFile=' | cut -d'"' -f2)"
}

has_snapshot() {
    "$VBOXMANAGE_BIN" snapshot "$1" list --machinereadable 2>/dev/null \
        | grep -q "^SnapshotName.*=\"$2\"$"
}

wait_poweroff() {
    local vm="$1" timeout="${2:-3600}" elapsed=0 state
    log_info "Esperant que '$vm' s'apagui (màx $((timeout / 60)) min)..."
    while true; do
        state="$(vm_state "$vm")"
        [[ "$state" == "poweroff" ]] && break
        if [[ "$state" == "aborted" ]]; then
            log_error "'$vm' s'ha aturat de manera anòmala"; return 1
        fi
        if (( elapsed >= timeout )); then
            log_error "Timeout esperant '$vm'"; return 1
        fi
        sleep 15
        elapsed=$((elapsed + 15))
        if (( elapsed % 300 == 0 )); then log_info "  ... $((elapsed / 60)) min"; fi
    done
    log_ok "'$vm' apagada"
}

# create_install_vm <nom> <grup> <ram_mb> <cpus> <disc_mb> <iso>
create_install_vm() {
    local name="$1" group="$2" mem="$3" cpus="$4" disk_mb="$5" iso="$6" dir

    log_info "Creant VM '$name'"
    "$VBOXMANAGE_BIN" createvm --name "$name" --ostype Debian_64 \
        --groups "$group" --register
    "$VBOXMANAGE_BIN" modifyvm "$name" \
        --memory "$mem" --cpus "$cpus" --firmware bios \
        --graphicscontroller vmsvga --vram 16 --audio-enabled off \
        --nic1 nat --cableconnected1 on \
        --boot1 disk --boot2 dvd --boot3 none --boot4 none

    dir="$(vm_dir "$name")"
    "$VBOXMANAGE_BIN" storagectl "$name" --name SATA --add sata \
        --controller IntelAhci --portcount 2
    "$VBOXMANAGE_BIN" createmedium disk --filename "$dir/$name.vdi" \
        --size "$disk_mb" --format VDI
    "$VBOXMANAGE_BIN" storageattach "$name" --storagectl SATA --port 0 \
        --device 0 --type hdd --medium "$dir/$name.vdi"
    "$VBOXMANAGE_BIN" storageattach "$name" --storagectl SATA --port 1 \
        --device 0 --type dvddrive --medium "$iso"
}

detach_dvd() {
    "$VBOXMANAGE_BIN" storageattach "$1" --storagectl SATA --port 1 \
        --device 0 --type dvddrive --medium emptydrive
}
