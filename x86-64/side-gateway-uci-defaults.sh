#!/bin/sh
set -eu

# Do not create a WAN interface or advertise IPv6 on a side gateway.
uci -q delete network.wan || :
uci -q delete network.wan6 || :
uci -q delete network.lan.ipaddr || :
uci -q delete network.lan.netmask || :
uci -q delete network.lan.gateway || :
uci -q delete network.lan.dns || :
uci -q delete network.lan.ip6assign || :
uci set network.lan.proto=dhcp
uci set network.lan.delegate=0

# Disable serving DHCP and IPv6 announcements on every configured interface.
for section in $(uci show dhcp | sed -n 's/^dhcp\.\([^.=]*\)=dhcp$/\1/p'); do
    uci set "dhcp.$section.ignore=1"
    uci set "dhcp.$section.ra=disabled"
    uci set "dhcp.$section.dhcpv6=disabled"
    uci set "dhcp.$section.ndp=disabled"
done
uci -q set dhcp.odhcpd.maindhcp=0 || :
uci commit dhcp

# Undo the exact WAN input change made by the preceding 99-custom.sh.
uci -q set 'firewall.@zone[1].input=REJECT' || :
uci commit firewall

# Keep OpenClash disabled until an administrator configures it.
if uci -q get openclash.config >/dev/null; then
    uci set openclash.config.enable=0
    uci commit openclash
fi

# Explicitly bind LAN to the only Ethernet device. If more than one is
# attached, leave LAN down and retry this first-boot script on the next boot.
set --
for device in /sys/class/net/*; do
    [ -e "$device/device" ] || continue
    case "${device##*/}" in
        eth[0-9]*|en*) set -- "$@" "${device##*/}" ;;
    esac
done
if [ "$#" -ne 1 ]; then
    uci set network.lan.auto=0
    uci commit network
    logger -t side-gateway "Expected one Ethernet adapter, found $#; LAN disabled."
    exit 1
fi
uci set network.lan.device="$1"
uci set network.lan.auto=1
uci commit network
