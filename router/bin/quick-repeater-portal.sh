#!/bin/sh
# Slate 7 Quick Repeater — Offline Captive Portal Toggle
# Enables DNS interception of OS connectivity-check domains ONLY when all WAN uplinks
# (Ethernet WAN, Second WAN, Repeater WWAN, USB Tethering, Cellular Modem) are down.
#
# Resolves probe domains to 198.51.100.1 (RFC 5737 TEST-NET-2, non-RFC1918) and
# redirects TCP/80 for that address to the router's port 80 while offline. Using a
# public-looking test IP satisfies modern Android NetworkMonitor, which ignores
# captive-portal probes that resolve to private RFC 1918 LAN addresses.
#
# Immediately disables interception and removes the NAT redirect upon uplink
# association (never waits for external ping) so real hotel captive portals pass
# through untouched.

set -eu

PORTAL_FILE="/tmp/hosts/quick-repeater"
TMP_FILE="/tmp/quick-repeater.hosts.tmp.$$"
LOCK_DIR="/tmp/quick-repeater.lock"
# RFC 5737 TEST-NET-2: non-private IP so Android triggers its captive-portal sheet
PORTAL_VIP="198.51.100.1"
NFT_TABLE="quick_repeater_nat"
TAG="quick-repeater"

PORTAL_HOSTS="
connectivitycheck.gstatic.com
clients3.google.com
connectivitycheck.android.com
captive.apple.com
www.msftconnecttest.com
www.msftncsi.com
detectportal.firefox.com
"

cleanup_lock() {
    rm -f "$TMP_FILE" 2>/dev/null || true
    rm -rf "$LOCK_DIR" 2>/dev/null || true
}

acquire_lock() {
    local tries=0 owner_pid
    while ! mkdir "$LOCK_DIR" 2>/dev/null; do
        # Reclaim immediately if lock owner process is no longer alive
        if [ -f "$LOCK_DIR/pid" ]; then
            owner_pid="$(cat "$LOCK_DIR/pid" 2>/dev/null || true)"
            if [ -n "$owner_pid" ] && ! kill -0 "$owner_pid" 2>/dev/null; then
                rm -rf "$LOCK_DIR" 2>/dev/null || true
                continue
            fi
        fi
        tries=$((tries + 1))
        if [ "$tries" -ge 10 ]; then
            rm -rf "$LOCK_DIR" 2>/dev/null || true
            mkdir "$LOCK_DIR" 2>/dev/null || true
            break
        fi
        sleep 1
    done
    printf '%s\n' "$$" > "$LOCK_DIR/pid" 2>/dev/null || true
    trap cleanup_lock EXIT INT TERM
}

get_lan_ip() {
    local ip
    ip="$(uci -q get network.lan.ipaddr 2>/dev/null || true)"
    if [ -n "$ip" ]; then
        printf '%s' "$ip"
    else
        printf '192.168.8.1'
    fi
}

ensure_nat_redirect() {
    if command -v iptables >/dev/null 2>&1; then
        if iptables -t nat -C PREROUTING -d "$PORTAL_VIP" -p tcp --dport 80 -j REDIRECT --to-ports 80 2>/dev/null; then
            return 0
        fi
        if iptables -t nat -I PREROUTING -d "$PORTAL_VIP" -p tcp --dport 80 -j REDIRECT --to-ports 80 2>/dev/null; then
            return 0
        fi
    fi
    if command -v nft >/dev/null 2>&1; then
        if ! nft list table ip "$NFT_TABLE" >/dev/null 2>&1; then
            nft -f - <<EOF
table ip $NFT_TABLE {
    chain prerouting {
        type nat hook prerouting priority dstnat - 5; policy accept;
        ip daddr $PORTAL_VIP tcp dport 80 redirect to :80
    }
}
EOF
        fi
    fi
}

remove_nat_redirect() {
    if command -v iptables >/dev/null 2>&1; then
        while iptables -t nat -D PREROUTING -d "$PORTAL_VIP" -p tcp --dport 80 -j REDIRECT --to-ports 80 2>/dev/null; do
            :
        done
    fi
    if command -v nft >/dev/null 2>&1; then
        nft delete table ip "$NFT_TABLE" 2>/dev/null || true
    fi
}

nat_redirect_active() {
    if command -v iptables >/dev/null 2>&1; then
        iptables -t nat -C PREROUTING -d "$PORTAL_VIP" -p tcp --dport 80 -j REDIRECT --to-ports 80 2>/dev/null && return 0
    fi
    if command -v nft >/dev/null 2>&1; then
        nft list table ip "$NFT_TABLE" >/dev/null 2>&1 && return 0
    fi
    return 1
}

