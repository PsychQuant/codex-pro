---
name: codex-usage
description: |
  查 codex-call 送出的每一次 Codex 請求用了多少 token：依日期、任務、模型、速度、狀態篩選與加總，匯出 CSV，並對照帳戶額度在同一段時間的變化。Read-only consumer category — 只讀本機的用量紀錄、無 Codex HTTP wrapper 呼叫、不耗 quota。
  Trigger keywords: codex token usage, codex 用量, codex 用了多少 token, codex 額度對帳, codex-pro usage, codex usage report
allowed-tools:
  - Bash
  - Read
---
<!-- GENERATED FILE — DO NOT EDIT.
     Source: plugins/codex-pro/skills/codex-usage/SKILL.md
     Regenerate: scripts/generate-codex-skills.sh
     Drift is caught by tests/codex-skills-parity.sh -->

# $codex-usage — What each Codex request used (read-only consumer)

`codex-call` 每送出一次請求，就在 `~/.codex-call-usage/` 留下幾個小檔：要了什麼、服務端回報的用量、額度快照、怎麼結束。
本 skill 把它們讀出來做成表。它屬於 **read-only** category：不送請求、不耗 quota、不改紀錄。

**沒算進去的**：`codex-batch` 與 `codex-verified` 走 `codex exec`，用量記在 Codex CLI 自己的紀錄裡，不在這裡。user 問總用量而那段時間跑過它們時，要說明總數不含這兩個。

需要 macOS 與 Xcode Command Line Tools 的 `/usr/bin/swift`（與 producer skill 相同，和其他 consumer 不同）。指令回報找不到 `/usr/bin/swift` 時，告訴 user：在 macOS 上用 `xcode-select --install` 安裝；其他系統不支援，那裡也不會有紀錄。紀錄從帶有這個功能的 `codex-call` 開始才有，之前的請求補不回來。

## 執行

把 user 的問題換成參數，跑下面這一個指令。`SKILL_DIR` 是本 skill 所在的目錄（載入時顯示的 base directory）。參數的值用單引號包住，值裡的單引號寫成 `'\''`；檔案路徑開頭的 `~` 腳本會自己展開。

```bash
/usr/bin/swift "$SKILL_DIR/scripts/usage.swift" --since 2001-02-03 --group day,task,model
```

| user 想知道 | 參數 |
|---|---|
| 每一次請求 | （不帶，預設 `--view requests`） |
| 哪一天、哪個任務、哪個模型用了多少 | `--group day,task,model`；也可用 `project`、`issue`、`round`、`seat`、`call_id`、`requested_model`、`effort`、`speed`、`requested_speed`、`status`、`account`、`coverage` |
| 只看某一段時間或某些請求 | `--since`、`--until`（YYYY-MM-DD，這台電腦的日期，兩端都含）、`--task`、`--model`、`--effort`、`--speed`、`--status` 等 |
| 最花的在前 | `--sort=-total_tokens`；遞減在欄位前加 `-`，未知的排最後 |
| 額度在那段時間動了多少 | `--view limits` |
| 檔案 | `--format csv` 或 `json`，加 `--output <檔案>` |

完整參數看 `--help`。

**匯出的檔案是私人資料**：含工作名稱、時間與匿名的帳戶識別碼。`--output` 建的檔只有本人能讀，已存在的檔不覆寫。預設放在家目錄底下，不放進任何 repo；user 指定了 repo 裡的位置時，先提醒不要 commit。

## 怎麼讀結果

把表格原樣當作回答，再用一兩句說重點。下面這幾點決定能不能那樣說：

