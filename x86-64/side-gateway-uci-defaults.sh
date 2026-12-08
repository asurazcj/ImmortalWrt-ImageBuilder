#!/bin/sh
set -eu

# Side-router mode: fixed management address, upstream gateway/DNS, no WAN/DHCP/RA.
IP_FILE=/etc/config/side_gateway_ip.txt
GW_FILE=/etc/config/side_gateway_gateway.txt
DNS_FILE=/etc/config/side_gateway_dns.txt
[ -f "$IP_FILE" ] || IP_FILE=/etc/config/custom_router_ip.txt

CUSTOM_IP=$(cat "$IP_FILE" 2>/dev/null | tr -d ' \r\n')
CUSTOM_GW=$(cat "$GW_FILE" 2>/dev/null | tr -d ' \r\n')
CUSTOM_DNS=$(cat "$DNS_FILE" 2>/dev/null | tr -d ' \r\n')
[ -n "$CUSTOM_IP" ] || { logger -t side-gateway "Missing side_gateway_ip"; exit 1; }
[ -n "$CUSTOM_GW" ] || { logger -t side-gateway "Missing side_gateway_gateway"; exit 1; }
[ -n "$CUSTOM_DNS" ] || CUSTOM_DNS="$CUSTOM_GW"

# Do not create a WAN interface or advertise IPv6 on a side router.
uci -q delete network.wan || :
uci -q delete network.wan6 || :

# Remove any bridge device definition (single-NIC side router binds LAN directly).
for section in $(uci show network | sed -n "s/^network\.\([^.]*\)\.name='br-lan'$/\1/p"); do
    uci -q delete "network.$section" || :
done

# Static LAN address. This is the first-boot source of the management IP.
uci set network.lan.proto=static
uci set network.lan.ipaddr="$CUSTOM_IP"
uci set network.lan.netmask='255.255.255.0'
uci set network.lan.gateway="$CUSTOM_GW"
uci set network.lan.delegate=0
uci set network.lan.peerdns=0
uci -q delete network.lan.ip6assign || :
uci -q delete network.lan.dns || :
uci add_list network.lan.dns="$CUSTOM_DNS"
uci commit network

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

# Explicitly bind LAN to the only Ethernet device. A second interface means the
# expected single-NIC layout is absent; keep LAN down rather than guessing.
set --
for device in /sys/class/net/*; do
    [ -e "$device/device" ] || continue
    case "${device##*/}" in
        eth[0-9]*|en*) set -- "$@" "${device##*/}" ;;
    esac
done
if [ "$#" -eq 0 ] && [ -e /sys/class/net/eth0 ]; then
    set -- eth0
fi
if [ "$#" -ne 1 ]; then
    uci set network.lan.auto=0
    uci commit network
    logger -t side-gateway "Expected one Ethernet adapter, found $#; LAN disabled."
    exit 1
fi
uci set network.lan.device="$1"
uci set network.lan.auto=1
uci commit network
