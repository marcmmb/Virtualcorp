# VirtualCorp – Delegació 15 – Desplegament d'equips (Activitat 2)

Responsable: Marc Malavé Boloix · Rang: 10.15.0.0/16 · Branca: `activitat2` · Tag: `deploy_equipment`

## 1. Objectiu i abast

Desplegament automatitzat (Bash + VirtualBox) de tots els servidors, impressores i equips
d'escriptori de la delegació 15 a partir de dos templates Debian, i instal·lació desatesa
de Proxmox VE al servidor `pve01`. No hi ha cap intervenció manual durant les instal·lacions.

## 2. Requisits previs de l'amfitrió

| Requisit | Valor validat |
|---|---|
| SO amfitrió | Ubuntu |
| VirtualBox | 7.2.6 |
| CPU | 16 nuclis AMD amb AMD-V habilitat |
| RAM / disc | 29 GB / >200 GB lliures |
| Eines | `xorriso`, `curl`, `sha256sum`, `openssl`, `make`, `git`, `proxmox-auto-install-assistant` 9.2.13 |
| Claus SSH | `~/.ssh/vcorp_sysadmin` (privada, fora del repo), `configs/ssh/vcorp_sysadmin.pub`, `configs/ssh/vcorp_auditor.pub` |
| Secrets | `configs/secrets.env` (no versionat, plantilla a `configs/secrets.env.example`) |

Instal·lació de l'assistent de Proxmox a Ubuntu: repositori `pve-no-subscription` (trixie) amb
*apt pinning* (`/etc/apt/preferences.d/proxmox-assistant`) perquè només s'instal·li
`proxmox-auto-install-assistant` i no es modifiqui cap altre paquet del sistema.

Preparació inicial en un equip nou:

```bash
git clone git@github.com:<usuari>/VirtualCorp.git && cd VirtualCorp
cp .env.example .env
cp configs/secrets.env.example configs/secrets.env   # posar-hi el hash: openssl passwd -6
make ssh-keys                                         # si no existeixen les claus
make deploy-routers
make deploy_equipment                                 # crea templates + equips + pve01
```

## 3. Versions fixades

Totes les versions, URL i sumes SHA256 són a `configs/vcorp.conf` (versionat).
Els scripts **no** cerquen mai la darrera versió.

| Component | Versió | ISO | SHA256 |
|---|---|---|---|
| Debian | 13.7.0 amd64 | `debian-13.7.0-amd64-netinst.iso` | `a7ef94ac2fb9a7fec454552abd629b7cc9d5155c886165a45649f5ce6167e355` |
| Proxmox VE | 9.2-1 | `proxmox-ve_9.2-1.iso` | `4e88fe416df9b527624a175f24c9aa07c714d3332afb1ee3dbf3879573ef2c6c` |

URL efectives:

- Debian: `https://cdimage.debian.org/cdimage/archive/13.7.0/amd64/iso-cd/debian-13.7.0-amd64-netinst.iso` (vegeu incidència I-1)
- Proxmox: `https://download.proxmox.com/iso/proxmox-ve_9.2-1.iso`

Les ISO es descarreguen a `artifacts/images/iso/` (ignorat per git) i es verifiquen amb SHA256
abans de fer-les servir. Si la descàrrega o la verificació fallen, el desplegament s'atura i
no es canvia de versió automàticament.

### Procediment d'actualització de versions

1. `git checkout -b update-versions`
2. Modificar `DEBIAN_*` / `PVE_*` a `configs/vcorp.conf` (versió, URL i SHA256 oficial).
3. En un entorn de proves: `make delete_equipment`, `make delete_templates`, `make create_templates`.
4. Revisar `build/<template>/verify.txt`, executar `make deploy_equipment` i validar.
5. Fusionar a `main` només si totes les proves són correctes.

## 4. Estructura del repositori (fitxers d'aquesta activitat)

