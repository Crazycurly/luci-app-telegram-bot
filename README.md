<div align="center">

![OpenWrt sends a notification to Telegram](docs/images/overview.svg)

# Telegram Notifications for OpenWrt

**English** · [繁體中文](README.zh-TW.md)

[![Latest signed APK](https://img.shields.io/github/v/release/Crazycurly/luci-app-telegram-bot?label=APK&color=1685c9)](https://github.com/Crazycurly/luci-app-telegram-bot/releases/latest)
[![OpenWrt 25.12 build and tests](https://github.com/Crazycurly/luci-app-telegram-bot/actions/workflows/build.yml/badge.svg?branch=main)](https://github.com/Crazycurly/luci-app-telegram-bot/actions/workflows/build.yml)

Get a Telegram alert when a device goes offline, someone signs in or your WAN address changes.<br>
See every known device in one daily report.

**[Install](#install)** · [Setup](#connect-telegram) · [Alerts](#alerts) · [Reports](#daily-reports) · [Updates](#updates) · [Help](#troubleshooting)

</div>

![LuCI Devices showing two online devices, an offline phone and an untracked TV, with editable aliases and tracking switches](docs/images/en-devices.png)

`luci-app-telegram-bot` sends alerts from your router to **one private chat or group** over HTTPS. It keeps running when you close LuCI. It accepts no commands and requires no webhook or inbound port.

## Install

Use an **OpenWrt 25.12 main router** with LuCI, local DHCP and direct access to the LAN. The APK is architecture-independent (`noarch`). Automated tests run on OpenWrt 25.12.7 x86-64.

> [!IMPORTANT]
> The installer adds [the project public key](root/usr/share/telegram-bot/keys/telegram-bot.pem) to `/etc/apk/keys/telegram-bot.pem`. This lets apk trust **any package signed with this key** across the router. Review the [installer](scripts/installer.sh.in) first. It stops if a different key already exists at that path.

Connect to the router over SSH as root and run this block. It checks the installer, installs dependencies from OpenWrt and verifies the latest APK's checksum, identity and signature before installation. It also upgrades the unsigned 1.0.0 build.

```sh
cd /tmp &&
wget -O telegram-install.sh https://github.com/Crazycurly/luci-app-telegram-bot/releases/download/v1.2.0-r4/install.sh &&
echo "0174294082825fc3a2d0477127ee13e2069ced569322146bc672b882a6c65eab  telegram-install.sh" | sha256sum -c - &&
sh telegram-install.sh
```

Refresh LuCI and open **Services → Telegram Notifications**. Monitoring starts disabled on a fresh install.

<details>
<summary><strong>Manual installation through LuCI</strong> · Register the key and upload the APK</summary>

1. On first use, replace the last line of the block above with `sh telegram-install.sh --trust-only`. Run the whole modified block on the router.
2. Download the **`.apk`** file from [Releases](https://github.com/Crazycurly/luci-app-telegram-bot/releases/latest). A signed APK from the release workflow also works.
3. In **System → Software**, refresh the package lists. Choose **Upload Package** and select the APK. Refresh LuCI after installation.

The SHA-256 of the public key file is `08ac1ff01738eed3586c61a898eda2a112f026e6d972f412f73486e8ef296999`.

</details>

## Connect Telegram

1. **Create a bot.** Send `/newbot` to [@BotFather](https://t.me/BotFather). Keep the token private. Start a chat with your bot or invite it to a group, allow it to post and send `/start@YourBotName` there.
2. **[Find the Chat ID](docs/chat-id.md).** Use the numeric `message.chat.id` from the target chat. For groups, keep the minus sign and use the group’s ID instead of the sender’s.
3. **Send a test.** In **Settings**, enter the token and Chat ID and choose **Alert language**. Leave notifications disabled. Click **Save & Apply**, then **Send test message**. Confirm that the message arrives in the intended chat.
4. **Start monitoring.** In **Alerts**, check the LAN, address sources, rules and report time. In **Settings**, select **Enable notifications** and save. With discovery on, the first successful scan builds the device list and sends one summary, even if the list is empty.

<details>
<summary><strong>View Settings</strong> · Choose separate languages for the app and Telegram</summary>

![Settings with a hidden bot token, one example group ID and independent language controls](docs/images/en-settings.png)

Both English and Traditional Chinese ship in one APK. **App language** follows LuCI by default. An override applies only to this app in this browser and leaves the OpenWrt menus and other apps unchanged. **Alert language** defaults to English and applies to all Telegram messages.

</details>

## Alerts

Each of the seven rules has a **Send test** button. Save your settings first. Each click sends one example marked `[TEST]`, including for **Daily report**. Tests work with monitoring off and leave device records and schedules untouched.

| Rule | When you get a message |
| --- | --- |
| **Router startup** | Once per boot after the default route and clock are ready. The service waits up to 120 seconds. Saving settings does not trigger a boot alert. |
| **IP address changes** | When IPv4 or IPv6 changes. For each family, select the local interface, ipify, ifconfig.co or Off. |
| **Successful sign-ins** | A completed LuCI or Dropbear SSH login, with its source IP. |
| **Repeated sign-in failures** | Five failures in 300 seconds from one IP on one service. A success or 300 quiet seconds resets the count. |
| **New device discovery** | A new MAC address appears after the first scan. An IP change alone is ignored. |
| **Device status changes** | The first valid check sets a baseline. A missed response then triggers an immediate offline alert. Recovery triggers one online alert. Checks run every 30 seconds by default. |
| **Daily report** | At **08:00 router time** by default. Missed reports are skipped. |

<details>
<summary><strong>View Alerts</strong> · Test buttons, IP sources and schedule</summary>

![All seven rules with individual test buttons and a separate Send now button beside the report time](docs/images/en-alerts.png)

Local address checks use `wan` and `wan6` by default, with interface events and 30-second checks. External HTTPS lookups default to 300 seconds. Changing the source sets a new baseline. Failed lookups keep the last good value.

</details>

## Daily reports

**Send now** under **Alerts → Detection and schedule**, next to **Report time**, sends a real report to the saved chat. It works with the daily schedule disabled and leaves the next scheduled delivery unchanged. Check **Log** for the result.

Scheduled and manual reports list **all known devices**, including those with tracking off. Each MAC appears once with the alias or hostname, last known IP and status. A ★ marks devices tracked for status changes.

<details open>
<summary><strong>Example report</strong> · The four devices shown above</summary>

```text
Home Gateway · 2026-12-28 08:15:00
Daily report
Uptime: 3d 2h 15m
Interface IPv4: 198.51.100.20
Interface IPv6: 2001:db8::20
Online: 2 · Tracked: 3
Tracked online: 2 · Offline: 1 · Unknown: 0

Devices: 4 · ★ tracked
🟢 ★ Home Backup · Online
   192.0.2.10 · 02:00:00:00:00:10
🟢 ★ Laptop · Online
   192.0.2.11 · 02:00:00:00:00:11
🔴 ★ Phone · Offline
   192.0.2.12 · 02:00:00:00:00:12
⚪ Living Room · Unknown
   192.0.2.13 · 02:00:00:00:00:13
```

</details>

**Tracking is on by default** for existing and new devices. To silence one device, clear **Track** in **Devices** and save that row. This works even with a blank alias. To pause all status alerts, turn off **Device status changes** in **Alerts**.

A manual report uses the latest scan. If that scan is missing or stale, it uses current LAN observations. A DHCP lease alone leaves status unknown. Long reports split into numbered messages, keeping each device together. If delivery fails or times out, the remaining pages stop.

## Updates

Go to **Services → Telegram Notifications → Updates**. Click **Check for updates**, review the version, click **Install update** and refresh LuCI. The updater contacts GitHub on request, verifies the checksum, package identity and project signature, and preserves settings and known devices. It rejects downgrades and stops if the release changes during the update.

> [!TIP]
> **Upgrading from 1.1?** Review **Devices** after updating. Earlier builds discarded a tracking opt-out if the alias was blank. Those devices inherit the new default. Saved individual choices carry over.

<details>
<summary><strong>View Updates</strong> · Installed version and release check</summary>

![Updates tab showing the installed version and Check for updates button](docs/images/en-updates.png)

</details>

## Troubleshooting

**Failed alerts are never queued or resent.** After connectivity returns, only new alerts are sent.

| Symptom | What to check |
| --- | --- |
| APK format error | For `file format is invalid or inconsistent`, upload the actual `.apk`. Unpack a ZIP first. A web page saved as an APK also fails. |
| Signature error | Use a signed release and register the matching project key using the manual steps under [Install](#install). Check any key conflict before proceeding. |
| Test missing | Save changes, then check **Log**, the Chat ID, bot permissions, token, router clock, DNS, CA certificates and access to `api.telegram.org`. |
| Unexpected device status | Check the LAN name and local DHCP leases. Active probes need a directly reachable IPv4 address. Wi-Fi association can confirm presence. Sleeping devices can miss checks. Randomized MACs can appear as new devices. |
| Missing IP or sign-in alert | Verify the interface or lookup provider. Check `logread` for standard LuCI or Dropbear messages. Very large bursts or custom log formats may be missed. |
| Service stopped | Check the enable switch and saved credentials, then run `/etc/init.d/telegram_bot status` and `logread`. |

<details>
<summary><strong>View Log</strong> · Delivery results and retention</summary>

![Log entries for a manual report, device going offline, sign-in, scheduled report and IP change](docs/images/en-log.png)

The latest 100 events live in RAM under `/var/run/telegram-bot/` and disappear on reboot. A timeout means delivery is unconfirmed. Rate limits and bursts above four concurrent sends can drop events.

</details>

## Privacy and removal

- Use HTTPS for LuCI and a trusted chat. **Every member can see device names, MACs, IPs and login sources.** Optional IP lookup services see your public IP and receive no bot credentials.
- Settings and aliases live in `/etc/config/telegram_bot`. The root-only file `/etc/telegram-bot/token` stores the token. Leaving the field empty keeps it. Known devices and the last report date also persist under `/etc/telegram-bot/`. Protect backups.
- To uninstall, disable notifications, remove the saved token in **Settings**, save and run `apk del luci-app-telegram-bot`. Review any remaining private files in `/etc/telegram-bot/`. To revoke trust, remove `/etc/apk/keys/telegram-bot.pem` after confirming no other package needs it.

---

[Build, test and translate](docs/development.md) · [Release checks](docs/acceptance.md) · [Back to install](#install)

The alert selection draws on [wechatpush](https://github.com/tty228/luci-app-wechatpush) and [pushbot](https://github.com/zzsj0928/luci-app-pushbot).
