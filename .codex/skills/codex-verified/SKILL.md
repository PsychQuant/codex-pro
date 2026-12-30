---
name: codex-verified
description: |
  Verified delegation — 把「有客觀檢查」的工作（證明、測試、build）交給 Codex 在沙盒目錄裡做，Codex 自己反覆跑 check；
  結束後 harness 在自己重建的目錄裡**再跑一次 check**，只有那一次通過才接受結果。Codex 的回覆本身不被信任。
  走 `codex exec -s workspace-write`（Design constraint #1 的第二個有界例外：stdin 關閉、獨立 process group、
  hard timeout 到時殺掉整個 group、每種結局都寫 result file）。以 start + poll 等待，不讓單一前景指令等到結束。
  Fail-fast：rate_limit / oauth_invalid / timeout / check_failed / check_timeout / readback_invalid / target_invalid /
  runtime_unavailable / backend_error / aborted / supervisor_lost / internal_error，**不 retry**。
  Use when: 使用者輸入 $codex-verified、要 Codex 做到某個檢查指令通過為止、要「回來的必須是驗證過的」。
  Trigger keywords: codex verified delegation, codex verified, delegate with a check command, 驗證過才接受, 讓 codex 做到 check 通過
allowed-tools:
  - Bash
  - Read
  - Write
---
<!-- GENERATED FILE — DO NOT EDIT.
     Source: plugins/codex-pro/skills/codex-verified/SKILL.md
     Regenerate: scripts/generate-codex-skills.sh
     Drift is caught by tests/codex-skills-parity.sh -->

# $codex-verified — Verified Delegation (v0.1 mutating exception)

把一個工作目錄、一個 check 指令與一個 pass token 交給 Codex：Codex 在沙盒裡改檔、自己跑 check，直到它印出 pass token。
然後 harness（`scripts/verified.py`）**不看 Codex 說了什麼**，在自己重建的目錄裡再跑一次 check，通過才接受。

## codex-pro Design Constraint Exception（有界）

本 skill 是 Design constraint #1（No subprocess spawn for Codex）的**第二個例外**，第一個是 `codex-batch`。理由：
`codex-call` 只收發文字，不能執行檢查指令；要讓 Codex 自己跑 check，就必須用 `codex exec`（issue #21 的決定）。
這個例外有界，界線全部由 `scripts/verified.py` 執行，不靠 Codex 配合：

| 界線 | 做法 |
|---|---|
| 不會卡在 pipe | `codex exec` 的 stdin 關閉，stdout／stderr 寫進檔案，沒有任何 pipe 要讀 |
| Hard timeout（constraint #2） | `codex exec` 在自己的 process group 裡跑；到 `timeout` 就對整個 group 送 SIGTERM，5 秒後 SIGKILL |
| 不 retry（constraint #3） | rate limit、登入失效或任何失敗都只記錄，不重跑 |
| Structured result file（constraint #4） | 每一種結局（含 timeout、abort、harness 自己出錯）都寫 `.codex-pro/verified-<ts>.md` |
| 沙盒 | `-s workspace-write`，工作目錄是 run 目錄裡的副本；使用者給的目錄不會被寫入 |
| 不信任回覆 | 是否接受只由 harness 自己那一次 check 決定 |

其他 skill 不得引用本例外作為先例；預設仍是經 `codex-call` 的 HTTPS direct。

## 行為原則

- **使用者的目錄不會被改**：harness 把它複製成 `pristine/`（原樣）與 `work/`（給 Codex）。
- **check 在 `verify/` 裡跑**：`verify/` 由 `pristine/` 重建，再只放進 spec 允許 Codex 改的部分。Codex 在 `work/` 裡
  改掉 check 腳本、改掉 pass token、新增別的檔，都不會進 `verify/`。
- **區段回讀**：editable 檔可以指定 start／end 兩行標記，這時只讀回兩行標記之間的內容，檔案其餘部分用原檔重建，
  所以題目敘述之類的固定內容改不掉。
- **通過的定義**：check 的 exit status 是 0，而且輸出裡有一行（去掉前後空白後）等於 pass token。
- **check 會執行 Codex 寫的內容**：harness 那一次 check 不在 Codex 的沙盒裡，是以使用者自己的權限執行的。
  check 指令與它會執行什麼由使用者（consumer）負責；不要對不信任的工作使用會任意執行被改檔案的 check。