```
configs/
  vcorp.conf                    # configuració versionada de la delegació (versions, recursos, pve01)
  secrets.env.example           # plantilla del hash de contrasenya (secrets.env NO es versiona)
  equipment.csv                 # inventari d'equips (nom, tipus, RAM, CPU, xarxa, MAC, IP, funció)
  preseed/preseed.cfg.tpl       # preseed comú server/desktop amb marcadors @@NOM@@
  preseed/files/                # fitxers copiats a la ISO: firstboot, sshd, sudoers
  proxmox/answer.toml.tpl       # fitxer de respostes de Proxmox amb marcadors
infrastructure/bash/
  common.sh                     # (ampliat) carrega vcorp.conf, funció log_error
  iso_lib.sh                    # descàrrega, verificació i remasterització d'ISO
  vbox_lib.sh                   # funcions VirtualBox reutilitzables
  create_templates.sh           # target create_templates
  deploy_equipment.sh           # target deploy_equipment (clons + pve01)
  deploy_pve01.sh               # instal·lació desatesa de Proxmox VE
docs/
  activitat2_deploy_equipment.md
  evidencies/validacio_pve01.txt
```

## 5. Targets del Makefile

| Target | Funció |
|---|---|
| `make create_templates` | Descarrega i verifica la ISO Debian, genera una ISO desatesa per template, instal·la, verifica per SSH i crea la snapshot `base`. Idempotent. |
| `make delete_templates` | Elimina els templates (només si no tenen clons). |
| `make deploy_equipment` | Depèn de `create_templates`. Crea els clons enllaçats de `configs/equipment.csv` i executa `deploy_pve01.sh`. Idempotent (omet les VM existents). Amb `BOOT_TEST=1` prova l'arrencada de cada clon i en desa una captura. |
| `make delete_equipment` | Elimina els equips de l'inventari (no els templates). |
| `make deploy_pve01` | Només la instal·lació de `pve01`. |

## 6. Fase 1: templates Debian

### 6.1 Procediment (`create_templates.sh`)

