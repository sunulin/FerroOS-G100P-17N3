include $(TOPDIR)/rules.mk

PKG_NAME:=dns-guard
PKG_VERSION:=1.0
PKG_RELEASE:=1

include $(INCLUDE_DIR)/package.mk

define Package/dns-guard
  SECTION:=base
  CATEGORY:=Base system
  TITLE:=Keep dnsmasq authoritative and DNS addons disabled by default
  DEPENDS:=+dnsmasq
endef

define Package/dns-guard/description
 Prevents smartdns / mosdns / AdGuard Home from taking over port 53
 or rewriting dnsmasq config on first boot. Services stay installed
 but disabled; user can enable manually later.
endef

define Build/Compile
endef

define Package/dns-guard/install
	$(INSTALL_DIR) $(1)/etc/uci-defaults
	$(INSTALL_BIN) ./files/etc/uci-defaults/99-dns-guard $(1)/etc/uci-defaults/99-dns-guard
endef

$(eval $(call BuildPackage,dns-guard))
