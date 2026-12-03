# Slate 7 Quick Repeater

A lightweight, router-hosted **offline auto-popup Wi-Fi picker** for the **GL.iNet Slate 7 (`GL-BE3600`)**.

Plug in your Slate 7 at a hotel, Airbnb, or café, join its Wi-Fi from your phone, and immediately get the OS **"Sign in to network"** prompt with a clean, single-purpose Wi-Fi picker — no app, no typing `192.168.8.1`, and no logging into the full router admin UI.

## Demo

<p align="center">
  <img src="docs/demo/slate7-quick-repeater-demo.gif" alt="Slate 7 Quick Repeater end-to-end demo" width="800" />
</p>

<p align="center">
  <a href="docs/demo/slate7-quick-repeater-demo.mp4">Watch full 720p 30fps MP4 video</a>
</p>

### Mobile UI Screenshots

<p align="center">
  <img src="docs/screenshots/wifi-light.png" alt="Slate 7 Quick Repeater — Light mode connected" width="265" />
  <img src="docs/screenshots/wifi-dark.png" alt="Slate 7 Quick Repeater — Dark mode offline" width="265" />
  <img src="docs/screenshots/wifi-connect-sheet.png" alt="Slate 7 Quick Repeater — Connect bottom sheet" width="265" />
</p>

## Why This Exists

Every time you move a travel router to a new location, connecting it to upstream Wi-Fi usually means opening a browser, fighting cellular fallback, typing `192.168.8.1`, entering your admin password, and clicking through menus.

Slate 7 Quick Repeater automates that flow:

1. **Boot offline:** When all WAN uplinks (Repeater, Ethernet WAN, Second WAN, USB Tethering, cellular) are down, the router intercepts only standard OS connectivity-check hostnames (`connectivitycheck.gstatic.com`, `captive.apple.com`, `www.msftconnecttest.com`, `detectportal.firefox.com`, etc.).
2. **Instant OS prompt:** Android, iOS, macOS, and Windows receive a `302` redirect to `http://192.168.8.1:8088/` and open their native captive-portal sheet while keeping Wi-Fi bound cleanly (preventing Android 5G fallback).
3. **One-screen Wi-Fi picker:** Pick a nearby network (with signal strength, `5 GHz`/`2.4 GHz` bands, `Saved` one-tap reconnect, hidden network support, and live join progress).
4. **Hotel-portal-safe teardown:** The instant the repeater associates and receives an IP (never waiting for external internet ping), local DNS interception is removed with `TTL=0` so normal internet — and any real hotel captive portal — passes straight through untouched.
5. **Always available manually:** Visit `http://192.168.8.1:8088/` anytime to switch upstream Wi-Fi even while already online.

---

## Install Instructions (For Humans)

### Tested On
- **Hardware:** GL.iNet Slate 7 (`GL-BE3600`)
- **Firmware:** GL.iNet `4.10.1` & `4.10.3` (`OpenWrt 23.05-SNAPSHOT`) with stock `nginx` + `ngx_http_lua_module`, `oui.ubus`, and `dnsmasq` (`addn-hosts=/tmp/hosts` + `filter-AAAA`)

### Prerequisites
- Your computer connected to the Slate 7's Wi-Fi or LAN (default router IP `192.168.8.1`)
- Your Slate 7's `root` SSH password (same as the GL.iNet web admin password)

### 1. Clone the repository

```sh
git clone https://github.com/peterdenham/slate7-quick-repeater.git
cd slate7-quick-repeater
```

### 2. (Optional) Add your SSH key to the Slate 7

OpenWrt's Dropbear SSH server reads `/etc/dropbear/authorized_keys`. Adding your key once avoids entering your password multiple times during install/updates:

```sh
# Optional: clear an old host key if you previously used another GL.iNet router on 192.168.8.1
ssh-keygen -R 192.168.8.1

# Install your public key (prompts once for your GL.iNet admin password)
cat ~/.ssh/id_ed25519.pub | ssh root@192.168.8.1 \
  'mkdir -p /etc/dropbear /root/.ssh && tee -a /etc/dropbear/authorized_keys >> /root/.ssh/authorized_keys && chmod 600 /etc/dropbear/authorized_keys /root/.ssh/authorized_keys'
```

### 3. (Optional) Inspect your router first (read-only)

```sh
./scripts/inspect-router.sh
# Or with a custom router LAN IP:
./scripts/inspect-router.sh 192.168.50.1
```

### 4. Install onto the Slate 7

