<div align="center">

![OpenWrt 單向推播至 Telegram](docs/images/overview.svg)

# OpenWrt Telegram 推播

[English](README.md) · **繁體中文**

[![最新版簽章 APK](https://img.shields.io/github/v/release/Crazycurly/luci-app-telegram-bot?label=APK&color=1685c9)](https://github.com/Crazycurly/luci-app-telegram-bot/releases/latest)
[![OpenWrt 25.12 建置與測試](https://github.com/Crazycurly/luci-app-telegram-bot/actions/workflows/build.yml/badge.svg?branch=main)](https://github.com/Crazycurly/luci-app-telegram-bot/actions/workflows/build.yml)

裝置離線、有人登入路由器，或 WAN 位址變更時，透過 Telegram 收到通知。<br>
每天一份報告，列出所有已知裝置與連線狀態。

**[安裝](#安裝)** · [設定](#連接-telegram) · [通知規則](#通知規則) · [報告](#每日報告) · [更新](#更新) · [排解問題](#疑難排解)

</div>

![LuCI 裝置追蹤分頁，兩台裝置在線、手機離線、電視未追蹤，可逐台修改別名與追蹤設定](docs/images/zh-TW-devices.png)

`luci-app-telegram-bot` 透過 HTTPS 將路由器的通知送到**單一 Telegram 私訊或群組**。關閉 LuCI 後仍會持續監測。機器人只負責推播，不接收指令，也不需要設定 Webhook 或對外開放連接埠。

## 安裝

適用於已安裝 LuCI、提供 DHCP 且能直接存取區域網路的 **OpenWrt 25.12 主路由**。同一份簽章 APK 可跨處理器架構安裝（`noarch`），自動化測試使用 OpenWrt 25.12.7 x86-64。

> [!IMPORTANT]
> 安裝程式會將[專案公鑰](root/usr/share/telegram-bot/keys/telegram-bot.pem)寫入 `/etc/apk/keys/telegram-bot.pem`。整台路由器的 apk 都會信任**用這把金鑰簽署的任何套件**。執行前請先檢視[安裝程式](scripts/installer.sh.in)。若同一路徑已有不同的公鑰，安裝會停止。

用 SSH 以 root 登入路由器，執行以下整段指令。指令會先核對安裝程式的 SHA-256，再從 OpenWrt 安裝相依套件，驗證最新版 APK 的校驗碼、套件名稱、版本、架構與簽章後安裝。未簽章的 1.0.0 也能用這個方式升級。

```sh
cd /tmp &&
wget -O telegram-install.sh https://github.com/Crazycurly/luci-app-telegram-bot/releases/download/v1.2.0-r4/install.sh &&
echo "0174294082825fc3a2d0477127ee13e2069ced569322146bc672b882a6c65eab  telegram-install.sh" | sha256sum -c - &&
sh telegram-install.sh
```

重新整理 LuCI，開啟 **Services → Telegram Notifications**。全新安裝時，推播預設為停用。

<details>
<summary><strong>透過 LuCI 手動安裝</strong> · 註冊公鑰與上傳 APK</summary>

1. 首次安裝時，將上方最後一行換成 `sh telegram-install.sh --trust-only`，在路由器上執行修改後的整段指令。
2. 從 [Releases](https://github.com/Crazycurly/luci-app-telegram-bot/releases/latest) 下載 **`.apk`** 檔案，也可以使用正式發布工作流程產生的簽章 APK。
3. 進入 **System → Software**，更新套件清單，再按 **Upload Package** 上傳 APK。安裝後重新整理 LuCI。

公鑰檔的 SHA-256 為 `08ac1ff01738eed3586c61a898eda2a112f026e6d972f412f73486e8ef296999`。

</details>

## 連接 Telegram

1. **建立機器人**　向 [@BotFather](https://t.me/BotFather) 傳送 `/newbot`，妥善保存 Token。私訊請先與機器人開始對話。群組請先邀請機器人、允許發言，再傳送 `/start@YourBotName`。
2. **[查詢 Chat ID](docs/chat-id.md)**　使用目標聊天室的 `message.chat.id` 數字。群組 ID 若有負號，請一併保留。請確認填入的是群組 ID，避免誤用傳送者 ID。
3. **傳送測試訊息**　在「基本設定」填入 Bot Token 和 Chat ID，選好「推播語言」。先保持停用，按「儲存並套用」，再按「傳送測試訊息」，確認目標聊天室收到訊息。
4. **啟用推播**　在「通知規則」確認區域網路名稱、位址來源、通知項目及摘要時間。回「基本設定」勾選「啟用推播」並儲存。開啟新裝置通知時，首次成功掃描會建立裝置清單，傳送一則摘要。即使清單是空的，也會通知。

<details>
<summary><strong>查看基本設定</strong> · 分別設定外掛介面與 Telegram 推播語言</summary>

![基本設定頁面顯示已隱藏的 Token、示範群組 ID、外掛介面語言與推播語言](docs/images/zh-TW-settings.png)

同一個 APK 內含英文與繁體中文。右上角的「外掛介面語言」預設跟隨 LuCI，也可單獨選擇。設定只儲存在目前瀏覽器，不會改變 OpenWrt 選單或其他外掛的語言。「推播語言」預設為英文，獨立控制所有 Telegram 訊息。

</details>

## 通知規則

七條規則各有一個「測試推播」按鈕。先儲存設定，再按想測試的項目。每次只會傳送一則帶有 `【測試】` 標記的範例，包含「每日狀態摘要」。停用監測時也能測試，裝置紀錄與排程都會維持原狀。

| 規則 | 何時收到通知 |
| --- | --- |
| **路由器開機** | 每次開機等待預設路由和系統時間就緒，最長 120 秒。就緒後推播一次，儲存設定不會觸發。 |
| **IP 位址變更** | IPv4 或 IPv6 改變時通知。兩者可分別選擇本機介面、ipify、ifconfig.co 或關閉。 |
| **登入成功** | 有人登入 LuCI 或透過 Dropbear 登入 SSH 時，附上來源 IP。 |
| **連續登入失敗** | 同一來源 IP 在同一服務 300 秒內失敗 5 次。登入成功或 300 秒內沒有新失敗紀錄就會重新計算。 |
| **新裝置通知** | 首次掃描後出現新的 MAC 位址。單純更換 IP 不會通知。 |
| **裝置上線與離線** | 首次有效檢查建立基準。之後第一次檢查未收到回應就立即通知離線，恢復上線時再通知一次。預設每 30 秒檢查。 |
| **每日狀態摘要** | 預設於**路由器當地時間 08:00** 傳送，錯過當次排程不補送。 |

<details>
<summary><strong>查看通知規則</strong> · 七個測試按鈕、位址來源與排程</summary>

![七條通知規則各有測試推播按鈕，下方摘要時間旁有獨立的立即推播按鈕](docs/images/zh-TW-alerts.png)

本機位址預設使用 `wan` 和 `wan6`，由介面事件與每 30 秒的檢查更新。外部 HTTPS 查詢預設每 300 秒執行一次。切換來源後會建立新基準，查詢失敗則保留上次成功取得的位址。

</details>

## 每日報告

在「通知規則 → 偵測與排程」中，按「摘要時間」旁的「**立即推播**」，就會把含有實際裝置資料的報告送到已儲存的聊天室。即使關閉每日排程也能手動傳送，下次排程時間不變。傳送結果可在「推播日誌」查看。

排程與手動報告都會列出**全部已知裝置**，包含未追蹤的裝置。每個 MAC 位址只列一次，顯示別名或主機名稱、最後已知的 IP 位址和狀態。★ 代表已開啟追蹤。

<details open>
<summary><strong>報告範例</strong> · 對照頁首的四台裝置</summary>

```text
Home Gateway · 2026-12-28 08:15:00
每日狀態摘要
運作時間：3 天 2 小時 15 分鐘
介面 IPv4：198.51.100.20
介面 IPv6：2001:db8::20
在線：2 台 · 追蹤：3 台
追蹤中在線：2 台 · 離線：1 台 · 未知：0 台

裝置清單：共 4 台 · ★ 已追蹤
🟢 ★ 家庭備份 · 在線
   192.0.2.10 · 02:00:00:00:00:10
🟢 ★ Laptop · 在線
   192.0.2.11 · 02:00:00:00:00:11
🔴 ★ Phone · 離線
   192.0.2.12 · 02:00:00:00:00:12
⚪ 客廳 · 狀態未知
   192.0.2.13 · 02:00:00:00:00:13
```

</details>

**現有和新發現的裝置都預設開啟追蹤。** 若要停止某台裝置的上下線提醒，請到「裝置追蹤」取消勾選「追蹤」，再儲存該列。即使別名空白，設定也會保留。若要暫停所有裝置的上下線提醒，可在「通知規則」關閉「裝置上線與離線」。

手動報告優先使用近期掃描結果，沒有近期紀錄時會讀取當下可取得的區網資訊。只有 DHCP 租約的裝置會標為狀態未知。長報告會分成多則訊息並標示頁碼，同一台裝置的資料會放在同一頁。若傳送失敗或逾時，後續頁面就會停止傳送。

## 更新

開啟 **Services → Telegram Notifications → 更新**，按「檢查更新」，確認版本後按「安裝更新」，完成後重新整理 LuCI。只有手動操作時才會向 GitHub 查詢。更新程式會核對校驗碼、套件身分與專案簽章，保留設定和已知裝置。若版本較舊，或檢查後發布版本有變動，更新會停止。

> [!TIP]
> **從 1.1 升級後，請看一下「裝置追蹤」。** 舊版在別名空白時會刪除取消追蹤的設定，這些裝置會套用新版預設值，重新開啟追蹤。已儲存的個別設定會保留。

<details>
<summary><strong>查看更新</strong> · 已安裝版本與檢查更新</summary>

![更新分頁顯示已安裝版本和檢查更新按鈕](docs/images/zh-TW-updates.png)

</details>

## 疑難排解

**失敗的通知不排隊、不補送。** 恢復連線後，只會傳送新事件的通知。

| 遇到的狀況 | 檢查方式 |
| --- | --- |
| APK 格式錯誤 | 若出現 `file format is invalid or inconsistent`，請確認上傳的是 `.apk` 檔案。如果下載到 ZIP，請先解壓縮。下載成網頁再改副檔名也會出錯。 |
| 簽章錯誤 | 使用已簽章的正式版本，依照[手動安裝步驟](#安裝)註冊對應的專案公鑰。若有金鑰衝突，請先查明原因。 |
| 收不到測試訊息 | 先儲存設定，再查看「推播日誌」。檢查 Chat ID、發言權限、Token、路由器時間、DNS、CA 憑證和 `api.telegram.org` 連線。 |
| 裝置狀態異常 | 檢查區域網路名稱和 DHCP 租約。主動檢查需要可直接連線的 IPv4 位址，Wi-Fi 連線紀錄也能確認在線。休眠裝置可能無回應，隨機 MAC 可能被辨識為新裝置。 |
| 沒收到 IP 或登入通知 | 檢查介面或外部查詢服務，用 `logread` 確認 LuCI 和 Dropbear 日誌。短時間內大量日誌或自訂格式可能造成漏報。 |
| 服務停止 | 確認已啟用推播並儲存憑證，再執行 `/etc/init.d/telegram_bot status` 和 `logread`。 |

<details>
<summary><strong>查看推播日誌</strong> · 傳送結果與紀錄保存方式</summary>

![推播日誌列出手動報告、裝置離線、登入成功、排程報告和 IP 變更的傳送結果](docs/images/zh-TW-log.png)

最近 100 筆事件保存在記憶體的 `/var/run/telegram-bot/`，重新開機後清空。逾時表示無法確認是否送達。Telegram 限流或同時超過四個傳送工作時，部分通知可能無法送出。

</details>

## 隱私與移除

- 建議透過 HTTPS 使用 LuCI，並選擇可信任的聊天室。**所有成員都能看到裝置名稱、MAC、IP 位址與登入來源。** 外部 IP 查詢服務能看到公網 IP，不會收到機器人憑證。
- 設定與別名儲存在 `/etc/config/telegram_bot`。Token 另存於僅 root 能讀取的 `/etc/telegram-bot/token`，欄位留白會保留原值。已知裝置和上次報告日期也保存在 `/etc/telegram-bot/`，請妥善保管備份。
- 移除前請先停用推播，在「基本設定」清除已儲存的 Token 並儲存，再執行 `apk del luci-app-telegram-bot`。檢查 `/etc/telegram-bot/` 是否仍有私人資料。若要撤銷信任，請先確認其他套件不需要這把公鑰，再移除 `/etc/apk/keys/telegram-bot.pem`。

---

[建置、測試與新增語言](docs/development.md) · [發布檢查清單](docs/acceptance.md) · [回到安裝](#安裝)

通知項目的設計參考了 [wechatpush](https://github.com/tty228/luci-app-wechatpush) 與 [pushbot](https://github.com/zzsj0928/luci-app-pushbot)。
