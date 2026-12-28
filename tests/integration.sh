#!/bin/sh
set -eu
[ -f /.dockerenv ] && [ "$TELEGRAM_OFFLINE_TEST" = 1 ] && [ ! -e /sys/class/net/eth0 ] || exit 2
app=/usr/share/telegram-bot
run=/var/run/telegram-bot
cp /src/tests/http.sh /usr/bin/curl
cp /src/tests/arp.sh /usr/bin/arping
chmod 755 /usr/bin/curl /usr/bin/arping
echo ok >/tmp/mode
echo 192.0.2.8 >/tmp/wan
echo 2001:db8::8 >/tmp/external6
echo 198.51.100.8 >/tmp/external4
: >/tmp/attempts
ucode /src/tests/network.uc &
network=$!
sleep 1
trap 'kill "$network" 2>/dev/null || true' EXIT

# Exercise rpcd's installed ACL, including denial of every write method.
uci add rpcd login >/dev/null
uci set rpcd.@login[-1].username=tg_reader
uci set rpcd.@login[-1].password='$p$root'
uci add_list rpcd.@login[-1].read=luci-app-telegram-bot
uci commit rpcd
ucode -e '
	let bus=require("ubus").connect(), login=bus.call("session","login",{username:"tg_reader",password:""});
	if (!login?.ubus_rpc_session) die("read-only login");
	for (let method in ["settings","status","devices","logs","save","test","send_report","set_tracking","check_update","install_update"]) {
		let access=bus.call("session","access",{
			ubus_rpc_session:login.ubus_rpc_session, scope:"ubus", object:"luci.telegram_bot", function:method
		});
		let allowed=index(["settings","status","devices","logs"],method)>=0;
		if (access?.access !== allowed) die("access "+method);
	}'
echo 'PASS read-only RPC session can query but cannot save, track or send'

expect() {
	count=$(grep -cF "$2" /tmp/attempts || true)
	if [ "$count" != "$1" ]; then
		echo "FAIL: expected $1 occurrences of $2, received $count"
		tail /tmp/attempts
		cat /tmp/service.log
		exit 1
	fi
}
start() {
	ucode -g 1000 "$app/service.uc" "$@" >>/tmp/service.log 2>&1 &
	daemon=$!
	sleep 3
	kill -0 "$daemon"
}
stop() {
	kill "$daemon"
	wait "$daemon" 2>/dev/null || true
}
ucode -e '
	let b=require("ubus").connect(), d=require("telegram.storage").defaults;
	let s=b.call("luci.telegram_bot","settings",{});
	if (s.config.notification_locale!="en" || s.token_set || s.config.enabled!="0") die("bad defaults");
	d.chat_id="-100123456"; d.notification_locale="zh-TW";
	let r=b.call("luci.telegram_bot","save",{config:d,token:"123456789:placeholder_abcdef0123456789ABC",clear:false});
	if (!r?.ok) die("save failed");
	if (!b.call("luci.telegram_bot","test",{})?.ok) die("test failed");'
sleep 1
expect 1 '測試通知'
ucode /src/tests/samples.uc
echo '0 02:00:00:00:00:99 192.0.2.99 tablet *' >/tmp/dhcp.leases
ucode /src/tests/report.uc passive
ucode /src/tests/tracking.uc
: >/tmp/attempts
ucode -e 'let f=require("fs"); if (f.stat("/etc/telegram-bot").mode!=0700 || f.stat("/etc/telegram-bot/token").mode!=0600) die("credential permissions");'
ucode -e '
	let db=require("telegram.storage"), cfg=db.settings();
	cfg.enabled="1"; cfg.check_interval="5"; cfg.notification_locale="en";
	cfg.ipv6_source="ipify"; cfg.daily="0";
	if (!db.update(cfg,"",false).ok) die("update");
	if (!db.setDevice("02:00:00:00:00:02","NAS",true).ok) die("track");'
for i in $(seq 2 21); do
	printf '0 02:00:00:00:00:%02X 192.0.2.%d host%d *\n' "$i" "$i" "$i" >>/tmp/dhcp.leases
done
start boot
expect 1 'Router started'
expect 1 'Initial device list'
expect 0 'New device:'
echo 192.0.2.9 >/tmp/wan
ubus send network.interface '{}'
for i in 1 2 3 4 5 6; do logger -t 'dropbear[22]' "Bad password attempt for 'root' from 192.0.2.77:88"; done
logger -t 'dispatcher.uc' 'luci: accepted login on /admin for root from 192.0.2.9'
sleep 3
expect 1 'Repeated SSH'
expect 1 'Successful LuCI'
expect 1 'Interface IPv4 changed'
ucode -e 'let b=require("ubus").connect(),rows=b.call("luci.telegram_bot","devices",{}).devices;
	let cfg=require("telegram.storage").settings();
	if (length(filter(rows,r=>r.status=="online" && r.track))!=20) die("default tracked probe batches");
	if (length(keys(cfg.devices))!=2) die("implicit tracking wrote per-device settings");
	if (length(filter(rows,r=>!r.track && r.name=="tablet" && r.status=="unknown"))!=1)
		die("untracked tablet was probed");'
