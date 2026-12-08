# VirtualCorp – Delegació 15 – Automatització amb Ansible

Node de control: l'ordinador de l'alumne (Ubuntu, Ansible core 2.20, VirtualBox 7.2.6).
Totes les ordres s'executen des d'aquest directori (`automation/ansible`).

## 1. Estructura

```
automation/ansible/
├── ansible.cfg                         # inventari, rols, interpreter_python, timeouts
├── inventories/
│   ├── lab.yml                         # vbox (localhost), routers (mikrotik0), equipment (26 equips)
│   └── group_vars/all/wireguard.yml    # variables NO secretes de la VPN
├── playbooks/
│   ├── start_routers.yml               # inicia els 4 routers (rol start_vm)
│   ├── stop_routers.yml                # atura els 4 routers per ACPI (rol stop_vm)
│   └── configure_wireguard.yml         # claus client -> servidor mikrotik0 -> fitxer client
└── roles/
    ├── start_vm/                       # startvm només si la VM no està en execució
    ├── stop_vm/                        # acpipowerbutton i espera fins a poweroff
    ├── wireguard_server/               # reenviament UDP + configuració RouterOS
    └── wireguard_client/               # claus (keys.yml) i fitxer del client (config.yml)
```

Requisits del node de control:

```bash
sudo apt install ansible wireguard-tools python3-paramiko
ansible-galaxy collection install ansible.netcommon community.routeros
```

## 2. Inventari (`inventories/lab.yml`)

| Grup | Contingut |
|---|---|
| `vbox` | `localhost` (`ansible_connection: local`), `vboxmanage_bin`, llista `mikrotik_routers` (mikrotik0–3) |
| `routers` | `mikrotik0`: `network_cli`, `community.routeros.routeros`, `127.0.0.1:2200`, usuari `sysadmin+cet1024w`, clau `$HOME/.ssh/vcorp_sysadmin` (camí calculat, la clau no és al repositori) |
| `equipment` | 26 equips agrupats per xarxa (`cpd_privada`, `dmz`, `pl0`–`pl3`, `pl3_direccio`) amb `mac_address` i `ip_assignment` |

`ip_assignment` de cada equip:

- `static`: pve01 (10.15.0.133, configurada al mateix equip).
- `reserved`: dbsrv, infosrv, websrv, p1web…p3db, printer0–3, expo1–4 → IP fixa per reserva DHCP (MAC → IP).
- `dhcp`: conserge1-2, dev1, dev2, corp1, dir1–3 → rang dinàmic de la seva xarxa.

El sufix `+cet1024w` de l'usuari és el que recomana la documentació de `community.routeros`:
desactiva els colors i la detecció de terminal de RouterOS perquè Ansible llegeixi bé la sortida.

## 3. Primera part: iniciar i aturar els routers

```bash
ansible-playbook playbooks/start_routers.yml
ansible-playbook playbooks/stop_routers.yml
```

Els rols consulten l'estat amb `showvminfo --machinereadable` abans d'actuar (idempotència):

| Execució | Resultat |
|---|---|
| start (1a) | `changed=4` |
| start (2a) | `changed=0`, `skipped=4` |
| stop (1a) | `changed=4` (ACPI + espera `poweroff`) |
| stop (2a) | `changed=0`, `skipped=8` |

Evidències: `docs/evidencies/a3_start_1.txt`, `a3_start_2.txt`, `a3_stop_1.txt`, `a3_stop_2.txt`.

## 4. Segona part: VPN WireGuard

### 4.1 Adreçament i variables (`inventories/group_vars/all/wireguard.yml`)

| Variable | Valor | Descripció |
|---|---|---|
| `wg_interface` | `wg-vcorp` | Interfície WireGuard a mikrotik0 |
| `wg_listen_port` | `51820/udp` | Port d'escolta del servidor |
| `wg_tunnel_network` | `10.15.10.0/24` | Xarxa del túnel (no se solapa amb cap xarxa de la delegació ni amb la LAN del client) |
| `wg_server_address` | `10.15.10.1/24` | Adreça del servidor |
| `wg_client_ip` | `10.15.10.2` | Adreça del client `marc-portatil` (peer amb `allowed-address=10.15.10.2/32`) |
| `wg_allowed_networks` | vegeu 4.2 | Xarxes autoritzades (address-list `vcorp-wg-allowed`) |
| `wg_endpoint_host` / `wg_endpoint_port` | `127.0.0.1:51820` | Endpoint de laboratori (client al mateix node de control) |
| `wg_artifacts_dir` | `artifacts/vpn` | Claus i fitxer del client (ignorat per Git) |

