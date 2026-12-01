# Slate 7 Quick Repeater

A lightweight, router-hosted **Offline Auto-Popup Portal** for the **GL.iNet Slate 7 (GL-BE3600)** so connecting it to a new hotel/travel Wi-Fi network from an **Android Pixel 11 Pro** (or any phone/laptop) feels as effortless as the UniFi Travel Router.

## Goal

Eliminate the friction of manually opening `192.168.8.1`, entering the admin password, and navigating menus every time you travel to a new location:

1. Plug in the Slate 7.
2. Your Pixel auto-joins the Slate 7 Wi-Fi.
3. Because WAN is currently down, the Slate 7 answers Android's connectivity check (`connectivitycheck.gstatic.com/generate_204`) with a redirect to a clean, single-purpose local Wi-Fi picker.
4. Android automatically displays its native **"Sign in to Wi-Fi network"** sheet (keeping Wi-Fi bound cleanly without fighting 5G cellular fallback).
5. Pick the hotel/local Wi-Fi, enter its password (if required), and tap **Connect**.
6. Once the Slate 7 associates upstream, it immediately disables its local captive redirect so normal internet—and any real hotel captive portal—passes straight through untouched.

## Planned Architecture

- **`router/www/`** — Self-contained, offline-first mobile HTML/JS Wi-Fi picker (no external CDNs).
- **`router/cgi-bin/` or Lua handler** — Talks locally to GL.iNet's `repeater` (`ubus` / UCI) backend to scan networks, connect, and report status.
- **`router/bin/quick-repeater-watchdog.sh`** — Watches WAN/repeater link state; enables `dnsmasq` captive-portal check interception only when WAN is disconnected and disables it immediately upon association.
- **`router/nginx/`** — Lightweight `nginx` server block (e.g. port `8088`) serving the Wi-Fi picker + `/generate_204` redirect without touching GL.iNet's standard admin UI on `192.168.8.1`.
- **`scripts/inspect-router.sh`** — Read-only discovery script to verify exact Slate 7 firmware `ubus`, `nginx`, and `dnsmasq` details before deploying.
- **`scripts/install.sh` & `scripts/uninstall.sh`** — Idempotent SSH installer/uninstaller with `/etc/sysupgrade.conf` persistence support.

## First Step

Run the read-only inspection script while connected to your Slate 7:

```sh
./scripts/inspect-router.sh
# or with a custom router IP:
./scripts/inspect-router.sh 192.168.50.1
```
