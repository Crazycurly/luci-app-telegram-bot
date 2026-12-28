include $(TOPDIR)/rules.mk

PKG_NAME:=luci-app-telegram-bot
PKG_VERSION:=1.2.0
PKG_RELEASE:=4

LUCI_TITLE:=Telegram notifications for an OpenWrt gateway
LUCI_URL:=https://github.com/Crazycurly/luci-app-telegram-bot
LUCI_MAINTAINER:=luci-app-telegram-bot contributors
LUCI_DEPENDS:=+luci-base +rpcd-mod-ucode +ucode +ucode-mod-fs +ucode-mod-uci +ucode-mod-ubus +ucode-mod-uloop +curl +ca-bundle +logd +iputils-arping
LUCI_PKGARCH:=all

# Only the dashboard may load the UI dictionary. No global LuCI catalogs.
override LUCI_LANGUAGES:=
define Package/$(PKG_NAME)/conffiles
/etc/config/telegram_bot
/etc/telegram-bot/
endef

# Older releases registered zh_tw even on English-only routers. Retire only
# that exact auto-detected entry when we are its sole catalog provider.
define Package/$(PKG_NAME)/preinst
#!/bin/sh
[ "$$PKG_UPGRADE" = 1 ] && [ -z "$$IPKG_INSTROOT" ] || exit 0
set -- /usr/lib/lua/luci/i18n/*.zh-tw.lmo
[ "$$#" = 1 ] && [ "$$1" = /usr/lib/lua/luci/i18n/telegram-bot.zh-tw.lmo ] || exit 0
[ "$$(uci -q get luci.main.lang)" = auto ] || exit 0
[ "$$(uci -q get luci.languages.zh_tw)" = '繁體中文' ] || exit 0
[ -z "$$(uci -q changes luci)" ] || exit 0
uci -q delete luci.languages.zh_tw && uci commit luci
exit 0
endef

define Package/$(PKG_NAME)/postrm
#!/bin/sh
[ -z "$${IPKG_INSTROOT}" ] || exit 0
rm -f /tmp/luci-indexcache.*
/etc/init.d/rpcd reload 2>/dev/null || true
exit 0
endef

define Build/Prepare/luci-app-telegram-bot
	$(INSTALL_DIR) $(PKG_BUILD_DIR)/root/usr/share/telegram-bot/locales
	printf '%s\n' '$(PKG_VERSION)-r$(PKG_RELEASE)' > $(PKG_BUILD_DIR)/root/usr/share/telegram-bot/version
	python3 ./scripts/installer.py $(PKG_BUILD_DIR)/root/usr/share/telegram-bot/install.sh
	python3 ./scripts/catalogs.py $(PKG_BUILD_DIR)/root
endef

include $(TOPDIR)/feeds/luci/luci.mk

# call BuildPackage - OpenWrt buildroot signature
