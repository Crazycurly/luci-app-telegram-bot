#!/usr/bin/env bash
# Read a single base64-encoded signing key on stdin. It never enters the build tree.
set -euo pipefail
cd "$1"
read -r digest pkg <SHA256SUMS
[[ "$pkg" =~ ^luci-app-telegram-bot-[0-9]+\.[0-9]+\.[0-9]+-r[0-9]+\.apk$ ]]
test -f telegram-bot.pem
signer=alpine:3.23@sha256:469c9ea410b9215eaee7976ba6c0639039b444be8e5d638f7abbada189971eb2
# The unsigned SDK input is ours. Check its digest before signing. Validate the
# result against the project key alone, including when adbsign returns zero.
docker run --rm --platform linux/amd64 --network none --read-only --cap-drop ALL \
    -i -v "$PWD:/pkg:ro" "$signer" sh -ec '
    umask 077
    cd /dev/shm
    mkdir keys
    cp /pkg/telegram-bot.pem keys/
    cp "/pkg/$1" package.apk
    printf "%s  package.apk\n" "$2" | sha256sum -c - >&2
    base64 -d > key.pem
    apk adbsign --allow-untrusted --sign-key key.pem package.apk >&2
    apk verify --keys-dir /dev/shm/keys package.apk >&2
    cat package.apk
' sign "$pkg" "$digest" >"$pkg.signed"
mv "$pkg.signed" "$pkg"
if command -v sha256sum >/dev/null; then
    sha256sum "$pkg" >SHA256SUMS
else
    shasum -a 256 "$pkg" >SHA256SUMS
fi
cat SHA256SUMS
