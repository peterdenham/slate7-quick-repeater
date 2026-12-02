#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

ROUTER_IP="${1:-192.168.8.1}"
ROUTER_USER="${2:-root}"
TARGET="${ROUTER_USER}@${ROUTER_IP}"

echo "==> Installing Slate 7 Quick Repeater to ${TARGET}..."

# Verify SSH connectivity
ssh -o ConnectTimeout=8 "$TARGET" "true"

# Create target directories and back up /etc/sysupgrade.conf once
ssh "$TARGET" '
set -eu
mkdir -p /www/quick-repeater /usr/share/quick-repeater /etc/quick-repeater.backup /etc/hotplug.d/iface
if [ -f /etc/sysupgrade.conf ] && [ ! -f /etc/quick-repeater.backup/sysupgrade.conf ]; then
    cp -p /etc/sysupgrade.conf /etc/quick-repeater.backup/sysupgrade.conf
fi
'

# Stream files directly over SSH (avoids OpenSSH 9+ scp SFTP issues on OpenWrt Dropbear)
echo "==> Uploading UI, Lua API, nginx config, and watchdog scripts..."
ssh "$TARGET" 'cat > /www/quick-repeater/index.html && chmod 644 /www/quick-repeater/index.html' \
    < "${REPO_ROOT}/router/www/index.html"

ssh "$TARGET" 'cat > /usr/share/quick-repeater/api.lua && chmod 644 /usr/share/quick-repeater/api.lua' \
    < "${REPO_ROOT}/router/lua/quick_repeater_api.lua"

ssh "$TARGET" 'cat > /usr/share/quick-repeater/portal_redirect.lua && chmod 644 /usr/share/quick-repeater/portal_redirect.lua' \
    < "${REPO_ROOT}/router/lua/portal_redirect.lua"

ssh "$TARGET" 'cat > /usr/sbin/quick-repeater-portal && chmod 755 /usr/sbin/quick-repeater-portal' \
    < "${REPO_ROOT}/router/bin/quick-repeater-portal.sh"

ssh "$TARGET" 'cat > /etc/hotplug.d/iface/99-quick-repeater && chmod 755 /etc/hotplug.d/iface/99-quick-repeater' \
    < "${REPO_ROOT}/router/hotplug/99-quick-repeater"

ssh "$TARGET" 'cat > /etc/init.d/quick-repeater && chmod 755 /etc/init.d/quick-repeater' \
    < "${REPO_ROOT}/router/init/quick-repeater"

ssh "$TARGET" 'cat > /etc/nginx/conf.d/quick-repeater.conf && chmod 644 /etc/nginx/conf.d/quick-repeater.conf' \
    < "${REPO_ROOT}/router/nginx/quick-repeater.conf"

# Validate nginx config before reloading; roll back nginx conf if invalid
echo "==> Validating nginx configuration..."
ssh "$TARGET" '
set -eu
if ! nginx -t; then
    echo "ERROR: nginx -t failed; removing /etc/nginx/conf.d/quick-repeater.conf to preserve stock UI!" >&2
    rm -f /etc/nginx/conf.d/quick-repeater.conf
    exit 1
fi
nginx -s reload
'

# Register paths in /etc/sysupgrade.conf idempotently
echo "==> Registering persistence in /etc/sysupgrade.conf..."
ssh "$TARGET" '
set -eu
touch /etc/sysupgrade.conf
# Strip any previous quick-repeater block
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
'

# Enable and start watchdog + reconcile current WAN state
echo "==> Enabling and starting quick-repeater service..."
ssh "$TARGET" '
set -eu
/etc/init.d/quick-repeater enable
/etc/init.d/quick-repeater restart
/usr/sbin/quick-repeater-portal reconcile
/usr/sbin/quick-repeater-portal status
'

echo ""
echo "Done! Quick Repeater is live at: http://${ROUTER_IP}:8088/"
