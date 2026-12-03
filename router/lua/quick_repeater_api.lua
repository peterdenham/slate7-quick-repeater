local ok_safe, cjson = pcall(require, "cjson.safe")
if not ok_safe then
    cjson = require "cjson"
end
local ubus = require "oui.ubus"
local uci_mod = require "uci"

cjson.encode_empty_table_as_object(false)

local PORTAL_HOSTS_FILE = "/tmp/hosts/quick-repeater"

local function send_json(status, tbl)
    ngx.status = status
    ngx.header["Content-Type"] = "application/json; charset=utf-8"
    ngx.header["Cache-Control"] = "no-store, no-cache, must-revalidate, max-age=0"
    ngx.header["X-Content-Type-Options"] = "nosniff"
    ngx.say(cjson.encode(tbl))
    return ngx.exit(status)
end

local function file_exists(path)
    local f = io.open(path, "r")
    if f then
        f:close()
        return true
    end
    return false
end

local function check_csrf()
    local hdr = ngx.req.get_headers()
    if hdr["x-quick-repeater"] ~= "1" then
        return false, "Missing required header"
    end
    local origin = hdr["origin"]
    local host = hdr["host"]
    if origin and host then
        local expected_http = "http://" .. host
        local expected_https = "https://" .. host
        if origin ~= expected_http and origin ~= expected_https then
            return false, "Origin mismatch"
        end
    end
    return true
end

local function read_json_body()
    ngx.req.read_body()
    local data = ngx.req.get_body_data()
    if not data then
        local fname = ngx.req.get_body_file()
        if fname then
            local f = io.open(fname, "r")
            if f then
                data = f:read("*a")
                f:close()
            end
        end
    end
    if not data or data == "" then
        return {}
    end
    local ok, parsed, err = pcall(cjson.decode, data)
    if not ok or type(parsed) ~= "table" then
        return nil, (type(parsed) == "string" and parsed) or err or "Invalid JSON body"
    end
    return parsed
end

