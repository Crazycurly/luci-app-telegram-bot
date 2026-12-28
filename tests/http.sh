#!/bin/sh
# Never open sockets. Keep only the payload, never the credential.
set -eu
read -r url
family=0
while [ "$#" -gt 0 ]; do
	case "$1" in
		-o) shift; reply="$1" ;;
		-4) family=4 ;;
		-6) family=6 ;;
		--data-binary) shift; body=$(echo "$1" | cut -c2-) ;;
	esac
	shift
done
if [ "$family" != 0 ]; then
	cat "/tmp/external$family" > "$reply" || exit 28
	exit 0
fi
case "$url" in
	'url = "https://api.telegram.org/bot'*'/sendMessage"') ;;
	*) exit 7 ;;
esac
printf '%s\n' "$(cat "$body")" >>/tmp/attempts
case "$(cat /tmp/mode)" in
	timeout) exit 28 ;;
	slow) sleep 3 ;;
	tls) exit 60 ;;
	limit) echo '{"ok":false,"error_code":429,"parameters":{"retry_after":1}}' >"$reply"; exit 0 ;;
esac
echo '{"ok":true}' >"$reply"
