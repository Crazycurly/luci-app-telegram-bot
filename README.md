# luci-app-telegram-bot

**English** | [繁體中文](README.zh-TW.md)

Send router alerts to **one Telegram private chat or group** from an OpenWrt 25.12 main router. The service uses outbound HTTPS and runs after the browser closes. It has no command handler, webhook or remote administration feature.

One APK includes English and Traditional Chinese. LuCI follows its own language setting. **Alert language** defaults to English and controls every Telegram message independently.

![Settings in LuCI](docs/images/en-settings.png)

## Install

Use an OpenWrt 25.12 router with LuCI, local DHCP and direct access to the LAN. The package is architecture independent. Validation uses OpenWrt 25.12.7 x86-64. Other firmware branches and secondary routers are outside the supported configuration.

### First installation

[Latest signed APK and installer](https://github.com/Crazycurly/luci-app-telegram-bot/releases/latest)

Run this on the router as root. The command checks the installer checksum. The installer gets dependencies through OpenWrt, verifies the latest APK against the embedded project key, registers that key and runs the standard package manager. This also upgrades the unsigned 1.0.0 build.

```sh
cd /tmp &&
wget -O telegram-install.sh https://github.com/Crazycurly/luci-app-telegram-bot/releases/download/v1.1.0-r1/install.sh &&
echo "0174294082825fc3a2d0477127ee13e2069ced569322146bc672b882a6c65eab  telegram-install.sh" | sha256sum -c - &&
sh telegram-install.sh
```

**Trust scope.** The key at `/etc/apk/keys/telegram-bot.pem` is trusted system-wide by apk, including for other packages signed by the same key. Review the [installer template](scripts/installer.sh.in) and [public key](root/usr/share/telegram-bot/keys/telegram-bot.pem) before granting that trust. The installer stops on a key conflict. The SHA-256 of the public key file is `08ac1ff01738eed3586c61a898eda2a112f026e6d972f412f73486e8ef296999`.

To install manually instead, use `sh telegram-install.sh --trust-only` for the last line above. Refresh LuCI's package lists. Choose **System → Software → Upload Package** and select the signed `.apk` from Releases or the release workflow. Only the APK goes in the upload dialog. A ZIP produces a format error. An unsigned APK or an unknown signing key produces a signature error.

### Updates

Open **Services → Telegram Notifications → Updates**. Click **Check for updates**, review the version and click **Install update**. The router contacts GitHub only on request. The updater checks the version, SHA-256, package identity and project signature. It rejects downgrades and stops if the release changes after the check. Settings and the known device list are preserved. Refresh LuCI after installation. Manual uploads remain available with the registered key.

Refresh LuCI after the first installation. The service starts disabled on a new router. The bundled translation covers this application. Install `luci-i18n-base-zh-tw` for the rest of LuCI if needed.

## Connect a chat

1. Create a dedicated bot through [@BotFather](https://t.me/BotFather) using `/newbot`. Save its token privately. Start the bot in a private chat, or add it to a group with permission to post and send a command addressed to it.
2. Find the numeric `message.chat.id` from a recent update with the [official Bot API](https://core.telegram.org/bots/api#getupdates). See [one-time lookup](docs/chat-id.md). A group ID can be negative. Use the chat ID, not a username or the sender's ID.
3. In **Settings**, enter the token and one Chat ID. Choose **Alert language**, leave monitoring off, select **Save & Apply**, then **Send test message**. The result shows whether Telegram accepted it. Testing does not create the device list.
4. In **Alerts**, review the LAN, address sources, event switches and router time. Enable notifications in **Settings** and save. The first successful scan records known devices and sends a single summary, even for an empty list.
5. In **Devices**, choose a device, enter an optional alias such as `NAS`, select **Track** and save that row. Use **Refresh** to update the list. Untracking retains the known MAC address.

## Alerts

| Event | Default behavior |
| --- | --- |
| Router startup | Once per boot after a default route and plausible system time are available. Waits up to 120 seconds. Applying settings does not count as a boot. |
| IP address changes | IPv4 and IPv6 each support a local interface (`wan` and `wan6`), ipify, ifconfig.co or Off. Interface events and 30-second checks update local addresses. HTTPS lookups default to 300 seconds. A new source establishes a baseline. Failed lookups retain the last good value. |
| Successful sign-ins | Reports completed LuCI and Dropbear SSH logins with their source IP. |
| Repeated sign-in failures | Five failures within 300 seconds trigger one alert per service and source IP. A success or 300 quiet seconds resets the group. |
| New devices | After the initial summary, a new MAC triggers one alert. IP changes alone do not. Randomized MACs can look like new devices. |
| Device status changes | An initial observation sets the baseline. The first missed valid check triggers an offline alert immediately. Recovery triggers one online alert. Checks default to every 30 seconds. |
| Daily report | At 08:00 router time, sends uptime, selected IP addresses, visible clients and tracked counts. Missed reports are skipped. |

For example, an English alert for a tracked device looks like this.

```text
Gateway · 2026-12-28 08:15:00
NAS is offline.
192.0.2.2 · 02:00:00:00:00:02
```

## Privacy and delivery

- Every group member can see device names, MACs, addresses and login sources. Use a trusted chat and HTTPS for LuCI. Optional external IP services see the router's public IP. They receive no bot token.
- **No retry or replay.** A timeout means delivery is unconfirmed. Failed events are logged locally. After recovery only new events are attempted. Rate limits and bursts beyond four concurrent sends can drop alerts.
- General settings and aliases live in `/etc/config/telegram_bot`. The token is a separate root-only file at `/etc/telegram-bot/token`. The settings page exposes only whether it exists. Leave the field blank to retain it. Disable monitoring and explicitly remove the saved token to clear it.
- Known devices and the last report date persist in `/etc/telegram-bot/`. Protect configuration backups. The latest 100 event records live in RAM under `/var/run/telegram-bot/` and disappear on reboot.

## Troubleshooting and removal

| Symptom | What to check |
| --- | --- |
| Test fails | Open **Log**. Check the chat ID, bot membership, token, router clock, certificate bundle, DNS and access to `api.telegram.org`. Save changes before testing. |
| Device unavailable | Confirm the logical LAN name and local DHCP leases. Active checks require a directly reachable IPv4 address. Wi-Fi association can also confirm presence. Sleeping devices may miss checks. A failed data source is reported as unavailable. |
| Missing IP or login alert | Select the correct logical interface or external source. Check `logread` for standard LuCI or Dropbear messages. Unsupported formats and very large log bursts may be missed. |
| Service stopped | Check `/etc/init.d/telegram_bot status` and `logread`. Check the enable switch and saved credentials. |

For removal, clear the token first, then run `apk del luci-app-telegram-bot`. Private data in `/etc/telegram-bot/` can remain after removal. Review it before disposing of the router. To revoke trust, verify that no other software needs the key, then remove `/etc/apk/keys/telegram-bot.pem` after uninstalling.

[Build, test and add a language](docs/development.md) · [Acceptance checklist](docs/acceptance.md)

The event selection was informed by [wechatpush](https://github.com/tty228/luci-app-wechatpush) and [pushbot](https://github.com/zzsj0928/luci-app-pushbot).