local function get_saved_networks()
    local by_ssid = {}
    local list = {}
    local ok = pcall(function()
        local cursor = uci_mod.cursor()
        cursor:foreach("repeater", "network", function(s)
            if type(s.ssid) == "string" and s.ssid ~= "" then
                local has_key = (type(s.key) == "string" and s.key ~= "")
                local prev = by_ssid[s.ssid]
                if not prev then
                    list[#list + 1] = s.ssid
                end
                -- Prefer newer entries or entries with a stored key
                if not prev or has_key or not prev.has_key then
                    by_ssid[s.ssid] = {
                        ssid = s.ssid,
                        bssid = s.bssid,
                        key = s.key,
                        identity = s.identity,
                        has_key = has_key,
                    }
                end
            end
        end)
    end)
    if not ok then
        return {}, {}
    end
    return by_ssid, list
end

local function get_lan_ip()
    local ok, ip = pcall(function()
        local cursor = uci_mod.cursor()
        return cursor:get("network", "lan", "ipaddr")
    end)
    if ok and type(ip) == "string" and ip ~= "" then
        return ip
    end
    return "192.168.8.1"
end

-- NOTE: Do NOT wrap ubus.call() in pcall(). GL.iNet's nginx uses standard Lua 5.1
-- (not LuaJIT), and oui.ubus uses yielding ngx.socket cosockets which throw
-- "attempt to yield across metamethod/C-call boundary" inside pcall().
-- oui.ubus.call() already returns nil, err on failure.
local function safe_ubus_call(object, method, params, timeout)
    return ubus.call(object, method, params or {}, timeout)
end

local function iface_is_up(name)
    local res = safe_ubus_call("network.interface." .. name, "status", {}, 3000)
    if type(res) ~= "table" or res.up ~= true then
        return false, nil
    end

    local ip = nil
    if type(res["ipv4-address"]) == "table" and res["ipv4-address"][1] and res["ipv4-address"][1].address then
        local a = res["ipv4-address"][1]
        ip = a.mask and (a.address .. "/" .. tostring(a.mask)) or a.address
        return true, ip
    end
    if type(res["ipv6-address"]) == "table" and res["ipv6-address"][1] and res["ipv6-address"][1].address then
        local a = res["ipv6-address"][1]
        ip = a.mask and (a.address .. "/" .. tostring(a.mask)) or a.address
        return true, ip
    end

    return false, nil
end

local function check_cellular_up()
    local ok, objs = pcall(ubus.objects)
    if not ok or type(objs) ~= "table" then
        return false, nil
    end
    for _, obj in ipairs(objs) do
        if type(obj) == "string" then
            local name = obj:match("^network%.interface%.(.+)$")
            if name and (name == "modem" or name:match("^modem_") or name:match("^cellular")) then
                local up, ip = iface_is_up(name)
                if up then
                    return true, ip
                end
            end
        end
    end
    return false, nil
end

local function classify_security(ap)
    local rsn = type(ap.rsn) == "table" and ap.rsn or nil
    local auth = rsn and type(rsn.auth_suites) == "table" and rsn.auth_suites or nil
    local caps = type(ap.caps) == "table" and ap.caps or {}

    if auth then
        if auth["8021X"] or auth["EAP"] or auth["802.1X"] or auth["FT_8021X"] or auth["EAP_SHA256"] then
            return true, "Enterprise"
        end
        if auth["SAE"] and auth["PSK"] then
            return true, "WPA2/WPA3"
        end
        if auth["SAE"] then
            return true, "WPA3"
        end
        if auth["PSK"] or auth["FT_PSK"] or auth["PSK_SHA256"] then
            return true, "WPA2"
        end
    end

    if type(ap.wpa) == "table" then
        return true, "WPA"
    end

    if caps["PRIVACY"] then
        return true, "Secured"
    end

    return false, "Open"
end

local function format_band(band)
    if band == "6g" then return "6G" end
    if band == "5g" then return "5G" end
    if band == "2g" then return "2.4G" end
    return tostring(band or "")
end

local function handle_status()
    local rep, rep_err = safe_ubus_call("repeater", "status", {}, 5000)
    local repeater_ok = (type(rep) == "table")
    if not repeater_ok then
        rep = {}
    end

    local wan_up, wan_ip = iface_is_up("wan")
    local secondwan_up, secondwan_ip = iface_is_up("secondwan")
    local wwan_up, wwan_ip = iface_is_up("wwan")
    local teth_up, teth_ip = iface_is_up("tethering")
    local cell_up, cell_ip = check_cellular_up()

    local _, saved_list = get_saved_networks()
    local ipv4 = type(rep.ipv4) == "table" and rep.ipv4 or {}

    return send_json(200, {
        ok = true,
        repeater_ok = repeater_ok,
        repeater_error = repeater_ok and nil or tostring(rep_err or "Repeater service unavailable"),
        lan_ip = get_lan_ip(),
        portal_active = file_exists(PORTAL_HOSTS_FILE),
        any_wan_up = (wan_up or secondwan_up or wwan_up or teth_up or cell_up or rep.state == 2),
        uplinks = {
            wan = { up = wan_up, ip = wan_ip },
            secondwan = { up = secondwan_up, ip = secondwan_ip },
            wwan = { up = wwan_up, ip = wwan_ip },
            tethering = { up = teth_up, ip = teth_ip },
            cellular = { up = cell_up, ip = cell_ip },
        },
        repeater = {
            state = rep.state or 0,
            state_s = rep.state_s or "disconnected",
            ssid = rep.ssid or "",
            bssid = rep.bssid or "",
            signal = rep.signal,
            band = format_band(rep.band),
            band_raw = rep.band or "",
            channel = rep.channel,
            ip = ipv4.ip or wwan_ip or "",
            gateway = ipv4.gateway or "",
            portal = rep.portal == true,
            portal_detecting = rep.portal_detecting == true,
            fail_type = rep.fail_type or "",
            wifi_generation = rep.wifi_generation or "",
            running = rep.running == true,
        },
        saved_ssids = saved_list,
    })
end

local function handle_scan()
    local args = ngx.req.get_uri_args()
    local cached = (args.cached == "1" or args.cached == "true")

    local res, err = safe_ubus_call("repeater", "scan", { cached = cached }, 25000)
    if type(res) ~= "table" then
        return send_json(502, { ok = false, error = tostring(err or "Wi-Fi scan failed") })
    end

    local rep = safe_ubus_call("repeater", "status", {}, 3000) or {}
    local active_ssid = (rep.state == 2 and type(rep.ssid) == "string") and rep.ssid or ""
    local saved_map = get_saved_networks()

    local survey = type(res.survey) == "table" and res.survey or {}
    local grouped = {}

    for _, ap in ipairs(survey) do
        local ssid = ap.ssid
        if type(ssid) == "string" and ssid ~= "" then
            local signal = tonumber(ap.signal) or -100
            local secured, security = classify_security(ap)
            local band_label = format_band(ap.band)
            local existing = grouped[ssid]

            if not existing then
                local saved_entry = saved_map[ssid]
                grouped[ssid] = {
                    ssid = ssid,
                    bssid = ap.bssid or "",
                    signal = math.floor(signal + 0.5),
                    band = band_label,
                    bands = { [band_label] = true },
                    channel = ap.channel,
                    secured = secured,
                    security = security,
                    saved = (saved_entry ~= nil),
                    saved_has_key = (saved_entry ~= nil and saved_entry.has_key == true),
                    connected = (ssid == active_ssid),
                }
            else
                if band_label ~= "" then
                    existing.bands[band_label] = true
                end
                if signal > existing.signal then
                    existing.signal = math.floor(signal + 0.5)
                    existing.bssid = ap.bssid or existing.bssid
                    existing.band = band_label
                    existing.channel = ap.channel
                    existing.secured = secured
                    existing.security = security
                end
            end
        end
    end

    local networks = {}
    for _, item in pairs(grouped) do
        local band_list = {}
        for _, b in ipairs({ "6G", "5G", "2.4G" }) do
            if item.bands[b] then
                band_list[#band_list + 1] = b
            end
        end
        item.bands = band_list
        networks[#networks + 1] = item
    end

    table.sort(networks, function(a, b)
        if a.connected ~= b.connected then
            return a.connected
        end
        if a.signal ~= b.signal then
            return a.signal > b.signal
        end
        return a.ssid:lower() < b.ssid:lower()
    end)

    return send_json(200, {
        ok = true,
        cached = cached,
        count = #networks,
        networks = networks,
    })
end

local function handle_connect()
    local csrf_ok, csrf_err = check_csrf()
    if not csrf_ok then
        return send_json(403, { ok = false, error = csrf_err })
    end

    local body, err = read_json_body()
    if not body then
        return send_json(400, { ok = false, error = err })
    end

    local ssid = body.ssid
    if type(ssid) ~= "string" or ssid == "" or #ssid > 64 then
        return send_json(400, { ok = false, error = "Invalid SSID" })
    end

    local key = type(body.key) == "string" and body.key or ""
    if #key > 128 then
        return send_json(400, { ok = false, error = "Password is too long" })
    end
    local identity = type(body.identity) == "string" and body.identity or ""
    if #identity > 128 then
        return send_json(400, { ok = false, error = "Username is too long" })
    end

    if key == "" and body.use_saved == true then
        local saved_map = get_saved_networks()
        local entry = saved_map[ssid]
        if not entry or not entry.has_key then
            return send_json(400, { ok = false, error = "Saved password not found on router — enter the Wi-Fi password manually." })
        end
        key = entry.key
        if identity == "" and type(entry.identity) == "string" and entry.identity ~= "" then
            identity = entry.identity
        end
    end

    local params = {
        ssid = ssid,
        remember = (body.remember ~= false),
        manual = true,
    }

    if key ~= "" then
        params.key = key
    end
    if identity ~= "" then
        params.identity = identity
    end
    if type(body.bssid) == "string" and body.bssid:match("^%x%x:%x%x:%x%x:%x%x:%x%x:%x%x$") then
        params.bssid = body.bssid
    end

    local res, ubus_err = safe_ubus_call("repeater", "connect", params, 20000)
    if not res and ubus_err then
        return send_json(502, { ok = false, error = tostring(ubus_err) })
    end

    return send_json(200, {
        ok = true,
        ssid = ssid,
        result = res or {},
    })
end

local function handle_disconnect()
    local csrf_ok, csrf_err = check_csrf()
    if not csrf_ok then
        return send_json(403, { ok = false, error = csrf_err })
    end

    local res, ubus_err = safe_ubus_call("repeater", "disconnect", {}, 10000)
    if not res and ubus_err then
        return send_json(502, { ok = false, error = tostring(ubus_err) })
    end

    return send_json(200, {
        ok = true,
        result = res or {},
    })
end

local uri = ngx.var.uri
local method = ngx.req.get_method()

if uri == "/api/status" and method == "GET" then
    return handle_status()
elseif uri == "/api/scan" and method == "GET" then
    return handle_scan()
elseif uri == "/api/connect" and method == "POST" then
    return handle_connect()
elseif uri == "/api/disconnect" and method == "POST" then
    return handle_disconnect()
else
    return send_json(404, { ok = false, error = "Not found" })
end
