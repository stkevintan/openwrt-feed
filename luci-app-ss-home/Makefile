# SPDX-License-Identifier: Apache-2.0
#
# Copyright (C) 2026 Kevin Tan <stkevintan@zju.edu.cn>

include $(TOPDIR)/rules.mk

LUCI_TITLE:=LuCI support for a Shadowsocks-rust server to reach home
LUCI_DEPENDS:=+luci-base +shadowsocks-rust-ssserver +firewall4
LUCI_PKGARCH:=all
LUCI_URL:=https://github.com/stkevintan/luci-app-ss-home
LUCI_MAINTAINER:=Kevin Tan <stkevintan@zju.edu.cn>

PKG_VERSION:=1.0.0
PKG_RELEASE:=1
PKG_PO_VERSION:=1.0.0-r1

PKG_LICENSE:=Apache-2.0
PKG_MAINTAINER:=Kevin Tan <stkevintan@zju.edu.cn>

define Package/luci-app-ss-home/conffiles
/etc/config/ss-home
endef

include $(TOPDIR)/feeds/luci/luci.mk

# call BuildPackage - OpenWrt buildroot signature