```sh
./scripts/install.sh
# Or with a custom router LAN IP / SSH user:
./scripts/install.sh 192.168.50.1 root
```

What `install.sh` does:
- Uploads the UI, native `nginx` Lua API, captive redirector, `hotplug.d` hook, and `procd` boot/watchdog service without touching stock `/etc/nginx/conf.d/gl.conf`.
- Runs `nginx -t` before reloading — if validation fails, it automatically removes its nginx config so your stock GL.iNet admin UI is never broken.
- Registers all installed paths in `/etc/sysupgrade.conf` so the setup survives firmware upgrades (when "Keep Settings" is selected).
- Starts the service and reconciles the current WAN state.

### 5. Verify & Test

- **Manual UI:** Open `http://192.168.8.1:8088/` on your phone or laptop. Confirm nearby networks load and `http://192.168.8.1/` still opens the stock GL.iNet admin UI.
- **Offline auto-popup test:** Tap **Disconnect** in the Quick Repeater UI (with Ethernet WAN unplugged), then reconnect your phone to the Slate 7's Wi-Fi. Your phone should immediately display **"Sign in to network"** and open the Quick Repeater picker. Join a Wi-Fi network and confirm the redirect turns off automatically once connected.

### Uninstall (Restore Stock State)

```sh
./scripts/uninstall.sh
# Or with a custom router LAN IP:
./scripts/uninstall.sh 192.168.50.1 root
```

Removes every installed file, clears `/tmp/hosts/quick-repeater`, strips the marked block from `/etc/sysupgrade.conf`, signals `dnsmasq`, and reloads `nginx`.

---

## Install Instructions for an LLM / Coding Agent

Want an AI coding agent (Claude Code, Antigravity, Codex, Cursor, Gemini CLI, etc.) to inspect, install, and verify this on your Slate 7 for you? Connect your computer to your Slate 7 Wi-Fi/LAN and paste the prompt below:

