# Implementation Plan — Slate 7 Quick Repeater (Option 3)

## Context & Requirements

- **Router:** GL.iNet Slate 7 (`GL-BE3600`, OpenWrt-based GL.iNet 4.x firmware with `nginx` + `ubus`)
- **Primary Client:** Android Pixel 11 Pro (also supports iOS, macOS, Windows via standard OS captive-portal probes)
- **UX Target:** Match UniFi Travel Router's frictionless "turn on → get prompted → pick Wi-Fi to repeat" flow, with zero apps required on the phone.
- **Key Android Advantage:** Responding to `connectivitycheck.gstatic.com/generate_204` with a `302` redirect keeps Android's Captive Portal Login window bound to Wi-Fi rather than falling back to 5G.

## Open Decisions to Confirm with User

1. **Auth on Quick Picker:** Passwordless (relying on private Slate 7 Wi-Fi WPA password — fastest / most UniFi-like) vs. simple 4-digit PIN.
2. **Router LAN IP:** Default `192.168.8.1` or custom subnet.
3. **Manual Access Port:** Default `8088` (e.g., `http://192.168.8.1:8088`) so you can also switch upstream Wi-Fi anytime even when already online.

## Build Phases

### Phase 1: Inspect Exact Slate 7 Firmware Interfaces
- Run `./scripts/inspect-router.sh` against the Slate 7.
- Confirm:
  - Exact `ubus -v list repeater` methods & parameter shapes (`scan`, `connect`, `status`, `disconnect`)
  - `nginx` setup (`/etc/nginx/conf.d/gl.conf`, Lua/FastCGI/uhttpd availability)
  - `dnsmasq` `confdir` location and reload behavior
  - Whether WAN status is best detected via `ubus call repeater status` + Ethernet WAN (`wan` interface `up` state) so wired Ethernet also suppresses the popup.

### Phase 2: Build Backend API + Single-Page Mobile UI
- Build self-contained mobile-first UI (dark/light responsive, sorted by signal strength, band badge `2.4G`/`5G`/`6G`, lock icon, saved-network badge, refresh button, connect progress feedback, and link to full GL.iNet admin UI if ever needed).
- Build router-side API endpoints (`/api/status`, `/api/scan`, `/api/connect`, `/api/disconnect`) backed directly by Slate 7's native `repeater` service so saved networks stay synced with GL.iNet's own UI.

### Phase 3: Offline Captive-Portal Trigger & Hotel Portal Safety
- Build watchdog / `hotplug.d` hook:
  - **Trigger ON** only when *all* WAN uplinks (Ethernet WAN, Repeater, Tethering) are disconnected.
  - Intercept only OS connectivity check hostnames (`connectivitycheck.gstatic.com`, `clients3.google.com`, `captive.apple.com`, `www.msftconnecttest.com`, `detectportal.firefox.com`) via a dedicated `dnsmasq` conf file + `nginx` redirect to the picker.
  - **Trigger OFF** immediately when repeater associates (gets an IP on `wwan`/`sta` or Ethernet WAN comes up) — **never** wait for external internet ping so hotel captive portals pass through cleanly!
  - Optional: Support RFC 8910 (`dhcp-option=114`) if clean to toggle dynamically, or keep it purely DNS+HTTP redirect for instant teardown without DHCP lease renewal lag.

### Phase 4: Installer, Uninstaller & Verification
- Write `scripts/install.sh` (backs up modified files, deploys over SSH/SCP, tests `nginx -t`, registers paths in `/etc/sysupgrade.conf`).
- Write `scripts/uninstall.sh` (cleanly restores stock state).
- Test end-to-end on Pixel 11 Pro + Slate 7 (boot offline → auto-popup → join encrypted Wi-Fi → verify redirect turns off → test hotel/captive portal pass-through → test Ethernet WAN suppression).
