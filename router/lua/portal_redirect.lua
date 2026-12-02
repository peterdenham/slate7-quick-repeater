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
    local ok, ip = pcall(function()
        local cursor = uci_mod.cursor()
        return cursor:get("network", "lan", "ipaddr")
    end)
    if ok and type(ip) == "string" and ip ~= "" then
        return ip
    end
    return "192.168.8.1"
end

ngx.header["Cache-Control"] = "no-store, no-cache, must-revalidate, max-age=0"
ngx.header["Pragma"] = "no-cache"

if file_exists(PORTAL_HOSTS_FILE) then
    return ngx.redirect("http://" .. get_lan_ip() .. ":8088/", ngx.HTTP_MOVED_TEMPORARILY)
end

-- Portal mode was just disabled (client hit a brief stale DNS cache entry).
-- Return standard OS probe success responses so clients don't loop on stale redirects.
local uri = ngx.var.uri
if uri == "/generate_204" or uri == "/gen_204" then
    return ngx.exit(ngx.HTTP_NO_CONTENT)
elseif uri == "/hotspot-detect.html" then
    ngx.header["Content-Type"] = "text/html"
    ngx.say("<HTML><HEAD><TITLE>Success</TITLE></HEAD><BODY>Success</BODY></HTML>")
    return ngx.exit(ngx.HTTP_OK)
elseif uri == "/connecttest.txt" then
    ngx.header["Content-Type"] = "text/plain"
    ngx.print("Microsoft Connect Test")
    return ngx.exit(ngx.HTTP_OK)
elseif uri == "/ncsi.txt" then
    ngx.header["Content-Type"] = "text/plain"
    ngx.print("Microsoft NCSI")
    return ngx.exit(ngx.HTTP_OK)
elseif uri == "/success.txt" then
    ngx.header["Content-Type"] = "text/plain"
    ngx.say("success")
    return ngx.exit(ngx.HTTP_OK)
end

return ngx.redirect("http://" .. get_lan_ip() .. ":8088/", ngx.HTTP_MOVED_TEMPORARILY)
