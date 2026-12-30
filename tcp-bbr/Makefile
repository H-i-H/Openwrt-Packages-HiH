include $(TOPDIR)/rules.mk

PKG_NAME:=tcp-bbr
PKG_VERSION:=1.0.0
PKG_RELEASE:=1
PKG_LICENSE:=GPL-2.0-or-later
PKG_MAINTAINER:=H-i-H
PKG_BUILD_DIR:=$(BUILD_DIR)/$(PKG_NAME)

include $(INCLUDE_DIR)/package.mk

define Build/Prepare
endef

define Build/Compile
endef

define Package/tcp-bbr
  SECTION:=net
  CATEGORY:=Network
  TITLE:=TCP congestion control defaults (BBR / CUBIC)
  DEPENDS:=+kmod-tcp-bbr
endef

define Package/tcp-bbr/description
  设置 TCP 拥塞控制算法默认值，默认启用 BBR。
  可通过 luci-app-tcp-bbr 切换为 CUBIC、RENO 等内核已注册的算法。
endef

define Package/tcp-bbr/conffiles
/etc/sysctl.d/99-tcp-congestion.conf
endef

define Package/tcp-bbr/install
	$(INSTALL_DIR) $(1)/etc/sysctl.d
	$(INSTALL_DATA) ./files/99-tcp-congestion.conf $(1)/etc/sysctl.d/99-tcp-congestion.conf
endef

$(eval $(call BuildPackage,tcp-bbr))
