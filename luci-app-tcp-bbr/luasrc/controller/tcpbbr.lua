-- TCP 拥塞控制切换页面的控制器入口
module("luci.controller.tcpbbr", package.seeall)

local fs = require "nixio.fs"

function index()
if not fs.access("/etc/config/tcpbbr") then
return
end
entry({"admin", "network", "tcpbbr"}, cbi("tcpbbr"), _("TCP 加速"), 61).dependent = false
end
