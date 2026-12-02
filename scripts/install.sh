#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

ROUTER_IP="${1:-192.168.8.1}"
ROUTER_USER="${2:-root}"
TARGET="${ROUTER_USER}@${ROUTER_IP}"

echo "==> Installing Slate 7 Quick Repeater to ${TARGET}..."
echo "    (Bundling files over a single SSH session — enter your admin password once if prompted.)"

# Bundle router files into a single tar stream (COPYFILE_DISABLE=1 avoids macOS ._* files
# and a single SSH connection avoids repeated password prompts or OpenSSH 9+ scp SFTP issues).
COPYFILE_DISABLE=1 tar -C "${REPO_ROOT}/router" -cf - \
    www/index.html \
    lua/quick_repeater_api.lua \
    lua/portal_redirect.lua \
    bin/quick-repeater-portal.sh \
    hotplug/99-quick-repeater \
    init/quick-repeater \
    nginx/quick-repeater.conf \
| ssh -o ConnectTimeout=8 "$TARGET" '
set -eu

STAGE_DIR="/tmp/quick-repeater-install.$$"
cleanup() { rm -rf "$STAGE_DIR"; }
trap cleanup EXIT

mkdir -p "$STAGE_DIR" /www/quick-repeater /usr/share/quick-repeater /etc/quick-repeater.backup /etc/hotplug.d/iface
tar -C "$STAGE_DIR" -xf -

# Back up /etc/sysupgrade.conf once (preserve original)
if [ -f /etc/sysupgrade.conf ] && [ ! -f /etc/quick-repeater.backup/sysupgrade.conf ]; then
    cp -p /etc/sysupgrade.conf /etc/quick-repeater.backup/sysupgrade.conf
fi

# Back up existing quick-repeater.conf if upgrading so we can restore on nginx -t failure
PREV_NGINX_BAK=""
if [ -f /etc/nginx/conf.d/quick-repeater.conf ]; then
    PREV_NGINX_BAK="$STAGE_DIR/prev-quick-repeater.conf"
    cp -p /etc/nginx/conf.d/quick-repeater.conf "$PREV_NGINX_BAK"
fi

echo "==> Installing files..."
cp "$STAGE_DIR/www/index.html" /www/quick-repeater/index.html
chmod 644 /www/quick-repeater/index.html

cp "$STAGE_DIR/lua/quick_repeater_api.lua" /usr/share/quick-repeater/api.lua
chmod 644 /usr/share/quick-repeater/api.lua

cp "$STAGE_DIR/lua/portal_redirect.lua" /usr/share/quick-repeater/portal_redirect.lua
chmod 644 /usr/share/quick-repeater/portal_redirect.lua

cp "$STAGE_DIR/bin/quick-repeater-portal.sh" /usr/sbin/quick-repeater-portal
chmod 755 /usr/sbin/quick-repeater-portal

cp "$STAGE_DIR/hotplug/99-quick-repeater" /etc/hotplug.d/iface/99-quick-repeater
chmod 755 /etc/hotplug.d/iface/99-quick-repeater

cp "$STAGE_DIR/init/quick-repeater" /etc/init.d/quick-repeater
chmod 755 /etc/init.d/quick-repeater

cp "$STAGE_DIR/nginx/quick-repeater.conf" /etc/nginx/conf.d/quick-repeater.conf
chmod 644 /etc/nginx/conf.d/quick-repeater.conf

echo "==> Validating nginx configuration..."
if ! nginx -t; then
    echo "ERROR: nginx -t failed; rolling back /etc/nginx/conf.d/quick-repeater.conf to preserve stock Router Admin UI!" >&2
    if [ -n "$PREV_NGINX_BAK" ] && [ -f "$PREV_NGINX_BAK" ]; then
        cp -p "$PREV_NGINX_BAK" /etc/nginx/conf.d/quick-repeater.conf
    else
        rm -f /etc/nginx/conf.d/quick-repeater.conf
    fi
    exit 1
fi
nginx -s reload

echo "==> Registering persistence in /etc/sysupgrade.conf..."
touch /etc/sysupgrade.conf
sed -i "/^# BEGIN quick-repeater$/,/^# END quick-repeater$/d" /etc/sysupgrade.conf
cat >> /etc/sysupgrade.conf <<EOF
# BEGIN quick-repeater
/etc/nginx/conf.d/quick-repeater.conf
/usr/share/quick-repeater/
/www/quick-repeater/
/usr/sbin/quick-repeater-portal
/etc/hotplug.d/iface/99-quick-repeater
/etc/init.d/quick-repeater
# END quick-repeater
EOF

echo "==> Enabling and starting quick-repeater service..."
/etc/init.d/quick-repeater enable
if /etc/init.d/quick-repeater running 2>/dev/null; then
    /etc/init.d/quick-repeater restart
else
    /etc/init.d/quick-repeater start
fi
/usr/sbin/quick-repeater-portal reconcile
/usr/sbin/quick-repeater-portal status
'

echo ""
echo "Done! Quick Repeater is live at: http://${ROUTER_IP}:8088/"
echo "Stock GL.iNet Router Admin remains at: http://${ROUTER_IP}/"
echo "To uninstall anytime: ./scripts/uninstall.sh ${ROUTER_IP} ${ROUTER_USER}"
