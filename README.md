# luci-app-telegram-bot

**English** | [繁體中文](README.zh-TW.md)

Send router alerts to **one Telegram private chat or group** from an OpenWrt 25.12 main router. The service uses outbound HTTPS and runs after the browser closes. It has no command handler, webhook or remote administration feature.

One APK includes English and Traditional Chinese. LuCI follows its own language setting. **Alert language** defaults to English and controls every Telegram message independently.

![Settings in LuCI](docs/images/en-settings.png)

## Install

Use an OpenWrt 25.12 router with LuCI, local DHCP and direct access to the LAN. The package is architecture independent. Validation uses OpenWrt 25.12.7 x86-64. Other firmware branches and secondary routers are outside the supported configuration.

Build locally using [the development instructions](docs/development.md), or obtain the APK and `SHA256SUMS` from a trusted build. Copy both to `/tmp` on the router. Verify the checksum against your trusted source. SDK builds use a local signing key. Use `--allow-untrusted` only for the specific local APK you verified.

```sh
cd /tmp
sha256sum -c SHA256SUMS &&
apk update &&
apk add curl ca-bundle iputils-arping ucode-mod-uloop &&
apk add --no-network --allow-untrusted ./luci-app-telegram-bot-1.0.0-r1.apk
```

Refresh LuCI and open **Services → Telegram Notifications**. The service starts disabled. The bundled translation covers this application. Install `luci-i18n-base-zh-tw` for the rest of LuCI if needed.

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

Use the same installation procedure for an updated APK, adjusting its filename. For removal, clear the token first, then run `apk del luci-app-telegram-bot`. Private data in `/etc/telegram-bot/` can remain after removal. Review it before disposing of the router.

[Build, test and add a language](docs/development.md) · [Acceptance checklist](docs/acceptance.md)

The event selection was informed by [wechatpush](https://github.com/tty228/luci-app-wechatpush) and [pushbot](https://github.com/zzsj0928/luci-app-pushbot).
