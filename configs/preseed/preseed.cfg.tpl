#### VirtualCorp - Preseed Debian (plantilla comuna server/desktop)

### Localització
d-i debian-installer/locale string es_ES.UTF-8
d-i keyboard-configuration/xkb-keymap select es

### Xarxa: DHCP
d-i netcfg/choose_interface select auto
d-i netcfg/get_hostname string @@HOSTNAME@@
d-i netcfg/get_domain string @@DOMAIN@@
d-i netcfg/hostname string @@HOSTNAME@@
d-i hw-detect/load_firmware boolean false

### Mirror
d-i mirror/country string manual
d-i mirror/http/hostname string deb.debian.org
d-i mirror/http/directory string /debian
d-i mirror/http/proxy string

### Usuaris: sense root, usuari sysadmin
d-i passwd/root-login boolean false
d-i passwd/make-user boolean true
d-i passwd/user-fullname string VirtualCorp sysadmin
d-i passwd/username string sysadmin
d-i passwd/user-password-crypted password @@SYSADMIN_HASH@@

### Rellotge
d-i clock-setup/utc boolean true
d-i time/zone string Europe/Madrid
d-i clock-setup/ntp boolean true

### Particions
d-i partman-auto/disk string /dev/sda
d-i partman-auto/method string regular
d-i partman-auto/choose_recipe select atomic
d-i partman-partitioning/confirm_write_new_label boolean true
d-i partman/choose_partition select finish
d-i partman/confirm boolean true
d-i partman/confirm_nooverwrite boolean true

### APT i paquets
d-i apt-setup/cdrom/set-first boolean false
d-i apt-setup/disable-cdrom-entries boolean true
d-i apt-setup/services-select multiselect security, updates
d-i base-installer/install-recommends boolean @@RECOMMENDS@@
tasksel tasksel/first multiselect ssh-server
d-i pkgsel/include string @@PACKAGES@@
d-i pkgsel/upgrade select full-upgrade
popularity-contest popularity-contest/participate boolean false

### GRUB
d-i grub-installer/only_debian boolean true
d-i grub-installer/bootdev string /dev/sda

### Final: apagar en acabar
d-i finish-install/reboot_in_progress note
d-i debian-installer/exit/poweroff boolean true

### Post-instal·lació: claus SSH, sudo, primera arrencada, neteja per clonar
d-i preseed/late_command string \
  mkdir -p /target/home/sysadmin/.ssh; \
  cp /cdrom/vcorp/authorized_keys /target/home/sysadmin/.ssh/authorized_keys; \
  in-target chown -R sysadmin:sysadmin /home/sysadmin/.ssh; \
  in-target chmod 700 /home/sysadmin/.ssh; \
  in-target chmod 600 /home/sysadmin/.ssh/authorized_keys; \
  cp /cdrom/vcorp/sudoers-sysadmin /target/etc/sudoers.d/sysadmin; \
  chmod 440 /target/etc/sudoers.d/sysadmin; \
  cp /cdrom/vcorp/sshd-vcorp.conf /target/etc/ssh/sshd_config.d/vcorp.conf; \
  cp /cdrom/vcorp/vcorp-firstboot.sh /target/usr/local/sbin/vcorp-firstboot.sh; \
  chmod 755 /target/usr/local/sbin/vcorp-firstboot.sh; \
  cp /cdrom/vcorp/vcorp-firstboot.service /target/etc/systemd/system/vcorp-firstboot.service; \
  in-target systemctl enable vcorp-firstboot.service; \
  echo "@@HOSTNAME@@ - Debian @@DEBIAN_VERSION@@" > /target/etc/vcorp-template; \
  in-target apt-get clean; \
  rm -f /target/etc/ssh/ssh_host_*; \
  in-target truncate -s 0 /etc/machine-id; \
  rm -f /target/var/lib/dbus/machine-id
