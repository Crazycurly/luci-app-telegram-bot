# luci-app-telegram-bot

[English](README.md) | **繁體中文**

由 OpenWrt 25.12 主路由發送通知到**單一 Telegram 私訊或群組**。服務透過 HTTPS 對外連線，關閉瀏覽器後仍會持續監測。只支援推播，沒有指令接收、Webhook 或遠端控制功能。

單一 APK 內含英文與繁體中文。操作介面跟隨 LuCI 的語言，**推播語言**則獨立設定，預設為英文，適用於所有 Telegram 訊息。

![LuCI 基本設定](docs/images/zh-TW-settings.png)

## 安裝

適用於已安裝 LuCI、提供本機 DHCP 並可直接存取區域網路的 OpenWrt 25.12 主路由。套件不限定處理器架構，測試環境為 OpenWrt 25.12.7 x86-64。其他韌體分支及旁路由不在支援範圍內。

### 首次安裝

[下載最新版簽章 APK 和安裝程式](https://github.com/Crazycurly/luci-app-telegram-bot/releases/latest)

在路由器以 root 執行下列指令。指令會先核對安裝程式的 SHA-256。安裝程式會透過 OpenWrt 安裝相依套件，用內嵌的專案公鑰驗證最新 APK，註冊公鑰並交給系統套件管理器安裝。先前的未簽章 1.0.0 也可用此方式升級。

```sh
cd /tmp &&
wget -O telegram-install.sh https://github.com/Crazycurly/luci-app-telegram-bot/releases/download/v1.1.0-r1/install.sh &&
echo "0174294082825fc3a2d0477127ee13e2069ced569322146bc672b882a6c65eab  telegram-install.sh" | sha256sum -c - &&
sh telegram-install.sh
```

**信任範圍**　apk 會在整台路由器信任 `/etc/apk/keys/telegram-bot.pem`，包括由同一把金鑰簽署的其他套件。執行前請先確認[安裝程式範本](scripts/installer.sh.in)和[專案公鑰](root/usr/share/telegram-bot/keys/telegram-bot.pem)。若已存在同名但內容不同的公鑰，安裝會停止。公鑰檔的 SHA-256 為 `08ac1ff01738eed3586c61a898eda2a112f026e6d972f412f73486e8ef296999`。

若偏好手動上傳，把上面最後一行換成 `sh telegram-install.sh --trust-only`，再更新 LuCI 的套件清單。開啟「系統 → 軟體套件 → 上傳套件」，選取 Release 或正式發布工作流程中的 `.apk`。上傳 ZIP 會出現格式錯誤，未簽章或金鑰尚未受信任則會出現簽章錯誤。

### 更新

開啟「服務 → Telegram 推播 → 更新」，按「檢查更新」，確認版號後按「安裝更新」。只有手動操作時才會向 GitHub 查詢。更新程式會驗證版本、SHA-256、套件身分和專案簽章。若版本低於已安裝版本，或檢查後發布版本有變動，程式會停止。設定和已知裝置清單會保留。安裝完成後請重新整理 LuCI。公鑰註冊後也可繼續手動上傳 APK。

首次安裝完成後請重新整理 LuCI。全新安裝預設停用推播。外掛已內含繁中翻譯，其他 LuCI 頁面如需繁中，可另裝 `luci-i18n-base-zh-tw`。

## 連接聊天室

1. 在 [@BotFather](https://t.me/BotFather) 用 `/newbot` 建立專用機器人，妥善保存 Token。私訊請先開始對話。群組請先加入機器人、允許發言，並在群組傳送一個指定該機器人的指令。
2. 透過 [Telegram 官方 Bot API](https://core.telegram.org/bots/api#getupdates) 查詢近期更新中的 `message.chat.id`，可參考[一次性查詢步驟](docs/chat-id.md)。群組 ID 可以是負數。請填聊天室的數字 ID，避免誤填使用者名稱或發送者 ID。
3. 在「基本設定」填入 Token 和一個 Chat ID，選擇「推播語言」。先保持停用，按「儲存並套用」，再按「傳送測試訊息」。結果會顯示 Telegram 是否已接受。測試不會建立裝置清單。
4. 在「通知規則」檢查 LAN、位址來源、事件開關和路由器時間。回「基本設定」啟用推播並儲存。首次成功盤點會建立已知裝置清單，只送一則摘要，空清單也會通知。
5. 在「裝置追蹤」找出要監測的裝置，可設定 `NAS` 等別名，勾選「追蹤」並儲存該列。按「重新整理」可更新清單。取消追蹤會保留已知 MAC。

## 通知規則

| 事件 | 預設行為 |
| --- | --- |
| 路由器開機 | 等待預設路由和合理的系統時間，最長 120 秒。每次開機最多嘗試一次，套用設定不會觸發。 |
| IP 位址變更 | IPv4 和 IPv6 可分別選擇本機介面（`wan`、`wan6`）、ipify、ifconfig.co 或關閉。本機接收介面事件並每 30 秒檢查，HTTPS 外查預設每 300 秒。首次取得或切換來源先建立基準，查詢失敗保留舊值。 |
| 登入成功 | LuCI 或 Dropbear SSH 完成登入時推播來源 IP。 |
| 連續登入失敗 | 每項服務和來源 IP 獨立統計。300 秒內第 5 次失敗告警一次。成功登入或連續 300 秒無新失敗後重新計算。 |
| 新裝置 | 首次摘要後只通知新 MAC。同一台裝置改 IP 不再通知。隨機 MAC 可能被視為新裝置。 |
| 裝置上線與離線 | 第一次有效觀測建立狀態。之後首次有效檢查無回應就立即通知，恢復上線再通知一次。預設每 30 秒檢查。 |
| 每日狀態摘要 | 依路由器當地時間於 08:00 傳送運作時間、選定 IP、在線裝置及追蹤統計。錯過不補送。 |

追蹤中的 NAS 離線時，繁中訊息如下。

```text
Gateway · 2026-12-28 08:15:00
NAS 已離線。
192.0.2.2 · 02:00:00:00:00:02
```

## 隱私與傳送

- 群組成員都能看到裝置名稱、MAC、位址及登入來源。請使用可信任的聊天室，並以 HTTPS 存取 LuCI。選用外查服務時，服務商會看到路由器公網 IP，不會收到 Token。
- **不重試、不補送。** 逾時表示無法確認送達。失敗會記在本機，連線恢復後只嘗試傳送新事件。Telegram 限流或同時超過四筆傳送工作時可能漏報。
- 一般設定和別名保存在 `/etc/config/telegram_bot`。Token 獨立保存在僅 root 可讀的 `/etc/telegram-bot/token`。頁面只顯示是否已設定。留白會保留原值，清除時請停用推播並明確勾選移除 Token。
- 已知裝置和上次摘要日期保存在 `/etc/telegram-bot/`。請保護設定備份。最近 100 筆事件記在記憶體的 `/var/run/telegram-bot/`，重開機後清空。

## 故障排除與移除

| 狀況 | 建議檢查 |
| --- | --- |
| 測試失敗 | 查看「推播日誌」，核對 Chat ID、機器人權限、Token、路由器時間、憑證、DNS 和 `api.telegram.org` 連線。修改後請先儲存再測試。 |
| 裝置狀態不明 | 確認 LAN 邏輯名稱及本機 DHCP 租約。主動檢查需要可直接到達的 IPv4 位址，也可從 Wi-Fi 關聯確認在線。休眠裝置可能不回應。資料來源失效時顯示無法判定。 |
| 未收到 IP 或登入通知 | 確認邏輯介面或外查來源，並用 `logread` 檢查 LuCI 或 Dropbear 的標準訊息。特殊格式或短時間大量日誌可能漏報。 |
| 服務已停止 | 檢查 `/etc/init.d/telegram_bot status`、`logread`、啟用開關和已儲存的憑證。 |

移除前請先清除 Token，再執行 `apk del luci-app-telegram-bot`。移除後 `/etc/telegram-bot/` 可能保留私人資料，轉讓路由器前請檢查。若要撤銷信任，請先確認沒有其他軟體使用該金鑰，再於解除安裝後移除 `/etc/apk/keys/telegram-bot.pem`。

[建置、測試與新增語言](docs/development.md) · [驗收清單](docs/acceptance.md)

事件功能參考 [wechatpush](https://github.com/tty228/luci-app-wechatpush) 與 [pushbot](https://github.com/zzsj0928/luci-app-pushbot)。