- harness 保證的只有「harness 自己跑 check 時通過了」；check 夠不夠強是 consumer 的事。

## Step 1: 收集輸入

| 輸入 | 必填 | 說明 |
|---|---|---|
| 工作目錄 | ✓ | 要交給 Codex 的目錄（會被複製；不能包含目前目錄的 `.codex-pro/`） |
| 任務說明 | ✓ | 給 Codex 的文字，寫進一個檔案 |
| check 指令 | ✓ | 在工作目錄裡執行的指令，寫成參數陣列，例如 `["./check.sh"]` 或 `["make", "test"]` |
| pass token | ✓ | check 通過時印出的那一行，例如 `PROVED`、`ALL TESTS PASSED` |
| editable | ✓ | Codex 可以改的檔案（相對路徑）；可加 start／end 標記行限制到一個區段 |
| timeout | | Codex 的秒數上限，60 到 7200，預設 1800 |
| check_timeout | | harness 那一次 check 的秒數上限，預設 600 |

缺任何必填項目就問使用者，不要猜。check 指令本身不能是 editable 檔。

## Step 2: 決定 model 與 effort

以本 skill 的 base directory 設定 `SKILL_DIR`（Codex 載入本 skill 時會提供 active `SKILL.md` 的絕對路徑，取它所在的目錄；不得從目前工作目錄猜），
用共用的 profile 解析器取得預設值（#18）：

```bash
python3 -I -B -X utf8 "$SKILL_DIR/../../references/resolve_profile.py" --format json --relevant model,effort
```

exit status 不是 0 就停下，把那一行 `error=profile_invalid …` 告訴使用者（結果類別 `target_invalid`，不啟動任何東西）。
使用者指定了 model／effort 就用使用者的。`max_time` 不用於本 skill：這裡的時間上限是 spec 的 `timeout`。
profile 的 `auth` 也不適用：`codex exec` 用 Codex CLI 自己的登入狀態。

## Step 3: 寫 spec 並啟動

把輸入寫成 JSON（用 Write，放在 `.codex-pro/` 或暫存位置）：

```json
{
  "workdir": "path/to/workdir",
  "task_file": "path/to/task.md",
  "check": ["./check.sh"],
  "pass_token": "PROVED",
  "editable": [
    {"path": "Solution.lean", "start": "-- PROOF START", "end": "-- PROOF END"},
    {"path": "notes/scratch.md"}
  ],
  "model": "<Step 2 的 model>",
  "effort": "<Step 2 的 effort>",
  "timeout": 1800
}
```

啟動（一個前景 Bash 呼叫，幾秒內返回）：

```bash
python3 -I -B -X utf8 "$SKILL_DIR/scripts/verified.py" start --spec "<spec.json>"
```

成功時印出一行 JSON：`{"run": ".codex-pro/verified-run-…", "result": ".codex-pro/verified-….md", "timeout": N}`。
印出 `{"error": "target_invalid", "detail": …}` 表示 spec 有問題、什麼都沒啟動：把 detail 告訴使用者，改好再跑。

## Step 4: 輪詢到結束

每次一個前景 Bash 呼叫，把 Step 3 印出的 `run` 原樣代入：

```bash
python3 -I -B -X utf8 "$SKILL_DIR/scripts/verified.py" poll --run "<run>" --wait 100
printf 'poll_status=%s\n' "$?"
```

| stdout | `poll_status` | 意義與下一步 |
|---|---|---|
| `RUNNING` | 0 | 還在跑：再執行一次本步。這不是 retry |
| `ACCEPTED <result file>` | 0 | harness 自己的 check 通過：進 Step 5 |
| `REJECTED <result file>` | 2 | harness 自己的 check 沒過、逾時，或回讀的檔不合規定：**不接受**，進 Step 5 |
| `TIMEOUT <result file>` | 3 | Codex 超過 `timeout`，整個 process group 已被殺掉：不接受 |
| `FAILED <class> <result file>` | 2 | Codex 沒有正常結束（類別見下表）：不接受 |

