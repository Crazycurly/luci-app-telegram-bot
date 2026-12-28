#!/bin/sh
# Fixed Release fixtures for the offline test container.
set -eu
while [ "$#" -gt 1 ]; do
	if [ "$1" = -o ]; then shift; output=$1; fi
	shift
done
case "$1" in
	https://github.com/Crazycurly/luci-app-telegram-bot/releases/latest/download/SHA256SUMS)
		cp /tmp/fixture/SHA256SUMS "$output" ;;
	https://github.com/Crazycurly/luci-app-telegram-bot/releases/download/v*/luci-app-telegram-bot-*.apk)
		cp /tmp/fixture/payload "$output" ;;
	*) exit 22 ;;
esac
