#!/bin/sh
set -eu
[ -f /.dockerenv ] && [ "$TELEGRAM_OFFLINE_TEST" = 1 ] || exit 2
test ! -e /usr/lib/lua/luci/i18n/telegram-bot.zh-tw.lmo
test ! -e /etc/uci-defaults/90-luci-telegram-i18n
! uci -q get luci.languages.zh_tw >/dev/null
test "$(uci get luci.main.lang)" = auto
view=/www/luci-static/resources/view/telegram-bot/dashboard.js
grep -q '外掛介面語言' "$view"
grep -q 'Telegram 推播' "$view"
cd /usr/share/telegram-bot/locales
cp index.json /tmp/registry
trap 'cp /tmp/registry index.json; rm -f xx.json' EXIT
ucode -e '
	let core=require("luci.core"), d=require("telegram.storage"), m=require("telegram.messages");
	if (core.load_catalog("zh-tw","/usr/lib/lua/luci/i18n")) {
		core.change_catalog("zh-tw");
		for (let word in ["Status","Network","Settings","Log","Telegram Notifications"])
			if ((core.translate(word) ?? word)!=word) die("global translation "+word);
	}
	for (let lang in ["zh-TW","en"]) {
		let body=m.format(m.catalog(lang),{kind:"test"},"Lab",1);
		if (index(body,lang=="en"?"Test notification":"測試通知")<0) die("coupled locale");
	}
	let a=d.read("index.json",[]);
	push(a,{code:"xx",name:"Test"});
	d.save("index.json",a);
	d.save("xx.json",{test:"[{router}] Fixture",timestamp:m.catalog("en").en.timestamp});
	if (length(d.languages())!=3 || index(m.format(m.catalog("xx"),{kind:"test"},"Lab",1),"[Lab] Fixture")<0)
		die("third locale");
	if (index(m.format(m.catalog("xx"),{kind:"boot"},"Lab",1),"Router started")<0)
		die("missing event translation");'
echo 'PASS private dashboard translations, unmodified LuCI language, independent alerts and temporary third locale'
