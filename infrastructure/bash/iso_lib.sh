#!/usr/bin/env bash
# Funcions per descarregar, verificar i remasteritzar ISOs

fetch_iso() {
    local url="$1" file="$2" sha="$3"
    local path="${ISO_DIR}/${file}"

    mkdir -p "$ISO_DIR"

    if [[ ! -f "$path" ]]; then
        log_info "Descarregant $file"
        curl -fL --retry 3 -o "${path}.part" "$url" || {
            rm -f "${path}.part"
            log_error "No s'ha pogut descarregar $url (no es canvia de versió automàticament)"
            return 1
        }
        mv "${path}.part" "$path"
    fi

    log_info "Verificant SHA256 de $file"
    echo "${sha}  ${path}" | sha256sum -c --status || {
        log_error "SHA256 incorrecte per a $file. Revisa la versió/hash a configs/vcorp.conf"
        return 1
    }
    log_ok "$file verificada"
}

# build_debian_auto_iso <nom> <paquets> <recommends true|false>
build_debian_auto_iso() {
    local name="$1" packages="$2" recommends="$3"
    local work="${BUILD_DIR}/${name}"
    local out="${work}/${name}.iso"
    local boot_args="auto=true priority=critical preseed/file=/cdrom/preseed.cfg debian-installer/locale=es_ES.UTF-8 keyboard-configuration/xkb-keymap=es"

    log_info "Preparant ISO desatesa per a $name"
    rm -rf "$work"
    mkdir -p "$work/vcorp"

    sed -e "s|@@SYSADMIN_HASH@@|${SYSADMIN_PASSWORD_HASH}|" \
        -e "s|@@HOSTNAME@@|${name}|g" \
        -e "s|@@DOMAIN@@|${DOMAIN}|" \
        -e "s|@@PACKAGES@@|${packages}|" \
        -e "s|@@RECOMMENDS@@|${recommends}|" \
        -e "s|@@DEBIAN_VERSION@@|${DEBIAN_VERSION}|" \
        "${CONFIGS_DIR}/preseed/preseed.cfg.tpl" > "$work/preseed.cfg"

    if grep -q '@@' "$work/preseed.cfg"; then
        log_error "Queden marcadors @@ sense substituir a $work/preseed.cfg"
        return 1
    fi

    # Claus autoritzades: professor + alumne
    { cat "$AUDIT_PUB_KEY_FILE"; echo; cat "$SYSADMIN_PUB_KEY_FILE"; echo; } \
        | sed '/^$/d' > "$work/vcorp/authorized_keys"

    cp "${CONFIGS_DIR}/preseed/files/"* "$work/vcorp/"

    # Arrencada BIOS (isolinux) sense menú
    cat > "$work/isolinux.cfg" <<ISOLINUX
default vcorp
prompt 0
timeout 1
label vcorp
  kernel /install.amd/vmlinuz
  append initrd=/install.amd/initrd.gz ${boot_args} --- quiet
ISOLINUX

    # Arrencada EFI (grub) sense menú
    cat > "$work/grub.cfg" <<GRUB
set timeout=1
set default=0
menuentry "VirtualCorp - instal·lacio desatesa" {
    linux /install.amd/vmlinuz ${boot_args} --- quiet
    initrd /install.amd/initrd.gz
}
GRUB

    xorriso -indev "${ISO_DIR}/${DEBIAN_ISO}" -outdev "$out" \
        -map "$work/preseed.cfg" /preseed.cfg \
        -map "$work/isolinux.cfg" /isolinux/isolinux.cfg \
        -map "$work/grub.cfg" /boot/grub/grub.cfg \
        -map "$work/vcorp" /vcorp \
        -boot_image any replay > "$work/xorriso.log" 2>&1 || {
            log_error "Error de xorriso (mira $work/xorriso.log)"
            return 1
        }

    log_ok "ISO generada: $out"
}