ucode /src/tests/report.uc active
touch /tmp/lan-down /tmp/nas-offline
ACTION=add MACADDR=02:00:00:00:00:33 IPADDR=192.0.2.51 sh /etc/hotplug.d/dhcp/95-telegram-bot
sleep 2
expect 0 'is offline'
rm /tmp/lan-down
echo timeout >/tmp/mode
ubus send telegram_bot.lease '{"mac":"02:00:00:00:00:02","ip":"192.0.2.2"}'
sleep 3
expect 1 'NAS is offline'
expect 1 'host3 is offline'
grep -q 'timeout' "$run/events"
echo ok >/tmp/mode
sleep 5
expect 1 'NAS is offline'
rm /tmp/nas-offline
ubus send telegram_bot.lease '{"mac":"02:00:00:00:00:02","ip":"192.0.2.2"}'
sleep 2
expect 1 'NAS is back online'
expect 1 'New device:'
expect 1 'host3 is back online'
ucode -e 'let b=require("ubus").connect(),rows=b.call("luci.telegram_bot","devices",{}).devices;
	if (length(filter(rows,r=>r.mac=="02:00:00:00:00:33" && r.track && r.status=="online"))!=1)
		die("new lease was not immediately tracked");'
stop
echo 2001:db8::9 >/tmp/external6
start boot
expect 1 'Router started'
expect 1 'Initial device list'
expect 1 'Public IPv6 changed'
expect 1 'NAS is back online'
expect 1 'host3 is back online'
ucode -e 'let b=require("ubus").connect(),rows=b.call("luci.telegram_bot","devices",{}).devices;
	if (length(filter(rows,r=>!r.track && r.name=="tablet"))!=1) die("opt-out after restart");
	if (length(filter(rows,r=>r.track))!=21) die("default tracking after restart");'
stop
echo slow >/tmp/mode
ubus call luci.telegram_bot test | grep -q true
ubus call luci.telegram_bot test '{"sample":"boot"}' | grep -q busy
ubus call luci.telegram_bot send_report | grep -q busy
sleep 1
for method in settings devices logs status; do ubus call luci.telegram_bot "$method"; done >/tmp/rpc-results
if grep -q placeholder_ /tmp/rpc-results /tmp/service.log "$run/events" /etc/config/telegram_bot || ps w | grep -q '[p]laceholder_'; then
	echo "FAIL: credential exposed"; exit 1
fi
sleep 3
test -z "$(find "$run" -name 'http-*')"
echo limit >/tmp/mode
ucode -e 'let t=require("telegram.transport"), d=require("telegram.storage"), cfg=d.settings();
	if (t.send(cfg,"limit").detail!="limited" || t.send(cfg,"limit").detail!="limited") die("rate limit");
	for (let i=0;i<110;i++) d.logEvent("test","sent","",i);
	if (length(d.read(d.run+"/events",[]))!=100) die("ring buffer");'
expect 1 '"limit"'
# Wait for the mock Telegram retry_after interval to expire.
sleep 2
# Keep the next test clear of the minute boundary.
if [ "$(date +%S)" -ge 54 ]; then sleep 7; fi
echo ok >/tmp/mode
ucode -e '
	let db=require("telegram.storage"), m=require("telegram.messages"), cfg=db.settings();
	cfg.daily_time=substr(m.timestamp(time()),11,5);
	cfg.daily="1";
	if (!db.update(cfg,"",false)?.ok) die("daily setup");'
start
stop
start
stop
if ! grep -q 'Daily report' /tmp/attempts; then
    head -c 420 "$run/events"
fi
# One manual report with scheduling off, then one scheduled report across two starts.
expect 2 'Daily report'
ucode /src/tests/report.uc scheduled
ucode /src/tests/multipart.uc

# Mimic a reboot with only persistent inventory and the saved overrides.
: >/tmp/dhcp.leases
: >/tmp/attempts
rm -f "$run/state" "$run/heartbeat"
uci set telegram_bot.main.daily=0
uci commit telegram_bot
sha256sum /etc/config/telegram_bot /etc/telegram-bot/known.json >/tmp/tracking-hashes
start
# The last batch can finish just after the third tick. Wait for the
# observations to reach the RPC snapshot before asserting their values.
ucode -e 'let bus=require("ubus").connect(),rows;
	for (let n=0;n<60;n++) {
		rows=bus.call("luci.telegram_bot","devices",{}).devices;
		if (length(filter(rows,r=>r.track && r.checked))==21) break;
		sleep(100);
	}
	if (length(filter(rows,r=>r.track && r.status=="online"))!=21) die("historical hosts not monitored: "+sprintf("%J",rows));
	if (length(filter(rows,r=>!r.track && r.name=="tablet"))!=1) die("missing persistent opt-out");'
stop
sha256sum -c /tmp/tracking-hashes >/dev/null
test ! -s /tmp/attempts

# The global status switch must still prevent active checks.
uci set telegram_bot.main.tracking=0
uci commit telegram_bot
start
ucode -e 'let rows=require("ubus").connect().call("luci.telegram_bot","devices",{}).devices;
	if (length(filter(rows,r=>r.track))!=21 || length(filter(rows,r=>r.status!="unknown")))
		die("global switch changed preferences or left probes enabled");'
stop
test ! -s /tmp/attempts
echo 'PASS tracking after cold start, no false initial alerts and preserved choices with global alerts off'
echo 'PASS offline daemon, rpcd, ubus, logd, device batches, IP changes, timeouts, no replay and bounded log'
