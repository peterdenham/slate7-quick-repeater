#!/usr/bin/env bash
set -euo pipefail

ROUTER_IP="${1:-192.168.8.1}"
ROUTER_USER="${2:-root}"

echo "Connecting to ${ROUTER_USER}@${ROUTER_IP} (read-only inspection; Wi-Fi keys redacted)..."
ssh -o ConnectTimeout=8 "${ROUTER_USER}@${ROUTER_IP}" '
echo "=== VERSION ==="
cat /etc/glversion 2>/dev/null || true
grep DISTRIB_DESCRIPTION /etc/openwrt_release 2>/dev/null || true

echo "=== LAN IP ==="
uci -q get network.lan.ipaddr || true

echo "=== UBUS REPEATER ==="
ubus -v list repeater 2>/dev/null || echo "(no repeater ubus object)"
echo "--- Matching ubus objects ---"
ubus list | grep -iE "repeat|wifi|wan|portal|net" || true

echo "=== RPC & VALIDATOR FILES ==="
ls -la /usr/lib/oui-httpd/rpc/repeater* /usr/share/gl-validator.d/repeater* 2>/dev/null || true

echo "=== REPEATER STATUS (REDACTED) ==="
ubus call repeater status 2>/dev/null | sed -E "s/(\"(key|password|voucher)\"[[:space:]]*:[[:space:]]*)\"[^\"]*\"/\1\"<REDACTED>\"/g" || true

echo "=== NETWORK INTERFACES ==="
ubus list network.interface.* 2>/dev/null || true

echo "=== WEB & SCRIPTING TOOLS ==="
which nginx uhttpd lua luajit jq curl python3 2>/dev/null || true
ls -la /etc/nginx/conf.d/ 2>/dev/null || true

echo "=== DNSMASQ CONFIG ==="
uci show dhcp.@dnsmasq[0] 2>/dev/null | grep -iE "confdir|port|resolv|address" || true

echo "=== GL.CONF ==="
cat /etc/nginx/conf.d/gl.conf 2>/dev/null || true
'