### 4.2 AllowedIPs (túnel dividit)

```
10.15.10.0/24   túnel
10.15.0.128/26  privada (CPD: pve01, dbsrv, infosrv)
10.15.0.192/27  dmz (websrv)
10.15.0.0/25    pl0 (planta baixa)
10.15.1.0/24    pl1 (planta 1)
10.15.2.0/24    pl2 (planta 2)
10.15.3.0/25    pl3 (planta 3)
```

**No autoritzada:** `pl3_direccio` (10.15.3.128/25). La xarxa de direcció queda fora de la VPN.
No s'utilitza `0.0.0.0/0`: el trànsit d'Internet del client surt directament per la seva connexió.

### 4.3 Reenviament UDP de VirtualBox

mikrotik0 és el router de vora i té la NIC1 en mode NAT. El rol afegeix (només si no existeix) la regla:

```
VBoxManage controlvm mikrotik0 natpf1 "wireguard,udp,127.0.0.1,51820,,51820"
```

L'adreça d'escolta `127.0.0.1` fa que només un client del mateix node de control s'hi pugui connectar.
Per a un client d'un altre equip caldria escoltar en una adreça accessible del node, obrir el port al
tallafoc del node i, si escau, reenviar-lo al router de l'aula (s'ha d'acordar amb el professor).

### 4.4 Configuració de RouterOS (rol `wireguard_server`)

Cada objecte es consulta abans de crear-lo (`:put [:len [... find ...]]`):

