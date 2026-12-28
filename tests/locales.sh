#!/bin/sh
set -eu
[ -f /.dockerenv ] && [ "$TELEGRAM_OFFLINE_TEST" = 1 ] || exit 2
[ "$(uci get luci.languages.zh_tw)" = 繁體中文 ]
cd /usr/share/telegram-bot/locales
cp index.json /tmp/registry
trap 'cp /tmp/registry index.json; rm -f xx.json' EXIT
ucode -e '
	let core=require("luci.core"), d=require("telegram.storage"), m=require("telegram.messages");
	for (let ui in ["zh-tw","en"]) {
		if (ui=="zh-tw") {
			core.load_catalog(ui,"/usr/lib/lua/luci/i18n");
			core.change_catalog(ui);
			if (core.translate("Telegram Notifications")!="Telegram 推播") die("LuCI catalog");
		} else core.change_catalog(ui);
		for (let lang in ["zh-TW","en"]) {
			let body=m.format(m.catalog(lang),{kind:"test"},"Lab",1);
			if (index(body,lang=="en"?"Test notification":"測試通知")<0) die("coupled locale");
		}
	}
	let a=d.read("index.json",[]);
	push(a,{code:"xx",name:"Test"});
	d.save("index.json",a);
	d.save("xx.json",{test:"[{router}] Fixture",timestamp:m.catalog("en").en.timestamp});
	if (length(d.languages())!=3 || index(m.format(m.catalog("xx"),{kind:"test"},"Lab",1),"[Lab] Fixture")<0)
		die("third locale");
	if (index(m.format(m.catalog("xx"),{kind:"boot"},"Lab",1),"Router started")<0)
		die("missing event translation");'
echo 'PASS installed Traditional Chinese catalog, independent alerts and temporary third locale'
