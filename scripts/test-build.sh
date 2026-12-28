#!/usr/bin/env bash
# PRs and local builds sign with a throwaway key in a temporary copy.
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir "$work/source"
cp -R root htdocs locales po scripts Makefile "$work/source/"
umask 077
openssl ecparam -name prime256v1 -genkey -noout -out "$work/test-key.pem"
openssl ec -in "$work/test-key.pem" -pubout -out "$work/source/root/usr/share/telegram-bot/keys/telegram-bot.pem"
umask 022
bash "$work/source/scripts/build.sh"
openssl base64 -A -in "$work/test-key.pem" | bash scripts/sign.sh "$work/source/dist"
bash tests/run.sh "$work/source/dist"
