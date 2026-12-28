# Release checks

[Development](development.md) · [English](../README.md) · [繁體中文](../README.zh-TW.md)

Run `python3 scripts/check.py`, `bash scripts/build.sh` and `bash tests/run.sh` for each candidate. The table describes coverage and remaining release checks. A fixture does not verify a live Telegram destination or the behavior of particular hardware.

| ID | Automated coverage | Additional check on a test router |
| --- | --- | --- |
| A1 | Install, reinstall, verify persisted files, remove | Upgrade from an older version, disable and remove while running. Check procd, menu and RPC cleanup. |
| A2 | Token format, permissions, settings redaction, chat and permission errors, ACL separation | Test a private chat and an authorized group. Verify read-only account restrictions. |
| A3 | Repeated boot flag on the same boot ID | Reboot the router and verify exactly one attempt after route readiness. |
| A4 | Both address families and all providers, retained baselines and failure recovery | Change WAN addresses, interrupt upstream access and verify actual provider responses. |
| A5 | LuCI CGI, uhttpd and Dropbear fixtures, partial authentication, failure thresholds and resets | Compare real logd records from the target firmware. |
| A6 | Empty, 1, 2, 20 and 300 devices, MAC changes and restart | Verify DHCP and hostapd visibility for wired and wireless clients. |
| A7 | Twenty tracked devices, missing LAN, first missed probe and recovery | Unplug a tracked NAS and reconnect it. Repeat after disabling the LAN. |
| A8 | Exact minute, same date and missed minute | Confirm router time zone, local midnight and daily report contents. |
| A9 | Timeouts, recovery without replay, 429 suppression | Check live delivery to an authorized chat and compare the log. |
| A10 | Ring limit and transient file cleanup | Perform the 24-hour run below. |
| A11 | Private UI dictionary, strings and stored locale | Switch LuCI languages and inspect all five tabs, errors and device aliases. |
| A12 | README links, installer version and checksums, screenshot widths, source text and translation parameters | Check the installation commands and daily report examples in each language. Preview the expanded screenshots on desktop and mobile. |
| A13 | Temporary third locale, missing locale and template, long summary | Check text wrapping at phone width. |
| A14 | Two app languages and two alert locales | Change the UI language with the browser open, close it, restart and upgrade. Check message language and absence of extra alerts. |
| A15 | Marked samples, busy and invalid requests, unchanged device and report state | Send a sample to an authorized chat. Verify the label, delivery status and test log. |
| A16 | No global app catalog or language registration on fresh installation | Upgrade a 1.1.0 router with automatic language selection. Check English menus with a Traditional Chinese browser. Repeat with another Traditional Chinese catalog and an explicit UI language to verify both are preserved. |
| A17 | On-demand reports with the monitor on and off, plus a manual send after scheduled delivery | Verify seven single-click tests and a separate real report button next to the schedule. Check actual IPs, totals and the manual log label. |
| A18 | Known, current and configured devices, deduplication, alias priority, 300-device bilingual pagination, ordered delivery and timeout | Compare the report with Devices by MAC. Check ordering, status and the tracking marker. |
| A19 | Implicit tracking for existing and new hosts, alias-free opt-out, re-enabling, restart and report counts | Clear Track on a device with a blank alias. Reload the page, restart the service and verify the choice survives. |

## 24-hour run

Use a spare main router and an isolated test LAN. Keep the measurement files off flash. Record the boot ID, package checksum, uptime, process count, service RSS, CPU time, event count, runtime directory size and filesystem writes at five-minute intervals. During the run interrupt WAN connectivity, restart the service, change languages and repeat device loss and recovery. Compare `ubus call service list '{"name":"telegram_bot"}'`, `ps w`, `du -k /var/run/telegram-bot` and `/proc/diskstats` before and after each sequence. Expect one daemon, at most 100 event records, no unbounded file or memory growth, and no replay. Inventory changes and the daily date can update persistent storage. Ordinary scans must leave it untouched.