````markdown
Install and verify `slate7-quick-repeater` (https://github.com/peterdenham/slate7-quick-repeater) on my GL.iNet Slate 7 router.

Follow these steps carefully:

1. **Clone or open the repo** locally (`git clone https://github.com/peterdenham/slate7-quick-repeater.git` if not already present).
2. **Check SSH connectivity** to my Slate 7 (default `root@192.168.8.1`, or ask me if my router IP is different).
   - Note: OpenWrt Dropbear stores SSH keys in `/etc/dropbear/authorized_keys`. If SSH key auth isn't set up yet or `~/.ssh/known_hosts` conflicts with an older GL.iNet router, give me the exact one-liner to add my SSH key and wait for me to run it.
3. **Run read-only firmware inspection first:**
   - Execute `./scripts/inspect-router.sh <ROUTER_IP>`.
   - Verify the router has:
     - `ubus` object `repeater` (`scan`, `connect`, `status`, `disconnect`)
     - `nginx` with Lua (`ngx_http_lua_module`, `oui.ubus`, `uci`, `cjson`) and `/etc/nginx/conf.d/*.conf` include
     - `dnsmasq` using `addn-hosts=/tmp/hosts` and `filter-AAAA`
   - Do **not** print or commit any of my stored Wi-Fi passwords/keys from UCI or `repeater status`.
   - If my firmware differs (e.g., different WAN interface names, custom port, or different `dnsmasq` setup), adapt the files cleanly before deploying and explain what you changed.
4. **Deploy using `./scripts/install.sh <ROUTER_IP>`** (never edit `/etc/nginx/conf.d/gl.conf`; keep the `nginx -t` rollback guard intact).
5. **Run live, non-disruptive verification** without permanently breaking my active internet connection:
   - `GET http://<ROUTER_IP>:8088/` returns `200 OK`
   - `GET http://<ROUTER_IP>/` still returns `200 OK` (stock GL.iNet admin UI untouched)
   - `GET http://<ROUTER_IP>:8088/api/status` and `GET http://<ROUTER_IP>:8088/api/scan?cached=0` return valid JSON with nearby networks
   - `POST http://<ROUTER_IP>:8088/api/disconnect` **without** the `X-Quick-Repeater: 1` header returns `403` (CSRF protection working)
   - Captive-portal toggle test (takes <2 seconds):
     - Run `/usr/sbin/quick-repeater-portal on` on the router
     - Confirm `dig +noall +answer @<ROUTER_IP> connectivitycheck.gstatic.com A` returns `198.51.100.1` with `TTL=0`
     - Confirm `curl -sI -H "Host: connectivitycheck.gstatic.com" http://198.51.100.1/generate_204` returns `302` to `http://<ROUTER_IP>:8088/`
     - Immediately run `/usr/sbin/quick-repeater-portal reconcile` and confirm DNS reverts to the real upstream IP, `/tmp/hosts/quick-repeater` is removed, and `/usr/sbin/quick-repeater-portal status` reports `portal=off nat=off`
   - Confirm `quick-repeater` watchdog is running and `logread | grep -iE "dnsmasq|quick-repeater"` shows clean reloads without errors.
6. **Report results** concisely and tell me how to test the offline auto-popup on my phone and how to roll back via `./scripts/uninstall.sh`.
````

---

## Architecture & Security

| Path in Repo | Path on Router | Purpose |
| --- | --- | --- |
| `router/www/index.html` | `/www/quick-repeater/index.html` | Self-contained mobile-first UI (no external CDNs, automatic light/dark theme) |
| `router/lua/quick_repeater_api.lua` | `/usr/share/quick-repeater/api.lua` | Native `nginx` Lua API using GL.iNet's `oui.ubus` cosocket proxy and `uci` |
| `router/lua/portal_redirect.lua` | `/usr/share/quick-repeater/portal_redirect.lua` | Port `80` handler for OS connectivity probes (`302` while offline, `204` fallback if stale DNS) |
| `router/nginx/quick-repeater.conf` | `/etc/nginx/conf.d/quick-repeater.conf` | Port `8088` UI/API server + named port `80` captive-probe server (leaves `gl.conf` untouched) |
| `router/bin/quick-repeater-portal.sh` | `/usr/sbin/quick-repeater-portal` | Checks WAN uplink association and toggles `/tmp/hosts/quick-repeater` (`198.51.100.1`), temporary TCP/80 `PREROUTING` redirect, and `procd` `SIGHUP` to jailed `dnsmasq` |
| `router/hotplug/99-quick-repeater` | `/etc/hotplug.d/iface/99-quick-repeater` | Instant `<100ms` trigger on `ifup` / `ifdown` / `ifupdate` for WAN interfaces |
| `router/init/quick-repeater` | `/etc/init.d/quick-repeater` | Boot reconcile + lightweight 8-second `procd` safety-net watchdog |

### Security Model
- **LAN-only access:** Relies on your Slate 7's private WPA2/WPA3 Wi-Fi password for zero-friction travel UX. Stock GL.iNet firewall rules (`lan`: `ACCEPT`, `wan`/`guest`/`iot`: `DROP`/`REJECT`) block port `8088` outside LAN.
- **CSRF protection:** State-changing `POST` endpoints (`/api/connect`, `/api/disconnect`) require the custom `X-Quick-Repeater: 1` header and same-origin validation, preventing cross-site requests from web pages while online.
- **Server-side credentials:** Saved network passwords in `/etc/config/repeater` are read server-side in Lua for one-tap reconnect and are never sent to the browser.

---

## Troubleshooting

- **Check live portal & uplink status on the router:**
  ```sh
  ssh root@192.168.8.1 '/usr/sbin/quick-repeater-portal status'
  ```
- **Check recent logs:**
  ```sh
  ssh root@192.168.8.1 'logread | grep -iE "quick-repeater|dnsmasq" | tail -n 30'
  ```
- **Why do offline probes resolve to `198.51.100.1` instead of `192.168.8.1`?**
  Modern Android (`NetworkMonitor`) ignores captive-portal probes that resolve to private RFC 1918 addresses (`192.168.x.x`), marking Wi-Fi as "Connected, no internet" instead of showing the sign-in sheet. Resolving probe domains to `198.51.100.1` (RFC 5737 TEST-NET-2) and temporarily redirecting TCP/80 for that IP to the router's port `80` while offline triggers Android's native sign-in sheet immediately and cleans up automatically once any WAN uplink connects.
- **Why does `dnsmasq` use `ubus call service signal` instead of `kill -HUP`?**
  On OpenWrt 23.05 / GL.iNet 4.x, `dnsmasq` runs inside a `ujail` PID namespace so its PID file contains `1`. Signaling via `procd` (`ubus call service signal '{"name":"dnsmasq","signal":1}'`) delivers `SIGHUP` cleanly into the jail with zero restart and zero DHCP interruption.
- **Phone doesn't auto-popup when offline:**
  Make sure Ethernet WAN and USB tethering are unplugged (any active uplink intentionally suppresses the popup), and confirm `quick-repeater-portal status` reports `wan=offline portal=on`. You can always open `http://192.168.8.1:8088/` directly as a fallback.
