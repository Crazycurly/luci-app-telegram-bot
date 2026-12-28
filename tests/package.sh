#!/bin/sh
set -eu
[ -f /.dockerenv ] && [ "$TELEGRAM_OFFLINE_TEST" = 1 ] && [ ! -e /sys/class/net/eth0 ] || exit 2
cd /artifacts
sha256sum -c SHA256SUMS
pkg=$(awk 'NR==1 {print $2}' SHA256SUMS)
key=/etc/apk/keys/telegram-bot.pem
app=/usr/share/telegram-bot
mkdir -p /var/run/ubus /tmp/run /tmp/lock /tmp/fixture
ubusd &
sleep 1
logd >/tmp/logd.log 2>&1 &
cp "$pkg" /tmp/upload.apk

# Stock LuCI should reject the candidate before any new key is trusted.
if apk verify /tmp/upload.apk >/tmp/verify 2>&1; then exit 1; fi
grep -qi untrusted /tmp/verify
echo different >"$key"
if sh install.sh --trust-only 2>/dev/null; then exit 1; fi
grep -qx different "$key"
rm "$key"
sh install.sh --trust-only
cmp "$key" telegram-bot.pem
apk verify /tmp/upload.apk
cp "$pkg" /tmp/changed.apk
head -c 4096 "$pkg" >/tmp/changed.apk
if apk verify /tmp/changed.apk >/dev/null 2>&1; then exit 1; fi
echo "PASS stock rejection, conflicting key, trusted signature and damaged package rejection"

# Exercise the real LuCI wrapper and check the JSON result, not its shell exit code.
/usr/libexec/package-manager-call install /tmp/upload.apk >/tmp/luci-result
if [ "$(jsonfilter -i /tmp/luci-result -e '@.code')" != 0 ]; then cat /tmp/luci-result; exit 1; fi
apk info -e luci-app-telegram-bot
cmp install.sh "$app/install.sh"
cmp telegram-bot.pem "$app/keys/telegram-bot.pem"
rm "$key"
sh /src/root/etc/uci-defaults/91-telegram-bot-key
cmp "$key" telegram-bot.pem
echo "PASS LuCI upload and automatic key registration"
rpcd -s /var/run/ubus/ubus.sock >/tmp/rpcd.log 2>&1 &
sleep 1
ucode /src/tests/unit.uc
sh /src/tests/locales.sh
sh /src/tests/integration.sh
sh /src/tests/updates.sh
apk del --no-network luci-app-telegram-bot
test ! -f "$app/service.uc"
echo "PASS package installation, settings retention and removal"
