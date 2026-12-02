#!/usr/bin/env bash
set -euo pipefail

ROUTER_IP="${1:-192.168.8.1}"
ROUTER_USER="${2:-root}"
TARGET="${ROUTER_USER}@${ROUTER_IP}"

echo "==> Uninstalling Slate 7 Quick Repeater from ${TARGET}..."

ssh -o ConnectTimeout=8 "$TARGET" '
set -eu

if [ -x /etc/init.d/quick-repeater ]; then
    /etc/init.d/quick-repeater stop 2>/dev/null || true
    /etc/init.d/quick-repeater disable 2>/dev/null || true
fi

rm -f /tmp/hosts/quick-repeater /tmp/quick-repeater.hosts.tmp
rmdir /tmp/quick-repeater.lock 2>/dev/null || true

rm -f \
    /etc/nginx/conf.d/quick-repeater.conf \
    /usr/sbin/quick-repeater-portal \
    /etc/hotplug.d/iface/99-quick-repeater \
    /etc/init.d/quick-repeater

rm -rf \
    /usr/share/quick-repeater \
    /www/quick-repeater \
    /etc/quick-repeater.backup

if [ -f /etc/sysupgrade.conf ]; then
    sed -i "/^# BEGIN quick-repeater$/,/^# END quick-repeater$/d" /etc/sysupgrade.conf
fi

# Signal dnsmasq (inside ujail) via procd to drop any cached portal host entries
ubus call service signal '{"name":"dnsmasq","signal":1}' >/dev/null 2>&1 || \
    /etc/init.d/dnsmasq reload >/dev/null 2>&1 || true

nginx -t
nginx -s reload
echo "Uninstalled cleanly. Stock GL.iNet configuration restored."
'