1. Comprova eines, claus i `secrets.env`.
2. `fetch_iso`: descarrega i verifica la ISO.
3. `build_debian_auto_iso`: genera `preseed.cfg` a partir de la plantilla, hi afegeix
   `authorized_keys` (professor + alumne) i els fitxers de `preseed/files/`, i substitueix
   `isolinux.cfg` i `grub.cfg` per arrencar directament en mode desatès
   (`auto=true priority=critical preseed/file=/cdrom/preseed.cfg`). Remasterització amb
   `xorriso -boot_image any replay` (es manté l'arrencada BIOS/EFI original).
4. Crea la VM (BIOS, SATA, ordre d'arrencada disc → DVD) i instal·la en mode *headless*.
   El preseed apaga la VM en acabar.
5. Verificació per SSH (NAT temporal, port 2290): claus, sudo, xarxa, paquets, disc.
   Resultat a `build/<template>/verify.txt`.
6. Neteja per clonar (claus de host SSH, `machine-id`), NIC1 desconnectada i snapshot `base`.

La NIC NAT només s'utilitza durant la creació del template (el netinst descarrega paquets)
i la verificació. El template queda **sense cap xarxa** (`nic1 null`), de manera que l'única
interfície NAT de la infraestructura desplegada és la de router0.

### 6.2 Característiques

| | tpl-debian-server | tpl-debian-desktop |
|---|---|---|
| Ús | Servidors CPD/DMZ, servidors de projecte, impressores | Expositors, consergeria, usuaris |
| Paquets | `ssh-server`, `sudo`, `curl`, `ca-certificates` | + `xorg`, `lxqt-core`, `qterminal`, `sddm`, `falkon` |
| Recommends | No | Sí (necessaris per a LXQt) |
| Firefox / ofimàtica | No | No (verificat) |
| Xarxa | ifupdown, DHCP a `enp0s3` | NetworkManager, DHCP |
| Disc | 10 GB (1,1 GB usats) | 16 GB (5,2 GB usats) |

Configuració comuna (preseed + `late_command`):

- Sense login de root; usuari `sysadmin` (hash de `secrets.env`), sudo sense contrasenya
  (`/etc/sudoers.d/sysadmin`) per a l'automatització posterior.
- `/home/sysadmin/.ssh/authorized_keys` amb les claus `vcorp_auditor` i `vcorp_sysadmin`.
- `sshd`: `PermitRootLogin no`, `PasswordAuthentication no` (només accés amb clau).
- `vcorp-firstboot.service`: a cada arrencada regenera les claus de host SSH si no n'hi ha i
  posa com a hostname el número de sèrie DMI que VirtualBox assigna a cada clon.

## 7. Fase 2: desplegament d'equips

### 7.1 Clonació enllaçada

`VBoxManage clonevm <template> --snapshot base --options link`. Cada clon només desa els
canvis respecte del disc base del template. A cada clon s'aplica RAM, CPU, xarxa interna,
MAC fixa i `DmiSystemSerial = <nom>` (hostname). Les MAC fixes (`08:00:27:0F:<planta><host>`)
permetran fer les reserves DHCP a l'activitat següent.

### 7.2 Inventari i xarxes internes

La font de veritat és `configs/equipment.csv`.

| VM | Template | Xarxa | MAC | IP prevista | RAM |
|---|---|---|---|---|---|
| pve01 | Proxmox (ISO) | privada | 08:00:27:0F:01:33 | 10.15.0.133 (estàtica) | 12 GB |
| dbsrv | server | privada | 08:00:27:0F:01:34 | 10.15.0.134 | 1 GB |
| infosrv | server | privada | 08:00:27:0F:01:35 | 10.15.0.135 | 1 GB |
| websrv | server | dmz | 08:00:27:0F:01:97 | 10.15.0.197 | 1 GB |
| p1web | server | pl1 | 08:00:27:0F:10:11 | 10.15.1.11 | 512 MB |
| p1db | server | pl1 | 08:00:27:0F:10:12 | 10.15.1.12 | 512 MB |
| p2web | server | pl1 | 08:00:27:0F:10:13 | 10.15.1.13 | 512 MB |
| p2db | server | pl1 | 08:00:27:0F:10:14 | 10.15.1.14 | 512 MB |
| p3web | server | pl2 | 08:00:27:0F:20:11 | 10.15.2.11 | 512 MB |
| p3db | server | pl2 | 08:00:27:0F:20:12 | 10.15.2.12 | 512 MB |
| printer0 | server | pl0 | 08:00:27:0F:00:65 | 10.15.0.65 | 512 MB |
| printer1 | server | pl1 | 08:00:27:0F:10:65 | 10.15.1.65 | 512 MB |
| printer2 | server | pl2 | 08:00:27:0F:20:65 | 10.15.2.65 | 512 MB |
| printer3 | server | pl3 | 08:00:27:0F:30:65 | 10.15.3.65 | 512 MB |
| expo1 | desktop | pl0 | 08:00:27:0F:00:33 | 10.15.0.33 | 1 GB |
| expo2 | desktop | pl0 | 08:00:27:0F:00:34 | 10.15.0.34 | 1 GB |
| expo3 | desktop | pl0 | 08:00:27:0F:00:35 | 10.15.0.35 | 1 GB |
| expo4 | desktop | pl0 | 08:00:27:0F:00:36 | 10.15.0.36 | 1 GB |
| conserge1 | desktop | pl0 | 08:00:27:0F:00:40 | DHCP | 1 GB |
| conserge2 | desktop | pl0 | 08:00:27:0F:00:41 | DHCP | 1 GB |
| dev1 | desktop | pl1 | 08:00:27:0F:11:01 | DHCP | 1 GB |
| dev2 | desktop | pl2 | 08:00:27:0F:21:01 | DHCP | 1 GB |
| corp1 | desktop | pl3 | 08:00:27:0F:31:01 | DHCP | 1 GB |
| dir1 | desktop | pl3_direccio | 08:00:27:0F:32:01 | DHCP | 1 GB |
| dir2 | desktop | pl3_direccio | 08:00:27:0F:32:02 | DHCP | 1 GB |
| dir3 | desktop | pl3_direccio | 08:00:27:0F:32:03 | DHCP | 1 GB |

Grups de VirtualBox: `/VirtualCorp/templates`, `/VirtualCorp/Servers`, `/VirtualCorp/Printers`,
`/VirtualCorp/Desktops`, `/VirtualCorp/Routers`.

Decisions:

- Els equips de consergeria són Windows a l'enunciat general; en aquesta activitat es despleguen
  amb el template Desktop, tal com indica l'activitat 2.
- `dev1`, `dev2` i `corp1` representen els portàtils de les plantes 1–3 (fins a 50 desenvolupadors
  amb IP dinàmica); serviran per validar la connectivitat de cada planta.
- Totes les adreces IP (excepte pve01) s'obtindran per DHCP; les IP fixes es faran amb reserves
  per MAC quan el servei DHCP estigui desplegat.
- La direcció (dir1–3) té una xarxa pròpia (`pl3_direccio`, 10.15.3.128/25) aïllada de la resta
  d'usuaris de la planta 3 (`pl3`, 10.15.3.0/25).

### 7.3 Routers i xarxes (relació amb l'activitat 1)

| Router | Interfícies |
|---|---|
| mikrotik0 | ether1 NAT (únic NAT de la infraestructura) · r0-r1 10.15.0.225/30 · dmz 10.15.0.193/27 · privada 10.15.0.129/26 |
| mikrotik1 | r0-r1 10.15.0.226/30 · r1-r2 10.15.0.229/30 · pl0 10.15.0.1/25 |
| mikrotik2 | r1-r2 10.15.0.230/30 · r2-r3 10.15.0.233/30 · pl1 10.15.1.1/24 · pl2 10.15.2.1/24 |
| mikrotik3 | r2-r3 10.15.0.234/30 · pl3 10.15.3.1/25 · pl3_direccio 10.15.3.129/25 |

Encaminament RIP (redistribució de xarxes connectades). Router0 té `forwarding-enabled=both`
al servei SSH i actua com a punt de salt per administrar les màquines internes.

## 8. pve01 (Proxmox VE)

### 8.1 Procediment (`deploy_pve01.sh`)

1. Verifica la ISO 9.2-1 (SHA256).
2. Genera `build/pve01/answer.toml` a partir de `configs/proxmox/answer.toml.tpl` i el valida amb
   `proxmox-auto-install-assistant validate-answer`.
3. `prepare-iso --fetch-from iso`: ISO amb el fitxer de respostes integrat (l'opció
   *Automated Installation* s'inicia automàticament).
4. Crea la VM, activa la virtualització anidada i instal·la. `reboot-mode = "power-off"`
   marca el final de la instal·lació; l'script treu la ISO i arrenca des del disc.

### 8.2 Configuració

| Paràmetre | Valor |
|---|---|
| FQDN | pve01.virtualcorp.lan |
| Xarxa | vmbr0 (sobre enp0s3), 10.15.0.133/26, gw 10.15.0.129, DNS 1.1.1.1 (temporal) |
| Interfície VirtualBox | intnet `privada`, MAC 08:00:27:0F:01:33, mode promiscu `allow-all` (necessari per al bridge vmbr0) |
| Recursos | 4 vCPU, 12 GB RAM, disc 64 GB dinàmic |
| Emmagatzematge | ext4 sobre LVM: `local` (dir) + `local-lvm` (LVM-thin). Sense ZFS |
| Accés | root amb les claus `vcorp_auditor` i `vcorp_sysadmin` (`root-ssh-keys`); contrasenya = hash de `secrets.env` |
| Virtualització anidada | `VBoxManage modifyvm pve01 --nested-hw-virt on` (integrat a l'script i comprovat) |

### 8.3 Accés d'administració

pve01 no té NAT; s'hi accedeix a través de router0:

```bash
# SSH
ssh -i ~/.ssh/vcorp_sysadmin -p 2200 -f -N -L 2233:10.15.0.133:22 sysadmin@127.0.0.1
ssh -i ~/.ssh/vcorp_sysadmin -p 2233 root@127.0.0.1

# Interfície web
ssh -i ~/.ssh/vcorp_sysadmin -p 2200 -f -N -L 8006:10.15.0.133:8006 sysadmin@127.0.0.1
# https://localhost:8006  (usuari root, realm Linux PAM)
```

## 9. Validació

| Prova | Resultat | Evidència |
|---|---|---|
| Templates creats amb snapshot `base` | OK | `build/tpl-*/verify.txt` |
| Claus del professor i de l'alumne als templates | OK (2 empremtes ED25519) | verify.txt |
| Sense Firefox ni ofimàtica al desktop | OK | verify.txt |
| 25 clons creats amb nom i rol correctes | OK | `build/deploy_equipment.log` |
| Clons enllaçats | OK (disc diferencial amb *Parent UUID*) | `VBoxManage showmediuminfo` |
| Arrencada de cada clon | OK | `build/screenshots/*.png` (`BOOT_TEST=1`) |
| Només router0 amb NAT | OK | `VBoxManage showvminfo` |
| Instal·lació sense intervenció manual | OK | logs de `make` |
| pve01: IP estàtica, claus, LVM-thin | OK | `docs/evidencies/validacio_pve01.txt` |
| pve01: ping als 4 routers i a 8.8.8.8 | OK | ídem |
| pve01: KVM amb virtualització anidada | OK (AMD-V, `kvm_amd`, `/dev/kvm`, VM de prova arrencada amb KVM) | ídem |

Resum de la validació de pve01:

```
pve01.virtualcorp.lan · pve-manager/9.2.2 (kernel 7.0.2-6-pve)
vmbr0 10.15.0.133/26 · default via 10.15.0.129
authorized_keys: vcorp_auditor, vcorp_sysadmin (+ root@pve01, clau pròpia de Proxmox)
local (dir) · local-lvm (lvmthin)
10.15.0.129 OK · 10.15.0.226 OK · 10.15.0.230 OK · 10.15.0.234 OK · 8.8.8.8 0% pèrdua
Flags svm: 4 · kvm_amd carregat · /dev/kvm present · VM de prova KVM arrencada
```

## 10. Incidències i solucions

| # | Incidència | Causa | Solució |
|---|---|---|---|
| I-1 | La URL de Debian 13.7.0 de l'enunciat retorna 404 | Debian va publicar la 13.8.0 i va moure la 13.7.0 a l'arxiu | Es manté la versió fixada; URL canviada a `cdimage/archive/13.7.0/` i SHA256 verificat |
| I-2 | `SYSADMIN_PASSWORD_HASH no és vàlid` | `secrets.env` havia quedat amb el hash buit | Regeneració amb `openssl passwd -6 -stdin`; lectura amb `sed` en lloc de `source` |
| I-3 | "Queden marcadors sense substituir" a `answer.toml` | Un comentari de la plantilla contenia `@@` | Comentari corregit i comprovació limitada a `@@[A-Z_]*@@` |
| I-4 | pve01, dbsrv i infosrv sense passarel·la | Router0 no tenia interfície a la xarxa `privada` | Afegida `privada` 10.15.0.129/26 a router0 i redesplegament dels routers |
| I-5 | dir1–3 aïllats del seu router | Router3 feia servir `pl3-direccio` (nom diferent de l'especificat) | Xarxa renombrada a `pl3_direccio` (VirtualBox i `deploy_routers.sh`) |
| I-6 | No es podia fer SSH a pve01 amb `ProxyCommand -W` via router0 | RouterOS no admet el mode *stdio forwarding* | Túnel `-L` a través de router0; `forwarding-enabled=both` automatitzat a `router_base.sh` |
| I-7 | El template desktop no té línia DHCP a `/etc/network/interfaces` | Amb *recommends* s'instal·la NetworkManager | Comportament correcte: NetworkManager fa DHCP |

## 11. Millores pendents

- Les contrasenyes inicials dels routers són a `router_base.sh`: s'han de moure a `secrets.env`.
- L'usuari `admin` de RouterOS s'ha de deshabilitar després del bootstrap.
- Els noms dels enllaços entre routers (`r0-r1`, `r1-r2`, `r2-r3`) haurien de ser `rt0_1`, `rt1_2`, `rt2_3`
  i els routers `router0`–`router3`, d'acord amb l'especificació.
- Canviar el DNS temporal de pve01 quan hi hagi DNS intern.
