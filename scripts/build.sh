#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
sdk=ghcr.io/openwrt/sdk:x86-64-25.12.7@sha256:e9dd08a9585f69e2082ee819ec595677e6763f97a0465312ddb5c356bd04ed98
container=$(docker create --platform linux/amd64 -v "$PWD:/src:ro" --entrypoint /bin/bash "$sdk" /src/scripts/sdk-build.sh)
trap 'docker rm -fv "$container" >/dev/null' EXIT
docker start -a "$container"
test "$(docker inspect -f '{{.State.ExitCode}}' "$container")" = 0
mkdir -p dist
docker cp "$container:/tmp/dist/." dist/
cp root/usr/share/telegram-bot/keys/telegram-bot.pem dist/
python3 scripts/installer.py dist/install.sh