signal_dnsmasq() {
    # dnsmasq runs inside a ujail PID namespace (its pidfile contains "1"),
    # so signal it via procd's ubus service interface.
    if ubus call service signal '{"name":"dnsmasq","signal":1}' >/dev/null 2>&1; then
        return 0
    fi
    /etc/init.d/dnsmasq reload >/dev/null 2>&1 || true
}

# Returns 0 if any WAN uplink is associated/up with an IP address, 1 if completely offline.
any_wan_up() {
    local iface status up ipv4 ipv6 rep_state

    # Check all known WAN-class netifd interfaces
    for iface in $(ubus list 'network.interface.*' 2>/dev/null | sed 's/^network\.interface\.//'); do
        case "$iface" in
            wan|wan6|secondwan|secondwan6|wwan|wwan6|wwan_*|tethering|tethering6|modem|modem_*|cellular*)
                status="$(ubus call "network.interface.${iface}" status 2>/dev/null || true)"
                up="$(printf '%s' "$status" | jsonfilter -e '@.up' 2>/dev/null || true)"
                if [ "$up" = "true" ]; then
                    ipv4="$(printf '%s' "$status" | jsonfilter -e '@["ipv4-address"][0].address' 2>/dev/null || true)"
                    ipv6="$(printf '%s' "$status" | jsonfilter -e '@["ipv6-address"][0].address' 2>/dev/null || true)"
                    if [ -n "$ipv4" ] || [ -n "$ipv6" ]; then
                        return 0
                    fi
                fi
                ;;
        esac
    done

    # Also check repeater state directly (state 2 = connected)
    rep_state="$(ubus call repeater status 2>/dev/null | jsonfilter -e '@.state' 2>/dev/null || true)"
    if [ "$rep_state" = "2" ]; then
        return 0
    fi

    return 1
}

enable_portal() {
    local lan_ip host
    lan_ip="$(get_lan_ip)"
    mkdir -p /tmp/hosts

    # Always ensure NAT redirect is present (self-heals after firewall reloads)
    ensure_nat_redirect

    {
        printf '# Managed by quick-repeater (active only while all WAN uplinks are down)\n'
        for host in $PORTAL_HOSTS; do
            printf '%s %s\n' "$PORTAL_VIP" "$host"
        done
    } > "$TMP_FILE"

    if [ -f "$PORTAL_FILE" ] && cmp -s "$TMP_FILE" "$PORTAL_FILE"; then
        rm -f "$TMP_FILE"
        return 0
    fi

    mv -f "$TMP_FILE" "$PORTAL_FILE"
    chmod 644 "$PORTAL_FILE"
    signal_dnsmasq
    logger -t "$TAG" "Offline captive portal ENABLED (${PORTAL_VIP}:80 -> ${lan_ip}:8088)"
}

disable_portal() {
    local had_nat=0
    if nat_redirect_active; then
        had_nat=1
    fi
    remove_nat_redirect

    if [ ! -f "$PORTAL_FILE" ]; then
        if [ "$had_nat" -eq 1 ]; then
            logger -t "$TAG" "Offline captive portal NAT redirect removed (WAN uplink active)"
        fi
        return 0
    fi
    rm -f "$PORTAL_FILE"
    signal_dnsmasq
    logger -t "$TAG" "Offline captive portal DISABLED (WAN uplink active)"
}

reconcile() {
    if any_wan_up; then
        disable_portal
    else
        enable_portal
    fi
}

print_status() {
    local wan_state="offline"
    local portal_state="off"
    local nat_state="off"
    if any_wan_up; then
        wan_state="online"
    fi
    if [ -f "$PORTAL_FILE" ]; then
        portal_state="on"
    fi
    if nat_redirect_active; then
        nat_state="on"
    fi
    printf 'wan=%s portal=%s nat=%s portal_vip=%s lan_ip=%s file=%s\n' \
        "$wan_state" "$portal_state" "$nat_state" "$PORTAL_VIP" "$(get_lan_ip)" "$PORTAL_FILE"
}

CMD="${1:-reconcile}"

case "$CMD" in
    reconcile)
        acquire_lock
        reconcile
        ;;
    on|enable)
        acquire_lock
        enable_portal
        ;;
    off|disable)
        acquire_lock
        disable_portal
        ;;
    watchdog)
        trap 'exit 0' INT TERM
        # Lightweight safety-net loop alongside hotplug.d
        while true; do
            ( acquire_lock; reconcile ) || true
            sleep 8
        done
        ;;
    status)
        print_status
        ;;
    *)
        echo "Usage: $0 {reconcile|on|off|status|watchdog}" >&2
        exit 1
        ;;
esac
