# Development

[English](../README.md) · [繁體中文](../README.zh-TW.md) · [Acceptance](acceptance.md)

## Build and verify

Use Docker with Linux amd64 support, Bash, curl, Python 3, Node.js and GNU gettext. Start Docker and run from the repository root.

```sh
python3 scripts/check.py
bash scripts/build.sh
bash tests/run.sh
```

The build script creates a disposable [OpenWrt SDK](https://github.com/openwrt/docker) container pinned to x86-64 25.12.7. It imports the SDK's matching base, packages and LuCI feed commits, builds host tools including `po2lmo`, then packages the scripts and assets as one `noarch` APK. The runtime dependencies remain in the router's feeds. A locally generated signing key is not a distribution trust anchor. The workflow runs on pull requests and manual dispatch and uploads `dist/` with the APK, SHA-256 file and test output. It does not publish releases.

`tests/run.sh` verifies the OpenWrt root filesystem checksum and installs dependencies with apk. It runs the application in a fresh container with networking disabled. Only inside that disposable filesystem, the integration harness substitutes a LAN ubus object, arping and curl. Never run the inner test scripts directly on a router. The test bot and all network addresses are fixtures.

## Runtime

| Path | Responsibility |
| --- | --- |
| [dashboard.js](../htdocs/luci-static/resources/view/telegram-bot/dashboard.js) | Native LuCI view and translations, save and test actions, inventory and log rendering |
| [luci.telegram_bot](../root/usr/share/rpcd/ucode/luci.telegram_bot) | Allowlisted RPC operations with separate read and write access |
| [service.uc](../root/usr/share/telegram-bot/service.uc) | procd-supervised uloop daemon, log snapshots, DHCP and interface events, observation and scheduling |
| [engine.uc](../root/usr/share/ucode/telegram/engine.uc) | Deterministic event transitions and log parsing |
| [devices.uc](../root/usr/share/ucode/telegram/devices.uc) | Local DHCP leases, neighbor evidence, hostapd and bounded ARP checks |
| [storage.uc](../root/usr/share/ucode/telegram/storage.uc) | UCI validation, restricted secret, persistent inventory, atomic writes and RAM event log |
| [messages.uc](../root/usr/share/ucode/telegram/messages.uc) | Locale selection, named parameters and whole-message fallback |
| [transport.uc](../root/usr/share/ucode/telegram/transport.uc) | Fixed HTTPS endpoints, timeouts, Telegram result classification and rate limits |

The daemon polls up to 128 recent log records every two seconds, ignores history on startup, and limits failure counters to 256 service and IP combinations. Eight ARP jobs may run concurrently. Unknown probe results preserve the previous transition state. Changing a source establishes a new IP baseline. Sending happens in short-lived tasks, limited to four at a time. The only queue is for pending device checks. No failed message is queued or retried.

The UI stores settings using `save` and `set_tracking`. A test uses saved settings only. To troubleshoot without exposing credentials use `ubus call luci.telegram_bot status` and `ubus call luci.telegram_bot logs`. Log records contain operational metadata such as a source IP or MAC. Protect them when sharing diagnostics.

## Add another language

1. Keep code, comments, event IDs and source strings in English. Register the language's canonical tag and native name in [locales/index.json](../locales/index.json). For example a future Japanese translation could use `ja`, `日本語`, `po` and `lmo` both set to `ja`, and `readme` set to `README.ja.md`.
2. Copy [en.json](../locales/en.json) to `locales/<tag>.json`. Translate complete sentences, including the singular and other initial count variants. Keep the exact named parameters. Reorder the components of `timestamp` if needed. Values such as aliases are inserted literally. Missing or malformed templates fall back to the whole English message. The loader offers only registered, installed resources.
3. For a translated UI, add `po/<LuCI locale>/telegram-bot.po` with the correct gettext plural header. The directory for Traditional Chinese is `zh_Hant` and the LuCI alias is `zh-tw`. The SDK compiles and embeds the catalog. It registers the language only if absent and leaves the user's selection intact. Check LuCI support separately for any new alias.
4. Copy the English README, translate it, and link every registered README to the others. Keep code blocks and configuration keys in sync.
5. When adding a UI string, use a literal `_('Full sentence')`, update the POT and every PO, and run `python3 scripts/check.py`. The checker compares JavaScript, menu and ACL strings, translation keys and parameters and README links. Rebuild and rerun the offline tests. Verify narrow layouts and all UI and notification language combinations.

A language that needs additional plural forms can use a count-neutral sentence in both initial count templates. The daemon's transition logic does not depend on translated strings.
