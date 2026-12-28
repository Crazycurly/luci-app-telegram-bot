#!/bin/sh
set -eu
[ -f /.dockerenv ] && [ "$TELEGRAM_OFFLINE_TEST" = 1 ] && [ ! -e /sys/class/net/eth0 ] || exit 2
cd /artifacts
app=/usr/share/telegram-bot
version=$(cat "$app/version")
pkg=luci-app-telegram-bot-$version.apk
test -s "$pkg"
cp /src/tests/release-http.sh /usr/bin/curl
chmod +x /usr/bin/curl
cp "$pkg" /tmp/fixture/payload
cp SHA256SUMS /tmp/fixture/
sha256sum /etc/config/telegram_bot /etc/telegram-bot/token /etc/telegram-bot/known.json >/tmp/retained
wait_for() {
	for n in 1 2 3 4 5 6 7 8; do
		if [ "$(ubus call luci.telegram_bot status | jsonfilter -e '@.update.state')" = "$1" ]; then return; fi
		sleep 1
	done
	ubus call luci.telegram_bot status
	exit 1
}
check() { ubus call luci.telegram_bot check_update | grep -q true; }
check
wait_for current
if sh install.sh --upgrade "$version" >/dev/null 2>&1; then exit 1; fi
echo "Invalid release" >/tmp/fixture/SHA256SUMS
check
wait_for error
ubus call luci.telegram_bot status | grep -q manifest
metadata() {
	printf '%s  luci-app-telegram-bot-%s.apk\n' "$(sha256sum /tmp/fixture/payload | cut -d' ' -f1)" "$1" > /tmp/fixture/SHA256SUMS
}
metadata 0.0.1-r1
if sh install.sh --upgrade 0.0.1-r1 >/dev/null 2>&1; then exit 1; fi
metadata 99.0.0-r1
check
wait_for available
ubus call luci.telegram_bot install_update '{"version":"99.0.0-r2"}' | grep -q changed
# A valid signed binary cannot be relabelled as a different version.
ubus call luci.telegram_bot install_update '{"version":"99.0.0-r1"}' | grep -q true
wait_for error
ubus call luci.telegram_bot status | grep -q verification
cp /tmp/changed.apk /tmp/fixture/payload
metadata 99.0.0-r1
if sh install.sh --upgrade 99.0.0-r1 >/dev/null 2>&1; then exit 1; fi
sha256sum -c /tmp/retained >/dev/null
echo 'PASS update checks, invalid metadata, downgrade, stale selection and invalid payload rejection'
