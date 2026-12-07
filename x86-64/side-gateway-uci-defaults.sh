#!/bin/sh
set -eu

# Keep OpenClash disabled until an administrator configures a subscription/rules.
if [ -f /etc/config/openclash ]; then
    uci set openclash.config.enable=0
    uci commit openclash
fi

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
uci set network.lan.auto=1

# Disabling DHCP is not enough: dnsmasq must not answer DHCP on any interface.
uci set dhcp.lan=dhcp
uci set dhcp.lan.interface=lan
uci set dhcp.lan.ignore=1
uci set dhcp.lan.ra=disabled
uci set dhcp.lan.dhcpv6=disabled
uci set dhcp.lan.ndp=disabled

# The upstream 99-custom.sh opens WAN zone input. An empty WAN zone prevents
# that policy from exposing remote management on a side gateway.
uci -q delete firewall.wan || :
uci commit dhcp
uci commit network
uci commit firewall