| Objecte | Configuració |
|---|---|
| Interfície | `/interface wireguard add name=wg-vcorp listen-port=51820` (RouterOS genera la clau privada; només se'n llegeix la pública) |
| Adreça | `10.15.10.1/24` a `wg-vcorp` |
| Peer | `marc-portatil`, clau pública del client, `allowed-address=10.15.10.2/32` |
| Address-list | `vcorp-wg-allowed` amb les 6 xarxes autoritzades |

Regles de tallafoc afegides:

| # | Cadena | Regla | Comentari |
|---|---|---|---|
| 0 | input | `protocol=udp dst-port=51820 action=accept` (col·locada la primera) | `vcorp-wg-input` |
| 1 | forward | `src-address=10.15.10.0/24 dst-address-list=vcorp-wg-allowed action=accept` | `vcorp-wg-forward-allow` |
| 2 | forward | `src-address=10.15.10.0/24 action=drop` | `vcorp-wg-forward-drop` |

### 4.5 Encaminament

No hi ha NAT entre el túnel i les xarxes internes. mikrotik0 té la instància RIP amb
`redistribute=connected,rip`, de manera que la xarxa connectada `10.15.10.0/24` s'anuncia per RIP
i mikrotik1, mikrotik2 i mikrotik3 aprenen la ruta de retorn cap al túnel.

### 4.6 Fitxer del client (rol `wireguard_client`)

- `keys.yml`: `wg genkey` / `wg pubkey` a `artifacts/vpn/` (directori `0700`, clau privada `0600`, `no_log: true`).
- `config.yml`: plantilla `vcorp-wg.conf.j2` → `artifacts/vpn/vcorp-wg.conf` (`0600`, `no_log: true`).

Ubuntu restringeix `wg-quick` amb AppArmor a `/etc/wireguard/`, per això el fitxer s'hi instal·la per activar-lo:

```bash
sudo install -m 600 -o root -g root ../../artifacts/vpn/vcorp-wg.conf /etc/wireguard/vcorp-wg.conf
sudo wg-quick up vcorp-wg      # activar
sudo wg-quick down vcorp-wg    # desactivar
```

### 4.7 Execució

```bash
ansible-playbook playbooks/start_routers.yml
ansible-playbook playbooks/configure_wireguard.yml
```

| Execució | localhost | mikrotik0 |
|---|---|---|
| 1a | `changed=4` (directori, claus, fitxer) | `changed=8` (reenviament, interfície, adreça, peer, address-list, 3 regles) |
| 2a | `changed=0` | `changed=0`, `skipped=8` (sense duplicats) |

## 5. Proves i validació

| Prova | Resultat |
|---|---|
| Handshake (`wg show` i `peers print detail`) | OK: `latest handshake` recent, `current-endpoint-address=10.0.2.2` |
| Ping 10.15.10.1 (router al túnel) | OK |
| Ping 10.15.0.129 (privada), 10.15.0.193 (dmz) | OK |
| Ping 10.15.0.1 (pl0, TTL 63), 10.15.1.1 i 10.15.2.1 (pl1/pl2, TTL 62), 10.15.3.1 (pl3, TTL 61) | OK: els routers interns tornen al túnel gràcies a RIP |
| Ping 10.15.0.133 i SSH a pve01 per la VPN | OK (`hostname` = pve01) |
| Ping 10.15.3.129 (pl3_direccio, no autoritzada) | Bloquejat (correcte) per `vcorp-wg-forward-drop` |
| Internet directe | OK: `ip route get 8.8.8.8` surt per la interfície física, no per `vcorp-wg` |
| Desactivar i reactivar el túnel | OK |
| Reinici de mikrotik0 | OK: es conserven la interfície, el peer, l'adreça, les regles i el reenviament de VirtualBox |

Encara no hi ha DHCP desplegat, de manera que els equips de cada planta no tenen IP: s'ha provat
cada xarxa autoritzada fent ping a la seva passarel·la i a pve01 (IP estàtica).

Evidències: `docs/evidencies/a3_wg_1.txt`, `a3_wg_2.txt`, `a3_wg_proves.txt`,
`a3_wg_routeros.txt`, `a3_wg_persistencia.txt`.

## 6. Incidències

| Incidència | Solució |
|---|---|
| Avís de l'intèrpret de Python a cada execució | `interpreter_python = auto_silent` a `ansible.cfg` |
| `community.routeros.command` sempre informa `changed` | `changed_when` explícit: consultes `false`, creacions `true` amb `when` |
| `wg-quick: Permission denied` amb el fitxer al repositori | AppArmor d'Ubuntu només permet `/etc/wireguard/`: s'hi instal·la amb `install -m 600` |
| Sense handshake just després de reiniciar mikrotik0 | El router encara arrencava; en uns segons el handshake es restableix sol (`PersistentKeepalive = 25`) |
| Avís `paramiko ... deprecated` | No hi ha `ansible-pylibssh` als repositoris del sistema; funciona amb paramiko. Caldrà `ansible-pylibssh` quan s'actualitzi a ansible-core 2.21 |

## 7. Seguretat

- No es versionen claus privades, el fitxer del client, contrasenyes ni tokens: `artifacts/` és a `.gitignore`.
- L'inventari no conté la clau SSH privada, només el camí calculat a partir de `$HOME`.
- Les tasques que llegeixen o escriuen claus privades tenen `no_log: true`.
- L'endpoint documentat (`127.0.0.1`) és un valor de laboratori i no revela cap adreça pública personal.

---

# Activitat 4: DHCP centralitzat (Kea) i relays RouterOS

## 8. Inventari i dades

| Element | Ubicació |
|---|---|
| Grup `routeros` (mikrotik0–3) | `inventories/lab.yml`; connexió a `group_vars/routeros.yml` |
| Accés a mikrotik1–3 | Per la VPN: 10.15.0.1, 10.15.1.1, 10.15.3.1 (port 22). mikrotik0: 127.0.0.1:2200 |
| Grup `kea_dhcp` (dhcp01) | Inventari generat per Terraform `inventories/proxmox_lxc.yml` (activitat 5) |
| Àmbits de Kea | `group_vars/kea_dhcp.yml` |
| Reserves MAC → IP | `configs/address-plan.tsv` (font única) |
| Relays de cada router | `host_vars/mikrotik0..3.yml` |
| Servidor DHCP dels relays | `dhcp_relay_server` = `hostvars['dhcp01'].ansible_host` |
| Col·leccions | `requirements.yml` |

## 9. Àmbits i pools

| Xarxa | Subxarxa | Passarel·la | Pool dinàmic | Reserves |
|---|---|---|---|---|
| dmz | 10.15.0.192/27 | .193 | .210 – .222 | websrv .197 |
| privada | 10.15.0.128/26 | .129 | .160 – .190 | dbsrv .134, infosrv .135 |
| pl0 | 10.15.0.0/25 | .1 | .100 – .126 | expo1–4 .33–.36, printer0 .65 |
| pl1 | 10.15.1.0/24 | .1 | .100 – .200 | p1web .11, p1db .12, p2web .13, p2db .14, printer1 .65 |
| pl2 | 10.15.2.0/24 | .1 | .100 – .200 | p3web .11, p3db .12, printer2 .65 |
| pl3 | 10.15.3.0/25 | .1 | .100 – .126 | printer3 .65 |
| pl3_direccio | 10.15.3.128/25 | .129 | .200 – .250 | — |

Opcions globals: DNS `10.15.0.137` (dns01, activitat següent), domini i cerca `virtualcorp.lan`, lease 3600 s.
Adreces fixes (fora del DHCP): pve01 .133, dhcp01 .136, dns01 .137.
Exclosos: enllaços entre routers (10.15.0.224/28) i túnel WireGuard (10.15.10.0/24).

## 10. Rol `kea_dhcp`

1. Espera l'SSH i assegura `python3` (amb `raw`).
2. Comprova que existeix `configs/address-plan.tsv`.
3. Instal·la `kea-dhcp4-server` (Debian, Kea 2.6.3).
4. Genera `/etc/kea/kea-dhcp4.conf` amb la plantilla i el **valida amb `kea-dhcp4 -t`** abans de substituir-lo.
5. Reinicia Kea només si el fitxer canvia (handler), l'habilita a l'arrencada i comprova que està actiu i escolta al port 67/udp.

Configuració rellevant: interfície `eth0`, `dhcp-socket-type: raw`, `authoritative: true`,
`match-client-id: false` (vegeu incidències), leases a `/var/lib/kea/kea-leases4.csv`.

## 11. Rol `dhcp_relay`

Per a cada relay de `dhcp_relays` llegeix l'estat (`interface|dhcp-server|local-address|disabled`):

| Estat llegit | Acció |
|---|---|
| `ABSENT` | `/ip dhcp-relay add ... disabled=no` |
| Diferent de l'esperat (o desactivat) | `/ip dhcp-relay set [find name=...] ... disabled=no` |
| Igual a l'esperat | Cap canvi |

| Router | Relay | Interfície | local-address |
|---|---|---|---|
| mikrotik0 | vcorp-dmz | ether3 | 10.15.0.193 |
| mikrotik0 | vcorp-privada | ether4 | 10.15.0.129 |
| mikrotik1 | vcorp-planta00 | ether4 | 10.15.0.1 |
| mikrotik2 | vcorp-planta01 | ether4 | 10.15.1.1 |
| mikrotik2 | vcorp-planta02 | ether5 | 10.15.2.1 |
| mikrotik3 | vcorp-planta03 | ether3 | 10.15.3.1 |
| mikrotik3 | vcorp-direccio | ether4 | 10.15.3.129 |

Cap relay als enllaços entre routers ni a `wg-vcorp`. Les respostes de dhcp01 tornen als relays
per la passarel·la 10.15.0.129 i les rutes RIP.

## 12. Execució

```bash
cd automation/ansible
ansible-galaxy collection install -r requirements.yml
ansible-inventory --graph
ansible-playbook --syntax-check playbooks/configure_dhcp_dns.yml
ansible-playbook playbooks/configure_dhcp_dns.yml
```

O tot el desplegament (routers, pve01, Terraform i Ansible): `make deploy_dhcp`.

| Execució | dhcp01 | mikrotik0–3 |
|---|---|---|
| 1a | `changed=3` (paquet, configuració, reinici) | `changed=1` cadascun (relays creats) |
| 2a | `changed=0` | `changed=0` |

## 13. Proves

| Xarxa | Client | Resultat | Passarel·la | DNS |
|---|---|---|---|---|
| privada | dbsrv | 10.15.0.134 (reserva) | 10.15.0.129 | 10.15.0.137 |
| dmz | websrv | 10.15.0.197 (reserva) | 10.15.0.193 | 10.15.0.137 |
| pl0 | conserge1 | 10.15.0.100 (pool) | 10.15.0.1 | 10.15.0.137 |
| pl1 | dev1 | 10.15.1.100 (pool) | 10.15.1.1 | 10.15.0.137 |
| pl2 | p3web | 10.15.2.11 (reserva) | 10.15.2.1 | 10.15.0.137 |
| pl3 | corp1 | 10.15.3.100 (pool) | 10.15.3.1 | 10.15.0.137 |
| pl3_direccio | dir1 | 10.15.3.200 (pool, subnet 14) | — (no accessible per la VPN) | — |

dbsrv reiniciat tres vegades: sempre 10.15.0.134. Kea actiu, escoltant a `eth0` i sense errors.
Evidències: `docs/evidencies/a4_*.txt`.

## 14. Incidències (activitat 4)

| Incidència | Causa | Solució |
|---|---|---|
| Tots els servidors envien el mateix `client-id` | El DUID de dhcpcd es va generar al template i l'hereten els clons | `match-client-id: false` a Kea: el client s'identifica per la MAC (com les reserves) |
| Segona execució amb `changed=1` a dhcp01 després del canvi anterior | Canvi intencionat de configuració | Esperat: la tercera execució torna a `changed=0` |

---

# Activitat 5: DNS BIND9 (dns01) i integració amb Kea

## 15. Inventari: lab.yml + inventari generat per Terraform

`ansible.cfg` fa servir `inventory = inventories`: Ansible carrega `lab.yml` (laboratori) i
`proxmox_lxc.yml` (generat per Terraform, ignorat per Git, no s'edita a mà).

| Grup | Origen | Hosts |
|---|---|---|
| `terraform_services` | Terraform | dhcp01 (MAC de Proxmox, 10.15.0.136/26), dns01 (MAC 02:00:00:00:00:89, sense IP) |
| `kea_dhcp` | Terraform | dhcp01 |
| `bind_dns` | Terraform | dns01 |

- `group_vars/all/terraform_services.yml`: `terraform_service_ip_assignments` (dns01 → 10.15.0.137).
- `group_vars/terraform_services.yml`: usuari root, clau i `ansible_host` = adreça estàtica de Terraform o,
  si no n'hi ha, la de `terraform_service_ip_assignments`. Accés amb `StrictHostKeyChecking=accept-new`
  (contenidors recreables: s'accepta la clau la primera vegada).
- `host_vars/pve01.yml`: accés root a pve01 per reiniciar contenidors amb `pct`.

## 16. Kea: reserves dels serveis Terraform

El rol `kea_dhcp` llegeix el pla (`configs/address-plan.tsv`, convertit a diccionaris amb
`community.general.from_csv`) i, a més, els hosts de `terraform_services`:

1. Per a cada servei: MAC (`vcorp_mac_address`), xarxa (`vcorp_network`) i adreça
   (`vcorp_ipv4_cidr` o `terraform_service_ip_assignments`).
2. Valida MAC (format), xarxa (ha d'existir com a àmbit) i **una única adreça**.
3. Comprova que no hi ha MAC ni IP repetides entre totes les reserves.
4. Afegeix les reserves de dhcp01 (.136) i dns01 (.137) al subnet `privada` (fora del pool .160–.190).

Altres canvis: domini `marcmalavefp23.lan` i `domain-search` per planta
(`plantaNN.marcmalavefp23.lan, marcmalavefp23.lan`). DNS anunciat: 10.15.0.137.

## 17. Playbook `configure_dhcp_dns.yml`

| Jugada | Hosts | Què fa |
|---|---|---|
| 1 | kea_dhcp | Kea amb les reserves dels equips i dels serveis Terraform |
| 2 | bind_dns | Si dns01 no respon a 10.15.0.137 → `pct reboot 202` a pve01 perquè demani la reserva; espera l'SSH |
| 3 | bind_dns | Rol `bind_dns` (només quan dns01 ja té el lease reservat) |
| 4 | routeros | Relays DHCP |

## 18. Disseny de BIND9 (rol `bind_dns`)

### Fitxers

| Fitxer | Contingut |
|---|---|
| `/etc/bind/named.conf.options` | ACL `vcorp_trusted`, consultes, recursió, reenviador, transferències |
| `/etc/bind/named.conf.local` | Declaració de les 6 zones (`type primary`) |
| `/etc/bind/zones/db.<zona>` | Dades de zona (root:bind 0644) |
| `inventories/group_vars/bind_dns.yml` | Dades versionades: zones, registres, TTL i SOA |
| `roles/bind_dns/templates/*.j2` | Plantilles de configuració i de zona |

Separació: les opcions globals, la declaració de zones i les dades de cada zona són fitxers diferents;
un canvi de registres només rescriu la zona afectada i fa `rndc reload` (no reinicia el servei).

### Zones (delegació marcmalavefp23)

| Zona | Registres |
|---|---|
| `marcmalavefp23.com` (DMZ) | `ns1`, `websrv` → 10.15.0.197, `www` CNAME websrv |
| `marcmalavefp23.lan` (interna) | `ns1`/`dns01` .137, `dhcp01` .136, `pve01` .133, `dbsrv` .134, `infosrv` .135, `websrv` .197; NS de delegació de les 4 subzones |
| `planta00.marcmalavefp23.lan` | `printer` .0.65, `expo1`–`expo4` .33–.36, `gw` .0.1 |
| `planta01.marcmalavefp23.lan` | `printer` .1.65, `p1web` .11, `p1db` .12, `p2web` .13, `p2db` .14, `gw` .1.1 |
| `planta02.marcmalavefp23.lan` | `printer` .2.65, `p3web` .11, `p3db` .12, `gw` .2.1 |
| `planta03.marcmalavefp23.lan` | `printer` .3.65, `gw` .3.1, `gw-direccio` .3.129 |

**Direcció**: forma part de la planta 3 (`planta03.marcmalavefp23.lan`). Els seus equips (dir1–dir3) reben
adreça dinàmica del pool .200–.250 i no tenen registre A fix; es publica la passarel·la `gw-direccio`.
Si en el futur tenen reserva, es publicaran com `dirN.planta03.marcmalavefp23.lan`.

**Coherència**: els registres indiquen el *host*, no l'adreça. L'adreça surt de `configs/address-plan.tsv`
i de `terraform_service_ip_assignments` (les mateixes fonts que les reserves de Kea). Només les passarel·les
dels routers porten `ip`. Una tasca valida que tots els registres tenen adreça abans de generar les zones.

### SOA i TTL

| Valor | | Motiu |
|---|---|---|
| TTL per defecte | 3600 s | Equilibri entre càrrega i temps de propagació dels canvis |
| refresh / retry | 3600 / 900 s | Valors estàndard (no hi ha secundaris) |
| expire | 604800 s (7 dies) | Recomanat per a zones estables |
| negative TTL | 300 s | Un nom nou es veu als 5 minuts com a màxim |
| serial | AAAAMMDDnn | Es manté si les dades no canvien; si canvien, max(avui·100+1, serial+1). Idempotent i monòton |

### Validació i recàrrega segura

1. Cada zona es genera amb `validate: named-checkzone <zona> %s` (si falla, no se substitueix el fitxer bo).
2. `named.conf.options` i `named.conf.local` amb `validate: named-checkconf %s`.
3. `named-checkconf -z /etc/bind/named.conf` valida la configuració completa i totes les zones.
4. Handlers: canvis de zona → `rndc reload`; canvis d'opcions → reinici de `named`.
5. Comprovació final: `named` actiu i escoltant al 53/UDP i 53/TCP.

### Seguretat i resolució externa

| Mesura | Configuració |
|---|---|
| Consultes | `allow-query { vcorp_trusted; }` (127.0.0.0/8 + 10.15.0.0/16: LAN, CPD, DMZ i túnel VPN), UDP i TCP |
| Recursió | `recursion yes` + `allow-recursion` i `allow-query-cache` només per a `vcorp_trusted`: **no és un resolvedor obert** |
| Dominis externs | `forwarders { 8.8.8.8; }; forward only;`, `dnssec-validation auto` |
| Transferències | `allow-transfer { none; }` global i a cada zona (no hi ha secundaris); `allow-update { none; }` |
| Informació | `version "not disclosed"`, `minimal-responses yes` |
| Exposició | El port 53 no es publica a Internet: els únics reenviaments de VirtualBox són SSH (2200) i WireGuard (51820) |
| Permisos | Zones root:bind 0644 (named només les llegeix); `named` s'executa com a usuari `bind` |
| Logs | journald: `journalctl -u named` |

**Autoritatiu i recursiu al mateix servidor**: en un laboratori amb un sol servidor i clients només interns,
es combinen amb ACL. En producció és recomanable separar-los (autoritatiu públic sense recursió per a
`marcmalavefp23.com` i resolvedor intern per als clients) per reduir la superfície d'atac.
Si hi hagués secundaris, les transferències es protegirien amb claus TSIG.

**Tallafoc**: no s'ha afegit nftables dins del contenidor sense privilegis; el control d'accés es fa amb
les ACL de BIND9 i la topologia (sense reenviament del port 53). Com a millora es pot activar el tallafoc de
Proxmox per al CT 202 (només 53/udp, 53/tcp i 22/tcp des de 10.15.0.0/16).

### Bootstrap de dns01

dns01 rep per DHCP el DNS 10.15.0.137 (ell mateix). Abans d'instal·lar BIND9 no hi ha resolució, de manera
que el rol, **només si `getent hosts deb.debian.org` falla**, posa temporalment `nameserver 8.8.8.8` per
instal·lar paquets. A la segona execució la resolució ja funciona a través de BIND9 i la tasca no fa res.

## 19. Proves (activitat 5)

| Prova | Resultat |
|---|---|
| Terraform: afegir dns01 | `2 to add, 0 to change, 0 to destroy`; dhcp01 intacte. Segon pla: *No changes* |
| Inventari | dns01 amb MAC 02:00:00:00:00:89 i `ansible_host` 10.15.0.137 resolt des de la llista |
| Playbook 1a / 2a | dhcp01 `changed=2` → 0 · dns01 `changed=14` → 0 · routers 0 |
| Lease de dns01 | 10.15.0.137 per a 02:00:00:00:00:89, també després de reiniciar el contenidor |
| Zones | SOA i NS correctes a les 6 zones, resposta autoritativa (`aa`) |
| Registres A | Tots coincideixen amb el pla (p. ex. printer.planta02 → 10.15.2.65) |
| Domini extern | example.com resolt via reenviador (sense `aa`, amb `ad`) |
| TCP | Resposta correcta |
| Clients (dbsrv, websrv, conserge1, dev1, p3web, corp1) | `nameserver 10.15.0.137` (cap 8.8.8.8); resolen servidor intern, impressora de la planta, websrv.com i example.com; a les plantes, `printer` amb nom curt gràcies a `domain-search` |
| Reinici de dns01 | `named` actiu i consultes correctes |
| `make deploy_dns` | Desplegament complet i comprovació final de 4 noms |

Evidències: `docs/evidencies/a5_*.txt`.

## 20. Incidències (activitat 5)

| Incidència | Causa | Solució |
|---|---|---|
| `object of type 'list' has no attribute 4` | Ansible 2.20 no accepta índexs numèrics a `selectattr`/`map(attribute=...)` | El TSV es converteix a diccionaris amb columnes amb nom (`community.general.from_csv`) |
| `delimiter must be a unicode character, not a string of length 2` | Dins de YAML amb `>-`, `'\t'` no es converteix en tabulador | Tabulador i salt de línia definits com a variables YAML amb cometes dobles (`"\t"`, `"\n"`) |
| dns01 obté primer una IP del pool | Arrenca abans que Kea tingui la seva reserva | Jugada que, si no respon a .137, fa `pct reboot 202` (només la primera vegada) |
| Primera comprovació de dns01 marcada `...ignoring` | És la detecció anterior | Esperat; a la segona execució no es reinicia (`skipped`) |
