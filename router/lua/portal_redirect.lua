local uci_mod = require "uci"

local PORTAL_HOSTS_FILE = "/tmp/hosts/quick-repeater"

local function file_exists(path)
    local f = io.open(path, "r")
    if f then
        f:close()
        return true
    end
    return false
end

local function get_lan_ip()
    local cursor = uci_mod.cursor()
    local ip = cursor:get("network", "lan", "ipaddr")
    if type(ip) == "string" and ip ~= "" then
        return ip
    end
    return "192.168.8.1"
end

ngx.header["Cache-Control"] = "no-store, no-cache, must-revalidate, max-age=0"
ngx.header["Pragma"] = "no-cache"

if file_exists(PORTAL_HOSTS_FILE) then
    local lan_ip = get_lan_ip()
    return ngx.redirect("http://" .. lan_ip .. ":8088/", ngx.HTTP_MOVED_TEMPORARILY)
end

-- Portal mode was just disabled (client had a brief stale DNS cache hit).
-- Return 204 for Android/Google probes so the OS re-validates cleanly.
local uri = ngx.var.uri
if uri == "/generate_204" or uri == "/gen_204" then
    return ngx.exit(ngx.HTTP_NO_CONTENT)
end

return ngx.redirect("http://" .. get_lan_ip() .. ":8088/", ngx.HTTP_MOVED_TEMPORARILY)
