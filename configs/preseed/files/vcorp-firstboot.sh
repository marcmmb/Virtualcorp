#!/bin/sh
# Cada clon genera les seves pròpies claus de host SSH
ssh-keygen -A
# El hostname el posa VirtualBox al número de sèrie DMI (deploy_equipment)
n=$(cat /sys/class/dmi/id/product_serial 2>/dev/null | tr -cd 'a-zA-Z0-9-')
if [ -n "$n" ] && [ "$n" != "0" ] && [ "$(cat /etc/hostname)" != "$n" ]; then
    echo "$n" > /etc/hostname
    hostname "$n"
    sed -i "s/^127\.0\.1\.1.*/127.0.1.1\t$n.virtualcorp.lan $n/" /etc/hosts
fi
