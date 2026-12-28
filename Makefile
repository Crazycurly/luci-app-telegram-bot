include $(TOPDIR)/rules.mk

PKG_NAME:=luci-app-telegram-bot
PKG_VERSION:=1.1.0
PKG_RELEASE:=1

LUCI_TITLE:=Telegram notifications for an OpenWrt gateway
LUCI_URL:=https://github.com/Crazycurly/luci-app-telegram-bot
LUCI_MAINTAINER:=luci-app-telegram-bot contributors
LUCI_DEPENDS:=+luci-base +rpcd-mod-ucode +ucode +ucode-mod-fs +ucode-mod-uci +ucode-mod-ubus +ucode-mod-uloop +curl +ca-bundle +logd +iputils-arping
LUCI_PKGARCH:=all

# Ship the catalogs in the application APK. Never generate a second owner.
override LUCI_LANGUAGES:=
define Package/$(PKG_NAME)/conffiles
/etc/config/telegram_bot
/etc/telegram-bot/
endef

define Package/$(PKG_NAME)/postrm
#!/bin/sh
[ -z "$${IPKG_INSTROOT}" ] || exit 0
rm -f /tmp/luci-indexcache.*
/etc/init.d/rpcd reload 2>/dev/null || true
exit 0
endef

define Build/Prepare/luci-app-telegram-bot
	$(INSTALL_DIR) $(PKG_BUILD_DIR)/root/usr/lib/lua/luci/i18n
	$(INSTALL_DIR) $(PKG_BUILD_DIR)/root/usr/share/telegram-bot/locales
	printf '%s\n' '$(PKG_VERSION)-r$(PKG_RELEASE)' > $(PKG_BUILD_DIR)/root/usr/share/telegram-bot/version
	python3 ./scripts/installer.py $(PKG_BUILD_DIR)/root/usr/share/telegram-bot/install.sh
	python3 ./scripts/catalogs.py $(PKG_BUILD_DIR)/root
endef

include $(TOPDIR)/feeds/luci/luci.mk

# call BuildPackage - OpenWrt buildroot signature
