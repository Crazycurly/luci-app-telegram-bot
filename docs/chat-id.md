# Find the Telegram chat ID / 查詢 Telegram Chat ID

[English README](../README.md) · [繁體中文說明](../README.zh-TW.md)

Use a dedicated bot. Send it a private message or send `/start@YourBotName` in the target group. On a trusted computer with Bash, curl and Python 3, run the following once. The hidden prompt keeps the token out of the command history. Only numeric chat IDs and chat types are printed.

請使用專用機器人。先在私訊傳送訊息，或在目標群組傳送 `/start@YourBotName`。在有 Bash、curl 與 Python 3 的可信任電腦上執行下方指令。輸入 Token 時不會顯示或記入指令歷史，只列出聊天室的數字 ID 與類型。

```bash
bash <<'LOOKUP'
set -eu
read -rsp 'Bot token: ' token </dev/tty
printf '\n'
[[ "$token" =~ ^[0-9]+:[a-zA-Z0-9_-]+$ ]] || exit 1
printf 'url = "https://api.telegram.org/bot%s/getUpdates"\n' "$token" |
  curl -q -fs --proto '=https' --max-time 10 --config - |
  python3 -c 'import json,sys
data=json.load(sys.stdin)
chats=[r["message"]["chat"] for r in data["result"] if "message" in r]
for chat in chats:
    print(chat["type"], chat["id"])'
LOOKUP
```

Use the ID for the intended chat, including its minus sign. If the result is empty, send a fresh message and check that no other application consumes this bot's updates. [Telegram getUpdates](https://core.telegram.org/bots/api#getupdates) is incompatible with an active webhook. The router application itself only calls [sendMessage](https://core.telegram.org/bots/api#sendmessage).

請保留目標 Chat ID 的負號。沒有結果時請重新傳送訊息，並確認沒有其他程式取走更新。啟用 Webhook 時無法使用 [getUpdates](https://core.telegram.org/bots/api#getupdates)。路由器上的外掛只會呼叫 [sendMessage](https://core.telegram.org/bots/api#sendmessage)。
