#!/usr/bin/env bash
# Run inside a clean 25.12.7 SDK. The SDK identifies the matching feed commits.
set -euo pipefail
cd /builder
test -e /src/root/etc/config/telegram_bot
mkdir -p feeds
head -n 3 feeds.conf.default >feeds.conf
for feed in base packages luci; do
	repo=$feed
	if [[ "$feed" == base ]]; then repo=openwrt; fi
	commit=$(grep " $feed " feeds.conf | cut -d^ -f2)
	[[ "$commit" =~ ^[0-9a-f]{40}$ ]]
	echo "Fetching OpenWrt $repo $commit"
	mkdir -p "feeds/$feed"
	curl --fail --silent --show-error --location --retry 3 \
		"https://codeload.github.com/openwrt/$repo/tar.gz/$commit" |
		tar xz --strip-components=1 -C "feeds/$feed"
done

pkg=luci-app-telegram-bot
mkdir -p "package/$pkg"
cp -R /src/{root,htdocs,locales,po,scripts,Makefile} "package/$pkg/"
run() {
	echo "Running $*"
	"$@" >/tmp/step.log 2>&1 || { tail -60 /tmp/step.log; exit 1; }
}
run ./scripts/feeds update -i base packages luci
run ./scripts/feeds install luci-base curl iputils-arping logd ucode-mod-uloop
printf '\nCONFIG_PACKAGE_%s=m\n# CONFIG_LUCI_CSSTIDY is not set\n' "$pkg" >>.config
run make defconfig
run make -j3 package/feeds/luci/luci-base/host/compile V=s
# No target binaries are compiled. Runtime dependencies come from the router's feeds.
run make -j3 NO_DEPS=1 "package/$pkg/compile" V=s
mkdir /tmp/dist
cp bin/packages/*/*/"$pkg"-*.apk /tmp/dist/
cd /tmp/dist
sha256sum *.apk | tee SHA256SUMS
