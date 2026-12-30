include $(TOPDIR)/rules.mk

PKG_NAME:=luci-app-tcp-bbr
PKG_VERSION:=1.0.0
PKG_RELEASE:=1

PKG_MAINTAINER:=H-i-H

LUCI_TITLE:=LuCI support for TCP congestion control
LUCI_DEPENDS:=+tcp-bbr +luci-compat
LUCI_PKGARCH:=all

include $(TOPDIR)/feeds/luci/luci.mk

# call BuildPackage - OpenWrt buildroot signature
