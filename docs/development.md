# Development

[English](../README.md) · [繁體中文](../README.zh-TW.md) · [Acceptance](acceptance.md)

## Build and verify

Use Docker with Linux amd64 support, Bash, curl, OpenSSL, Python 3, Node.js and GNU gettext. Start Docker and run from the repository root.

```sh
python3 scripts/check.py
bash scripts/test-build.sh
```

The test build uses a temporary key pair and a disposable copy of the package. Never distribute the resulting test packages. The [OpenWrt SDK](https://github.com/openwrt/docker) is pinned to x86-64 25.12.7. It imports matching feed commits, builds host tools, and packages the scripts and translations as one `noarch` APK.

## Signing and publishing

The [workflow](../.github/workflows/build.yml) checks pull requests and pushes to `main` and supports manual dispatch. Pull requests, other branches, forks and published versions run the temporary-key tests. To release, increment `PKG_VERSION` or `PKG_RELEASE` in [Makefile](../Makefile), update both README examples and push to upstream `main`. The tag is `v<PKG_VERSION>-r<PKG_RELEASE>`. The workflow rejects older versions and stale commits. It never replaces an existing public release.

The `apk-signing` GitHub environment only permits the `main` branch. Its `APK_SIGNING_KEY_B64` secret contains the Base64-encoded PEM of the dedicated P-256 private key. Keep an encrypted recovery copy outside the repository. Use a protected signing environment and limit who can modify workflows and push to `main`. Neither the SDK nor the testing container receives the signing key.

`scripts/build.sh` creates the unsigned input, installer, public key and checksum in `dist/`. The signing step receives the secret on standard input and uses a pinned Alpine image with no network, a read-only filesystem and RAM-backed temporary storage. The signer accepts the unsigned SDK input after checking the build digest, then verifies the resulting APK against the checked-in public key and recomputes `SHA256SUMS`. All router-side installations enforce normal apk verification.

`tests/run.sh` verifies the root filesystem digest, installs trusted dependencies and runs the signed package tests without networking. The tests exercise LuCI's package-manager wrapper, translation catalogs, RPC permissions, event handling, update verification and removal. Never run the inner test scripts on a live router. The container lacks procd, so its removal hook can log a missing service object.

The tested APK is uploaded directly without ZIP compression. A separate job with write permission publishes the tested APK, `SHA256SUMS`, `telegram-bot.pem`, `install.sh` and `test-report.txt`. It downloads each asset again for byte comparison. For release recovery, fix a failed build before retrying. Review any existing draft or published tag before re-running a failed publication.

## Trust and updates

The public key in [keys](../root/usr/share/telegram-bot/keys/telegram-bot.pem) is embedded into the same installer inside and outside the APK. `--trust-only` registers it for LuCI uploads. The UCI defaults script also registers it when included in a firmware image. The project key is trusted system-wide by apk. The in-app updater additionally requires a signature from this specific key, validates the expected identity and permits only a newer, explicitly selected release. It takes no user-supplied URL and never sends bot credentials to GitHub.

For a fork, generate a separate key pair, change the upstream repository references, replace the public PEM and update both README checksums before enabling releases. A key change requires an authenticated migration for existing routers. The installer refuses to overwrite a different key. If the key is compromised, stop signing, revoke the environment secret, remove trust in the old key on affected systems and verify the replacement out of band.

## Runtime

| Path | Responsibility |
| --- | --- |
| [dashboard.js](../htdocs/luci-static/resources/view/telegram-bot/dashboard.js) | Native LuCI view and translations, save and test actions, inventory and log rendering |
| [luci.telegram_bot](../root/usr/share/rpcd/ucode/luci.telegram_bot) | Allowlisted RPC operations with separate read and write access |
| [service.uc](../root/usr/share/telegram-bot/service.uc) | procd-supervised uloop daemon, log snapshots, DHCP and interface events, observation and scheduling |
| [engine.uc](../root/usr/share/ucode/telegram/engine.uc) | Deterministic event transitions and log parsing |
| [devices.uc](../root/usr/share/ucode/telegram/devices.uc) | Local DHCP leases, neighbor evidence, hostapd bounded ARP checks and the shared LuCI and report inventory |
| [storage.uc](../root/usr/share/ucode/telegram/storage.uc) | UCI validation, restricted secret, persistent inventory, atomic writes and RAM event log |
| [messages.uc](../root/usr/share/ucode/telegram/messages.uc) | Locale selection, named parameters, whole-message fallback and pagination at device boundaries |
| [transport.uc](../root/usr/share/ucode/telegram/transport.uc) | Fixed HTTPS endpoints, timeouts, Telegram result classification and rate limits |

Device tracking defaults to on for every known or newly observed MAC. Discovery does not create a UCI section for each device. A saved `track=0` disables tracking for that device even without an alias. The global `tracking` switch gates status alerts and active checks without changing individual choices.

Daily reports merge known, observed and configured MAC addresses. Both report paths use the same inventory and formatter. The delivery worker sends numbered pages sequentially, stopping at the first failure or unconfirmed response. A manual report updates its progress in RAM without touching the schedule.

The daemon polls up to 128 recent log records every two seconds, ignores history on startup, and limits failure counters to 256 service and IP combinations. Eight ARP jobs may run concurrently. Unknown probe results preserve the previous transition state. Changing a source establishes a new IP baseline. Sending happens in short-lived tasks, limited to four at a time. The only queue is for pending device checks. No failed message is queued or retried.

The UI stores settings using `save` and `set_tracking`. A test uses saved settings only. The `test` method accepts a fixed sample ID from [samples.uc](../root/usr/share/ucode/telegram/samples.uc) or defaults to the connection test. Each request uses the normal message formatter and delivery path. The separate write-only `send_report` method uses [report.uc](../root/usr/share/ucode/telegram/report.uc) for a current report. It never updates the daily marker. Passing `daily` to the test method sends a marked example. The live `report` ID is rejected by the test method. Keep the dashboard examples and [test fixtures](../tests/samples.uc) in sync. To troubleshoot without exposing credentials use `ubus call luci.telegram_bot status` and `ubus call luci.telegram_bot logs`. Log records contain operational metadata such as a source IP or MAC. Protect them when sharing diagnostics.

## Add another language

1. Keep code, comments, event IDs and source strings in English. Register the language's canonical tag and native name in [locales/index.json](../locales/index.json). For example a future Japanese translation could use `ja`, `日本語`, `po` set to `ja`, and `readme` set to `README.ja.md`.
2. Copy [en.json](../locales/en.json) to `locales/<tag>.json`. Translate complete sentences, including the singular and other initial count variants. Keep the exact named parameters. Reorder the components of `timestamp` if needed. Values such as aliases are inserted literally. Missing or malformed templates fall back to the whole English message. The loader offers only registered, installed resources.
3. For a translated UI, add `po/<LuCI locale>/telegram-bot.po` with the correct gettext plural header. The directory for Traditional Chinese is `zh_Hant`. During the SDK build, `scripts/catalogs.py` embeds the dictionaries in the dashboard module. Keep all UI strings local to the view. Installing a global LMO file or registering a LuCI language would affect unrelated pages. The app language override is browser-local and independent of the notification locale.
4. Copy the English README, translate it, and link every registered README to the others. Keep installation commands and configuration keys in sync. Capture all five LuCI tabs with sample data and the same desktop viewport in each language. Save the full panels as `docs/images/<tag>-<tab>.png`. Check that the language selector, row actions and bottom buttons fit. The documentation check compares screenshot widths and verifies the installer tag against the Makefile.
5. When adding a UI string, use a literal `tr('Full sentence')`, update the POT and every PO, and run `python3 scripts/check.py`. The checker compares JavaScript, menu and ACL strings, translation keys and parameters and README links. Rebuild and rerun the offline tests. Verify narrow layouts and all UI and notification language combinations.

A language that needs additional plural forms can use a count-neutral sentence in both initial count templates. The daemon's transition logic does not depend on translated strings.