- **`—`（CSV 是空格）或 `unknown` 是不知道，不是 0。** `coverage` 是 `complete` 才代表請求正常結束，輸入、快取、輸出、推理與總數都有，而且加得起來；`partial` 是有數字但不到那個程度：少了幾項、加不起來、請求沒有正常結束，或服務端用了這個版本不認得的欄位（列在 `unrecognized`）；`conflict` 是同一個回覆有兩份互相矛盾的數字。加總時 `unknown` 欄是沒有總數、沒算進去的筆數，要一起說；出現 `left_out` 時，它列出的那幾欄漏掉的筆數和 `unknown` 不同，那幾欄不能直接跟總數相比。
- `rejected` 是呼叫時給了、但不能存的值（例如含空白的模型名稱）：那一欄空著是因為沒存，不是沒給。
- `cached_input_tokens` 已經包含在 `input_tokens` 裡，`reasoning_output_tokens` 已經包含在 `output_tokens` 裡，不要再加一次。`net_new_input_tokens` 是沒有命中快取的部分。
- 表格出現 `copies` 欄時，有些回覆在兩次以上的請求裡出現（同一個 response ID），只算一次，所以列數比送出的次數少；加總時看 `attempts`。
- `status` 是 `open`：送出之後沒有看到結束，可能還在跑，也可能行程被中斷。`worker_lost`、`aborted` 這類由另一個行程補記的結束，不知道實際何時停的，`end` 與 `elapsed_ms` 是空的。
- `speed` 是服務端實際用的速度；表格出現 `speed_source` 欄而值是 `requested` 時，只知道要了什麼，不知道服務端給了什麼；出現 `requested_speed` 欄時，有些請求要的和實際得到的不同。`--group speed`、或用 `--speed` 篩選後再加總，會把這幾種分開。兩邊都沒說時 `speed` 是空的。
- `project` 是 `repo:` 加資料夾名稱，不含路徑：不同地方的同名資料夾會加在一起，名稱不同的 worktree 則分開。
- `model` 是服務端回報的；沒有回覆的請求只有當初要的。要把兩者放在一起，用 `requested_model` 分組。
- **`--view limits` 是整個帳戶的額度，不是某一次請求的扣款。** `change` 是相鄰兩次可比讀數之間上升的百分點；`requests_in_interval` 是同一段時間 `codex-call` 跑過的請求數，`open_requests` 是可能也在跑、但不知道何時結束的（超過一天的不算）。別的裝置、別的工具也用同一個額度，所以不能說「這次請求扣了 N%」。`state` 不是 `observed` 時沒有差可算（換了窗口、數字倒退、同一時刻兩個答案等）。`fell` 是比同一窗口先前的最高讀數低；之後仍跟最高讀數比，所以退回去再回來不算用掉，但額度若真的補過，那段時間的 `change` 會偏低。
- **兩次讀數之間發生的事看不到**：中途重置或補額度又用掉，只會看到頭尾的差。本 skill 也不會在請求前後另外去讀額度，只有請求回覆裡帶的，和 `--events` 給的。

標準錯誤有 `not read, and left out` 時，把列出的檔名轉告 user：那些紀錄讀不到或讀不懂，沒有算進去，總數因此偏低。`nothing recorded yet` 表示還沒有任何紀錄，不是用量為 0。

## 對照官方工具的紀錄

`--events <檔案>`（可以給多次）另外讀一行一個 JSON 的檔案，只認下面這些，其他行略過。app server 原樣印出的行沒有時間，要先替每一行加上觀測時間 `at`（ISO 8601，含時區），讀額度的回答還要加 `"method": "account/rateLimits/read"`：

- Codex app server 的通知：`account/rateLimits/read`、`account/rateLimits/updated` 併入 `--view limits`（有相同的 `account` 才接得起來）；`thread/tokenUsage/updated` 出現在 `--view threads`。
- Codex CLI 的 session 檔：`token_count` 的累計出現在 `--view threads`；裡面的額度是那個 session 最後知道的值，只列出、不拿來算差。

`--view threads` 是一個對話串的累計數，兩筆之間的差不等於一次請求，也不會加進 `--view requests`；第一筆沒有差，因為不知道它之前是多少。輪次（turn）與重新連線不記。
