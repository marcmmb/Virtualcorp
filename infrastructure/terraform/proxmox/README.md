# VirtualCorp – Delegació 15 – Terraform (Proxmox VE)

Terraform declara els recursos de Proxmox: els contenidors **dhcp01** (Kea DHCP) i **dns01** (BIND9),
i genera l'inventari Ansible dels serveis (`automation/ansible/inventories/proxmox_lxc.yml`).
Ansible instal·la i configura els serveis dins dels contenidors.

## Versions

| Component | Versió |
|---|---|
| Terraform (node de control, Ubuntu) | 1.17.3 (repositori APT de HashiCorp) |
| Proveïdor `bpg/proxmox` | 0.112.0 (`~> 0.112.0`, fixat a `.terraform.lock.hcl`) |
| Proveïdor `hashicorp/local` | 2.9.1 (`~> 2.5`): escriu l'inventari Ansible |
| Proxmox VE | 9.2 (pve01, 10.15.0.133) |
| Plantilla LXC | `local:vztmpl/debian-13-standard_13.6-1_amd64.tar.zst` |

## Fitxers

| Fitxer | A Git | Contingut |
|---|---|---|
| `main.tf` | Sí | Proveïdors, recursos `dhcp01` i `dns01`, inventari Ansible (`local_file`) i sortides |
| `variables.tf` | Sí | Endpoint, node, token ID, claus públiques, plantilla, bridge, pla de `dhcp01` i `dns01` |
| `.terraform.lock.hcl` | Sí | Versió i sumes del proveïdor |
| `terraform.local.tfvars.example` | Sí | Plantilla del fitxer de secrets |
| `terraform.local.tfvars` | **No** (`*.tfvars`) | Secret del token (permisos 600) |
| `.terraform/` | **No** | Proveïdors descarregats |
| `terraform.tfstate*` | **No** | Estat local (pot contenir dades sensibles) |
| `tfplan` | **No** | Pla desat temporal (s'esborra després de l'apply) |
| `../../../automation/ansible/inventories/proxmox_lxc.yml` | **No** | Inventari generat (artefacte local, no s'edita a mà) |

## Requisits

1. VPN WireGuard activa (`sudo wg-quick up vcorp-wg`): l'API és a `https://10.15.0.133:8006/`.
2. Usuari i token de servei a Proxmox (només permisos per a contenidors i plantilles):

```bash
pveum role add TerraformLXC -privs "VM.Allocate VM.Audit VM.Config.CPU VM.Config.Memory VM.Config.Disk VM.Config.Network VM.Config.Options VM.Config.HWType VM.PowerMgmt VM.Console Datastore.Audit Datastore.AllocateSpace Datastore.AllocateTemplate Sys.Audit SDN.Use"
pveum user add terraform@pve --comment "Terraform VirtualCorp"
pveum aclmod / -user terraform@pve -role TerraformLXC
```

3. Token generat i desat directament al fitxer local, **sense mostrar-lo per pantalla**:

```bash
cd infrastructure/terraform/proxmox
umask 077
ssh -i ~/.ssh/vcorp_sysadmin root@10.15.0.133 \
  "pveum user token remove terraform@pve tf; pveum user token add terraform@pve tf --privsep 0 --output-format json" \
  | python3 -c 'import json,sys; print("proxmox_api_token_secret = \"%s\"" % json.load(sys.stdin)["value"])' \
  > terraform.local.tfvars
umask 022
```

4. Plantilla Debian 13 al node: `pveam update && pveam download local debian-13-standard_13.6-1_amd64.tar.zst`.

## Recurs dhcp01

| Paràmetre | Valor |
|---|---|
| VMID | 201 |
| Tipus | LXC Debian 13, **sense privilegis** (`unprivileged = true`) |
| Funcions | `nesting = true` (necessari per a systemd a Debian 13; cap funció privilegiada) |
| Recursos | 1 core, 512 MB RAM, 512 MB swap, disc 6 GB a `local-lvm` |
| Xarxa | `eth0` al bridge `vmbr0` (xarxa interna `privada`), 10.15.0.136/26, gw 10.15.0.129 |
| DNS provisional | 8.8.8.8 (els clients DHCP rebran 10.15.0.137) |
| Arrencada | `start_on_boot = true`, `started = true` |
| Accés | root amb les claus `vcorp_auditor` i `vcorp_sysadmin` (`configs/ssh/*.pub`) |

## Recurs dns01

| Paràmetre | Valor |
|---|---|
| VMID | 202 |
| Tipus | LXC Debian 13 sense privilegis, `nesting = true` |
| Recursos | 1 core, 512 MB RAM, 512 MB swap, disc 6 GB a `local-lvm` |
| Xarxa | `eth0` a `vmbr0` (privada), **IPv4 per DHCP** (sense adreça ni gateway estàtics) |
| MAC | `02:00:00:00:00:89`: bit *locally administered* (0x02) i fixa. Darrer octet 0x89 = 8·16 + 9 = **137** → 10.15.0.137. Comprovat que no coincideix amb cap MAC de VirtualBox ni de l'inventari |
| Adreça | 10.15.0.137 per **reserva Kea** (no estàtica a Terraform): `terraform_service_ip_assignments` a Ansible |
| Arrencada / accés | `start_on_boot = true`; claus `vcorp_auditor` i `vcorp_sysadmin` |

En afegir dns01 el pla va ser `2 to add, 0 to change, 0 to destroy` (dns01 + inventari): dhcp01 no es modifica.

## Inventari Ansible generat

`local.ansible_inventory` es serialitza amb `yamlencode` i el recurs `local_file.ansible_inventory`
l'escriu a `automation/ansible/inventories/proxmox_lxc.yml` (0644). Depèn dels dos contenidors i les MAC
s'obtenen de `network_interface[0].mac_address`, de manera que el fitxer s'actualitza si canvia una MAC.

```yaml
all:
  children:
    proxmox_lxc:
      vars: { proxmox_node: pve01 }
      children:
        terraform_services:
          hosts:
            dhcp01: { hostname, vcorp_vmid: 201, vcorp_mac_address: <de Terraform>, vcorp_network: privada,
                      vcorp_ipv4_cidr: 10.15.0.136/26, ansible_host: 10.15.0.136 }
            dns01:  { hostname, vcorp_vmid: 202, vcorp_mac_address: "02:00:00:00:00:89", vcorp_network: privada }
        kea_dhcp: { hosts: { dhcp01: {} } }
        bind_dns: { hosts: { dns01: {} } }
```

`vcorp_ipv4_cidr` i `ansible_host` només apareixen quan Terraform configura l'adreça estàtica (dhcp01).
Ansible carrega aquest fitxer i `lab.yml` perquè `ansible.cfg` apunta al directori `inventories/`.

## Cicle de treball

```bash
cd infrastructure/terraform/proxmox
terraform init                                         # quan canvien els proveïdors
terraform fmt -recursive
terraform validate
terraform plan  -var-file=terraform.local.tfvars       # revisar sempre
terraform apply -var-file=terraform.local.tfvars       # només després d'entendre el pla
```

`make deploy_dhcp` executa el mateix de forma no interactiva (`plan -out=tfplan` + `apply tfplan`).
`terraform destroy` esborra el contenidor: no s'ha d'executar sense revisar-ne el pla.

## Verificació

```bash
ssh -i ~/.ssh/vcorp_sysadmin root@10.15.0.133 "pct list; pct config 201; pct config 202"
ssh -i ~/.ssh/vcorp_sysadmin root@10.15.0.136 "hostname; ip -br a show eth0; ip route"
terraform plan -var-file=terraform.local.tfvars     # -> No changes

ansible-inventory --graph; ansible dns01 -m debug -a var=ansible_host   # -> 10.15.0.137
```

Resultat: `201 running dhcp01`, `202 running dns01`, `unprivileged: 1`, `features: nesting=1`, `onboot: 1`, i el segon `plan`
retorna *No changes* (evidències `docs/evidencies/a4_tf_plan_2.txt`, `a5_tf_plan_1.txt`, `a5_tf_plan_2.txt`).

## Incidències

| Incidència | Solució |
|---|---|
| El secret del token es va mostrar per pantalla | Token revocat i regenerat; ara es desa directament a `terraform.local.tfvars` (600) sense mostrar-lo |
| `pveam download` lent (~115 KB/s) | Esperar que acabi; alternativa: descarregar al node de control i copiar-la amb `scp` |