輪詢次數上限是 `(timeout + check_timeout + 60) / 100` 無條件進位再加 2；超過就執行一次
`python3 -I -B -X utf8 "$SKILL_DIR/scripts/verified.py" abort --run "<run>"`，再輪詢一次取得結局。使用者要求中止時也用 `abort`。

**嚴禁**把 start 或 poll 丟到背景後結束回合；result file 寫出之前本 task 未完成。harness 結束了某一次 poll 呼叫時，
run 不受影響，再 poll 一次即可，不要重新 start。

## Step 5: 回報

讀 result file，告訴使用者：

- 結局（accepted／rejected／timeout／failed）與 result file 路徑
- accepted：被接受的檔在 `<run>/accepted/`，以及每個檔的 SHA-256。**不要自動把它們複製回使用者的目錄**；
  問使用者要不要套用
- rejected：harness 那一次 check 的輸出（result file 裡有），以及 Codex 最後的說明。Codex 的說明只是線索，
  不是驗證過的事實
- 任何失敗都**不自動重跑**

| 情況 | frontmatter `error` | 回報訊息 |
|---|---|---|
| harness 的 check exit 非 0 或沒印 pass token | `check_failed` | 「Codex 結束了，但 harness 自己跑 check 沒有通過。結果未被接受。」 |
| harness 的 check 超過 `check_timeout` | `check_timeout` | 「harness 的 check 逾時。結果未被接受。」 |
| 回讀的檔不存在、是 symlink、太大，或標記行不見了 | `readback_invalid` | 「Codex 留下的檔不符合回讀規定。結果未被接受。」 |
| Codex 超過 `timeout` | `timeout` | 「Codex 超過時間上限，已停止。考慮拆小任務或提高 timeout 後重新執行。**不會自動 retry**。」 |
| `codex exec` 的輸出含 rate limit／429 | `rate_limit` | 「Codex 限額耗盡。等限額重置後再試。**不會自動 retry**。」 |
| `codex exec` 的輸出含 401／unauthorized／login | `oauth_invalid` | 「Codex CLI 未登入或登入失效。執行 `codex login` 後再試。」 |
| 找不到 `codex` CLI 或無法啟動 | `runtime_unavailable` | 「找不到 Codex CLI。安裝並登入後再試。」 |
| `codex exec` 以其他非 0 狀態結束 | `backend_error` | 「Codex 沒有正常結束，詳見 `<run>/codex.log`。」 |
| 使用者或輪詢上限觸發 abort | `aborted` | 「已中止，沒有檢查也沒有接受任何結果。」 |
| 監看 run 的程序不見了、沒有留下結局 | `supervisor_lost` | 「監看程序中斷，沒有接受任何結果。」 |
| harness 自己出錯 | `internal_error` | 「harness 發生錯誤，詳見 result file。」 |

## Result file structure

```markdown
---
skill: verified
outcome: <accepted | rejected | timeout | failed>
target: <工作目錄>
model: <model>
effort: <effort>
timestamp: <ISO8601>
check: <check 指令的 JSON 陣列>
pass_token: <JSON 字串>
codex_seconds: <N>
check_seconds: <N>
run: <run 目錄名>
error: <上表的類別>   # accepted 時沒有這一行
---

# Codex Verified Delegation — <outcome>

## Outcome
## Accepted files
## Check output (the harness's own run)
## Agent's last message (not trusted, not used for the outcome)
```

run 目錄（`.codex-pro/verified-run-<ts>-<id>/`，權限 0700）保留 `pristine/`、`work/`、`verify/`、`accepted/`、
`codex.log`、`check.log`、`spec.json`、`status.json`，供事後檢查；不會自動刪除。

## Limitations

- **check 的強度不在本 skill 的保證內**。harness 只保證它自己跑 check 時通過了。
- **harness 的 check 不在沙盒裡**，會以使用者的權限執行 Codex 改過的內容（見行為原則）。
- 一次一個工作；要平行跑多個，就各自 start，各自 poll。
- 需要已安裝並登入的 Codex CLI（`codex`）。`codex exec` 的旗標取自 `codex-batch` 既有的用法；
  本 skill 的 harness 以替身測試過流程，**沒有對真的 Codex CLI 跑過**。
- macOS 與 Linux 以外的平台沒有測過。
- profile 的 `auth`、`max_time` 與 role 表不適用於本 skill。
