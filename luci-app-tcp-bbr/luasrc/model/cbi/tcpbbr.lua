-- TCP 拥塞控制设置表单
local sys = require "luci.sys"

local m = Map("tcpbbr", translate("TCP 加速"),
translate("切换 TCP 拥塞控制算法，保存后立即生效，并在开机时自动应用。"))

local s = m:section(TypedSection, "settings", translate("拥塞控制设置"))
s.anonymous = true
s.addremove = false

local cc = s:option(ListValue, "congestion_control", translate("拥塞控制算法"))
local avail = (sys.exec("cat /proc/sys/net/ipv4/tcp_available_congestion_control 2>/dev/null") or "")
for alg in avail:gmatch("%S+") do
cc:value(alg, alg:upper())
end
if #cc.keylist == 0 then
cc:value("bbr", "BBR")
cc:value("cubic", "CUBIC")
cc:value("reno", "RENO")
end

local qd = s:option(ListValue, "default_qdisc", translate("默认队列规则 (qdisc)"))
qd:value("", translate("保持系统默认"))
qd:value("fq", "fq（BBR 推荐）")
qd:value("fq_codel", "fq_codel")
qd:value("pfifo_fast", "pfifo_fast")

function m.on_after_commit()
sys.call("/etc/init.d/tcp-bbr restart >/dev/null 2>&1")
end

return m
