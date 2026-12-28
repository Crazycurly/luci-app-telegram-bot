#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
test -f dist/SHA256SUMS
tmp=$(mktemp -d)
image="telegram-openwrt-test:$$"
deps="telegram-deps-$$"
cleanup() {
    docker rm -fv "$deps" >/dev/null 2>&1 || true
    docker image rm "$image-ready" "$image" >/dev/null 2>&1 || true
    rm -rf "$tmp"
}
trap cleanup EXIT
rootfs=openwrt-25.12.7-x86-64-rootfs.tar.gz
curl -fsSL --retry 3 "https://downloads.openwrt.org/releases/25.12.7/targets/x86/64/$rootfs" -o "$tmp/$rootfs"
python3 - "$tmp/$rootfs" <<'PY'
import hashlib, sys
from pathlib import Path
if hashlib.sha256(Path(sys.argv[1]).read_bytes()).hexdigest() != 'abfb7f4c6d9bd0be7da610ae4eff3918a64c8c4373e9128d653adc27535e8651':
    sys.exit('Root filesystem checksum mismatch')
PY
docker import --platform linux/amd64 "$tmp/$rootfs" "$image" >/dev/null
# Let apk verify the signed OpenWrt repository index during dependency installation.
docker create --platform linux/amd64 --name "$deps" "$image" sh -ec 'apk update >/dev/null && apk add curl iputils-arping' >/dev/null
docker start -a "$deps"
test "$(docker inspect -f '{{.State.ExitCode}}' "$deps")" = 0
docker commit "$deps" "$image-ready" >/dev/null
docker run --platform linux/amd64 --rm --network none -v "$PWD:/src:ro" \
    -e TELEGRAM_OFFLINE_TEST=1 "$image-ready" sh -ec '
	cd /src/dist
	sha256sum -c SHA256SUMS
	pkg=$(awk "NR==1 {print \$2}" SHA256SUMS)
	mkdir -p /var/run/ubus /tmp/run /tmp/lock
	ubusd &
	sleep 1
	logd >/tmp/logd.log 2>&1 &
	apk add --no-network --allow-untrusted "./$pkg"
	rpcd -s /var/run/ubus/ubus.sock >/tmp/rpcd.log 2>&1 &
	sleep 1
	ucode /src/tests/unit.uc
	sh /src/tests/locales.sh
	sh /src/tests/integration.sh
	apk add --no-network --allow-untrusted "./$pkg"
	test -f /etc/telegram-bot/known.json
	test "$(uci get telegram_bot.main.enabled)" = 1
	apk del --no-network luci-app-telegram-bot
	test ! -f /usr/share/telegram-bot/service.uc
	echo "PASS package installation, settings retention and removal"
	'
