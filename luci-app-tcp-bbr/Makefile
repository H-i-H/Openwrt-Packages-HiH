include $(TOPDIR)/rules.mk

PKG_NAME:=luci-app-tcp-bbr
PKG_VERSION:=1.0.0
PKG_RELEASE:=1
PKG_LICENSE:=GPL-2.0-or-later
PKG_MAINTAINER:=H-i-H

LUCI_TITLE:=LuCI support for switching TCP congestion control
LUCI_DESCRIPTION:=提供 TCP 拥塞控制算法（BBR / CUBIC / RENO）切换界面，保存后立即生效并在开机时自动应用。
LUCI_DEPENDS:=+tcp-bbr +luci-compat
LUCI_PKGARCH:=all

include $(TOPDIR)/feeds/luci/luci.mk
