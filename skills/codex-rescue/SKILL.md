---
name: codex-rescue
description: |
  把難題交給 Codex 處理（task delegation）。接收 task description + optional context files (--context) + optional completion criteria (--criteria)，包成 prompt 交 codex-call HTTPS direct 跑（無 subprocess），結果寫入 .codex-pro/rescue-<timestamp>.md 結構化檔案。
  v0.1.1 stateless only — session continuity 暫已移除（known limitation，待 upstream codex-call 加 session support 後 restore）。
  v0.2 — profile-aware：`--model` / `--effort` / `--max-time` 從 `~/.codex-pro/profile.yaml`（global）+ `.codex-pro/profile.yaml`（project）resolve；未設 profile 時沿用 hardcoded default（gpt-5.6-sol / xhigh / 600）；已設 profile 者 100% backward compatible。見 `$codex-config`。
  Fail-fast 4 類：rate_limit / oauth_invalid / timeout / task_unclear（Codex 無法 commit 答案時的 rescue-specific 第 4 類）。**不 retry**。
  Use when: 使用者輸入 $codex-rescue、需要把 hard problem 交給 Codex 解、debug / refactor / 解 bug 卡住 fallback。
  Trigger keywords: codex rescue, delegate to codex, rescue task, ask codex
allowed-tools:
  - Bash
  - Read
---
<!-- GENERATED FILE — DO NOT EDIT.
     Source: plugins/codex-pro/skills/codex-rescue/SKILL.md
     Regenerate: scripts/generate-codex-skills.sh
     Drift is caught by tests/codex-skills-parity.sh -->

# $codex-rescue — Task Delegation to Codex (v0.1 single oracle)

把 user 指定的 task 交給 Codex 處理、收集 outcome 寫入 disk 檔案。本 skill 是 codex-pro 的第 4 個 user-facing capability，v0.1 為 minimal — 單一 oracle delegation、無 ensemble（多 reviewer 角色平行留 v0.2）。

## 行為原則

本 skill 嚴守 codex-pro **Design constraint #1**「No subprocess spawn for Codex — 一律走 codex-call HTTPS direct」。Rescue 為 single-shot task delegation、與 review 同屬 constraint #1 的 **default rule 範例**（與 batch 的 explicit exception 形成明顯對比）。

**Fail-fast 4 條件**：下列四種 failure 觸發 circuit breaker、不 retry：

1. **Rate limit**（HTTP 429 或 output 含 "rate limit"）→ result file frontmatter 寫 `error: rate_limit`、提示等待 Codex tier 限額重置
2. **OAuth invalid**（HTTP 401 或 output 含 "auth"）→ frontmatter 寫 `error: oauth_invalid`、提示跑 $codex-setup 確認 token 狀態
3. **Hard timeout**（超過 --max-time 600 秒）→ frontmatter 寫 `error: timeout`、提示縮小 task scope 或拆細
4. **Task unclear**（Codex 自我回報 outcome `unclear` 或無法 commit 答案）→ frontmatter 寫 `error: task_unclear`、`outcome: unclear`、提示補 `--criteria` 或拆細 task。**這條是 rescue-specific 第 4 類**（review 沒有）— 把「Codex 不知道答案」變成 first-class 顯式 state、消除 `openai/codex-plugin-cc` issue #324 silent stub return 痛點

理由：retry 是 `openai/codex-plugin-cc` issue #306 的根因（無限 retry 吃光 Claude token cost）。Rescue 為 user-initiated、user-observable — fail 後由 user 自己決定是否重 invoke 而非 plugin 偷重 spawn。**「不 retry」紀律是 fail-fast circuit breaker 的核心**。

## Step 1: Parse argument

解析 argument 為三欄輸入：

- **Task description**（必填）：所有非 flag 段落合併成 task brief
- **`--context <path>`**（optional、可多次重複）：Read 該檔內容、附入 prompt header 作為額外 context
- **`--criteria <text>`**（optional）：附入 instructions 作為 success rubric（completion criteria）

若 task description 為空（純 flag 或空 argument）→ abort 並提示 usage：`$codex-rescue <task description> [--context <path>...] [--criteria <text>]`。

**Session continuity 已於 v0.1.1 移除**（known limitation）：本 skill 不再接受 session continuity flag。若 user 傳入任何 session-related flag、skill 必須 abort 並回報「session continuity removed in v0.1.1 — 待 upstream `codex-call` 加 session flag support 後 restore」。Rescue 在 v0.1.1 永遠 stateless — 每次 invoke 都是新的 codex-call HTTPS 呼叫，rescue v0.1 documented session flags 是 broken promise（codex-call 從未支援 session flag）、本版本顯式移除。

## Step 2: Collect prompt

依 Step 1 解析結果包裝 prompt 主體：

- Task brief 直接作為 prompt 第一段
- 每個 `--context <path>` 用 Read tool 拿內容、附入 prompt 作為 `### Context: <path>` block
- 若有 `--criteria`、附入 instructions 作為 success rubric（不在 prompt 主體、在 instructions）

Prompt 主體寫入暫存檔交 Step 4 傳 codex-call 的 `--prompt-file`。

## Step 3: Build instructions

System instructions（傳 codex-call 的 `--instructions` flag）內容：

```
You are a senior engineer rescuing a task. Read the task brief and any context files.
Produce output in three Markdown sections under H2 headings:

## Task Brief
Restate the task in your own words to confirm understanding.

## Outcome
The actual solution / analysis / implementation. Use code blocks where needed.
Set outcome enum based on result:
- "completed" — actionable solution given
- "partial" — partial solution, user follow-up needed
- "unclear" — task description too vague to commit answer
- "requires_external" — need user to provide additional information

## Suggested Next Steps
Listed follow-up actions. User decides whether to apply.

Completion criteria (if supplied): <success rubric>

Important: If task is unclear or you cannot commit an answer, DO NOT stub.
Instead output outcome=unclear with explicit reason. Honest "I don't know"
is better than a silent stub answer.
```

## Step 4: Invoke codex-call

### Step 4.1: Resolve profile (v0.2 profile-aware)

在呼叫 codex-call 之前、先 resolve profile。讀 `~/.codex-pro/profile.yaml`（global layer）+ `.codex-pro/profile.yaml`（project layer、優先於 global）、missing field fall back hardcoded default（`gpt-5.6-sol` / `xhigh` / `600`）。未設 profile 時採用現行 hardcoded default（自 model-default bump 起為 gpt-5.6-sol，issue #3 裁決）。**Defaults 鏡像註記（#7 契約）**：本段 hardcoded 值是 [`references/defaults.json`](../../references/defaults.json) 的鏡像 — 分歧時以該檔為準（EXTERNAL-CONSUMER CONTRACT，見 [`references/profile-contract.md`](../../references/profile-contract.md)）；已設 profile 的 override 行為與 v0.1.1 identical（100% backward compatible for profile users）。Inline `python3` regex YAML parse、不依賴 PyYAML：

```bash
PROFILE_RESOLVED=$(python3 - <<'PY'
import os, re
DEFAULTS = {"model": "gpt-5.6-sol", "effort": "xhigh", "max_time": 600, "focus_default": ""}
def parse(path):
    if not os.path.exists(path):
        return {}
    try:
        txt = open(path).read()
    except Exception:
        return {}
    out = {}
    for line in txt.splitlines():
        m = re.match(r'^(\w+):\s*(.*)$', line)
        if not m: continue
        k, v = m.group(1), m.group(2).strip()
        if (v.startswith('"') and v.endswith('"')) or (v.startswith("'") and v.endswith("'")):
            v = v[1:-1]
        out[k] = v
    return out
g = parse(os.path.expanduser("~/.codex-pro/profile.yaml"))
p = parse(".codex-pro/profile.yaml")
resolved, sources = {}, {}
for f, d in DEFAULTS.items():
    if f in p: v, s = p[f], "project"
    elif f in g: v, s = g[f], "global"
    else: v, s = d, "default"
    if f == "max_time":
        try: v = int(v)
        except (ValueError, TypeError): v, s = d, "default"
    resolved[f], sources[f] = v, s
# rescue uses model / effort / max_time (focus_default ignored)
RELEVANT = ["model", "effort", "max_time"]
rel = {sources[f] for f in RELEVANT}
if "project" in rel:
    ps = "mixed" if "global" in rel else "project"
elif "global" in rel:
    ps = "global"
else:
    ps = "default"
print(f'{resolved["model"]}|{resolved["effort"]}|{resolved["max_time"]}|{resolved.get("focus_default","")}|{ps}')
PY
)
IFS='|' read -r MODEL EFFORT MAX_TIME FOCUS_DEFAULT PROFILE_SOURCE <<< "$PROFILE_RESOLVED"
```

`$MODEL` / `$EFFORT` / `$MAX_TIME` 為 resolved value（profile 或 default）；`$PROFILE_SOURCE` 為 aggregate enum（`default` / `global` / `project` / `mixed`）供 Step 5 frontmatter。rescue 不使用 `$FOCUS_DEFAULT`（focus_default 僅 adversarial-review 用）。

### Step 4.2: Resolve bundled Codex runtime

Codex 載入本 skill 時會提供 active `SKILL.md` 的絕對路徑。先以該實際路徑的
目錄設定 `SKILL_DIR`；不得從目前工作目錄猜測。接著以前景、同步方式執行：

```bash
BUNDLE_ROOT="$(cd "$SKILL_DIR/../.." && pwd -P)"
CODEX_CALL="$BUNDLE_ROOT/bin/codex-pro-call"
CODEX_RUNTIME_SOURCE="bundled"
CODEX_RUNTIME_ERROR=""
CODEX_RUNTIME_DETAIL=""

if [ ! -L "$BUNDLE_ROOT/bin" ] && [ -d "$BUNDLE_ROOT/bin" ] && [ ! -L "$CODEX_CALL" ] && [ -f "$CODEX_CALL" ] && [ -x "$CODEX_CALL" ]; then
  CODEX_RUNTIME_STATUS=0
  CODEX_RUNTIME_CHECK=$("$CODEX_CALL" --check 2>&1) || CODEX_RUNTIME_STATUS=$?
  if [ "$CODEX_RUNTIME_STATUS" -ne 0 ]; then
    CODEX_RUNTIME_DETAIL="$CODEX_RUNTIME_CHECK"
    case "$CODEX_RUNTIME_CHECK" in
      error=unsupported_platform*|error=swift_missing*)
        CODEX_RUNTIME_ERROR="runtime_unavailable"
        ;;
      error=runtime_missing*|error=runtime_not_executable*|error=hash_mismatch*)
        CODEX_RUNTIME_ERROR="package_corruption"
        ;;
      *)
        CODEX_RUNTIME_ERROR="runtime_unavailable"
        ;;
    esac
  fi
elif [ -e "$BUNDLE_ROOT/.codex-plugin/plugin.json" ] \
    || [ -L "$BUNDLE_ROOT/.codex-plugin/plugin.json" ] \
    || [ -e "$BUNDLE_ROOT/.codex-bundle-files" ] \
    || [ -L "$BUNDLE_ROOT/.codex-bundle-files" ]; then
  CODEX_RUNTIME_ERROR="package_corruption"
  CODEX_RUNTIME_DETAIL="wrapper_missing_or_not_executable path=$CODEX_CALL"
elif legacy_codex_call=$(command -v codex-call 2>/dev/null); then
  CODEX_CALL="$legacy_codex_call"
  CODEX_RUNTIME_SOURCE="legacy PATH fallback"
  printf 'warning=legacy_path_fallback runtime=%s\n' "$CODEX_CALL" >&2
else
  CODEX_RUNTIME_ERROR="runtime_unavailable"
  CODEX_RUNTIME_DETAIL="no_bundled_or_legacy_runtime remediation=run_codex_setup"
fi

if [ -n "$CODEX_RUNTIME_ERROR" ]; then
  printf 'error=%s detail=%s\n' "$CODEX_RUNTIME_ERROR" "$CODEX_RUNTIME_DETAIL" >&2
fi
```

若 bundled wrapper 回報 `unsupported_platform` 或 `swift_missing`，producer 在讀取
OAuth 或連網前停止；`$codex-status`、`$codex-result`、`$codex-config` 與
`$codex-cancel` 仍可使用。含 native manifest 或 ownership inventory 的 bundle
若缺 wrapper，必須回報 `error=package_corruption`，不得改走 PATH。

若 `CODEX_RUNTIME_ERROR` 非空，不得執行 `$CODEX_CALL`、讀取 OAuth 或存取網路；
直接進入 Step 5，照該 skill 的既有 result schema 寫入結構化 failure result。
`package_corruption` 與 `runtime_unavailable` 都不 retry。

### Step 4.3: codex-call invocation

呼叫 `codex-call` 寫結果到 `.codex-pro/rescue-<ISO8601-timestamp>.md`（首次跑 skill 需 `mkdir -p .codex-pro/`）。

等 Codex 回覆的時間可能比單一 Bash 呼叫的上限還長（Bash 工具預設 120 秒、最多 600 秒，`max_time` 可以設得更長），
所以呼叫分成「啟動」與「輪詢」兩種短呼叫（#26）：`--detach` 啟動一個由 codex-call 自己守 `--max-time` 的 worker，
之後每一次 `--poll … --wait 100` 都在 Bash 的預設逾時之內結束。何時停下只由 `max_time` 決定，不由 Bash 工具的逾時決定。

**(a) 啟動**（一個 Bash 呼叫，約一秒返回）：

```
if [ -z "$CODEX_RUNTIME_ERROR" ]; then
  CODEX_RUN_ID=$("$CODEX_CALL" --detach \
  --output .codex-pro/rescue-<timestamp>.md \
  --model "$MODEL" \
  --effort "$EFFORT" \
  --max-time "$MAX_TIME" \
  --instructions "<Step 3 system instructions>" \
  --prompt-file <Step 2 prompt 暫存檔>)
  CODEX_START_STATUS=$?
  printf 'codex_call=%s\nrun_id=%s\nstart_status=%s\n' "$CODEX_CALL" "$CODEX_RUN_ID" "$CODEX_START_STATUS"
fi
```

`start_status` 不是 0，或 `run_id` 不是 32 個字元，代表 worker 沒有啟動、沒有送出請求：stderr 是 codex-call 自己的訊息，
照 Step 5 的對照表分類並寫結果檔，**不輪詢、不重試**。

**(b) 輪詢**（每次一個 Bash 呼叫。每個 Bash 呼叫都是新的 shell，所以把 (a) 印出的 `codex_call` 與 `run_id` 原樣代入）：

```
"<codex_call>" --poll "<run_id>" --wait 100
printf 'poll_status=%s\n' "$?"
```

依 stdout 的第一行決定下一步：

| stdout 第一行 | `poll_status` | 意義與下一步 |
|---|---|---|
| `RUNNING` | 0 | worker 還在跑：再執行一次 (b)。這不是 retry，請求只送出一次 |
| `DONE <path>` | 0 | 成功，`<path>` 是 `--output` 的檔：進 Step 5 的 Success |
| `FAILED <reason>` | 2 | 失敗：把 `<reason>`（codex-call 的錯誤碼與訊息，最多 300 bytes）當成 stderr，照 Step 5 的對照表分類 |
| `TIMEOUT` | 3 | 超過 `max_time`：`timeout` |
| （空） | 1 | 這次呼叫沒有答案（run id 不存在，或另一個呼叫正在處理它）：不再輪詢，把 stderr 照 Step 5 分類 |

輪詢次數有上限：`RUNNING` 超過 `(MAX_TIME + 60) / 100` 無條件進位再加 2 次時（codex-call 自己會在 `max_time + 60` 秒
把 worker 判為 `TIMEOUT`，正常不會到這裡），執行一次 `"<codex_call>" --abort "<run_id>"` 並記為 `timeout`。
使用者要求中止時也用 `--abort`。任何終態都只回報一次，之後不要再對同一個 run id 輪詢。

**舊式 PATH 退路**：Step 4.2 的 `CODEX_RUNTIME_SOURCE` 是 `legacy PATH fallback` 時，先看 `"$CODEX_CALL" --help` 有沒有列出
`--detach`。沒有（2.23.0 之前的 codex-call 會把不認得的旗標當成 prompt 吞掉）就不用背景模式：拿掉 `--detach`，
以同一組旗標同步呼叫一次，並把那一個 Bash 呼叫的 timeout 明確設為 `(MAX_TIME + 30) × 1000` 毫秒（上限 600000）；
`max_time` 超過 570 時先告訴使用者這個 codex-call 太舊、等待可能被 Bash 工具截斷。自帶的 runtime 一律走 (a)(b)。

關鍵 flag：

- `--detach`／`--poll <id> --wait N`／`--abort <id>`：codex-call 2.23.0 起的背景模式；`--wait N`（1–120）在 codex-call 內部等待，不用 shell 的 `sleep`
- `--max-time "$MAX_TIME"`：hard timeout（由 worker 自己守；profile `max_time` 或 default `600`、與 review 同）、超過即 fail-fast 為 `timeout`
- `--model "$MODEL"`：profile `model` 或 default `gpt-5.6-sol`
- `--effort "$EFFORT"`：profile `effort` 或 default `xhigh`（rescue 任務需深度推理）
- `--output <path>`：codex-call 直接寫 markdown 到該路徑（不 echo stdout）

**Skill 嚴禁 spawn `codex` CLI**。所有 rescue 必經 `codex-call` HTTPS direct（與 review 同 default rule）。rescue v0.1.1 起 stateless only — **不傳任何 session-continuity flag**（codex-call 無 session flag upstream support、見 frontmatter v0.1.1 known limitation）。若未來 future skill 想 spawn subprocess，須在 design.md 明列 explicit exception（如 batch skill）並於 SKILL body 明文標記。

**codex-call MUST 前景同步執行（foreground, synchronous）**：`--detach` 是 codex-call 自己的背景模式，不是 shell 的背景化：(a) 與每一次 (b) 都是前景、同步的 Bash 呼叫，而且要一直輪詢到終態為止。以 Bash 呼叫 codex-call 時**嚴禁** `run_in_background`、嚴禁任何形式的背景化（`&` / nohup / 丟背景 task 後結束回合）。result file 寫入完成前本 task 未完成 — 不得提前結束回合、不得以「已在背景執行，稍後接手」回報（result file is the contract，Design constraint #4；背景孤兒化即上游 #324 silent-stub 的變體，issue #6 實證於 `--print` 單輪）。`--max-time` 已是 hard timeout，前景等待（最長 `$MAX_TIME` 秒）是預期行為、不是要繞開的問題。

## Step 5: Handle exit code

依 codex-call exit code 與 stdout/stderr 內容決定 result file 構造：

**Success（exit 0）**：

- codex-call 已將 rescue markdown 寫入 `--output` 指定路徑
- skill 額外於 result file 開頭 prepend YAML frontmatter：
  - `task_description`: user 提供的 task brief（截斷至 200 char）
  - `session_id`: codex-call HTTP response 若 surface 任何 session/conversation identifier 則記入；無則記 `null`。**本 field 不 promise continuation capability**（v0.1.1 known limitation：codex-call 尚無 session flag upstream support）
  - `model`: `$MODEL`（Step 4.1 resolved value、profile 或 default `gpt-5.6-sol`）
  - `effort`: `$EFFORT`（Step 4.1 resolved value、profile 或 default `xhigh`）
  - `timestamp`: ISO8601 含時區（例 `2026-06-01T10:30:48+08:00`）
  - `outcome`: 解析 body H2 outcome 段、抽出 enum 值（`completed` / `partial` / `unclear` / `requires_external`）
  - `profile_source`: `$PROFILE_SOURCE`（v0.2 新增 optional field、aggregate enum `default` / `global` / `project` / `mixed`）。**v0.1.1 result file 沒此 field 屬 valid frontmatter**（forward-compat、`$codex-status` 與 `$codex-result` 容忍 missing `profile_source`）
  - `error`: 不寫（success 不出現此 field）
- 回報 user：result file 路徑 + outcome 分類

**Failure（exit non-zero 或 outcome unclear）**：

依 stderr / output 或 outcome 判定 error class、寫 result file frontmatter `error` field、body 空或單行 error description：

| 來源 stderr/output / outcome | frontmatter `error` 值 | frontmatter `outcome` 值 | 回報訊息 |
|---|---|---|---|
| `rate limit` / `429` | `rate_limit` | （延用 codex output 或 unclear） | 「Codex 限額耗盡。等限額重置後重 invoke。**不會自動 retry**。」 |
| `auth` / `401` / `unauthorized` | `oauth_invalid` | unclear | 「OAuth token 失效。跑 $codex-setup 確認 ~/.codex/auth.json 狀態並重 login。」 |
| 輪詢回報 `TIMEOUT`、`FAILED TIMEOUT …`、輪詢次數用盡後 `--abort`，或同步退路的 timeout | `timeout` | unclear | 「Rescue 超過 hard timeout（`max_time`，預設 600 秒）。考慮縮小 task scope（用 --context 限縮範圍、加 --criteria 收斂）或拆細 task。」 |
| Bash 工具在 codex-call 回覆前結束了那一次呼叫（harness 的逾時或中斷） | 輪詢 (b)：不算失敗，worker 不受影響，再輪詢一次。啟動 (a) 在印出 run id 之前被結束：`timeout` | unclear | 「啟動呼叫在回報 run id 之前被結束，無法確認請求是否送出。**不會自動 retry**；確認限額後再重新 invoke。」 |
| outcome `unclear`（Codex 自報） | `task_unclear` | unclear | 「Codex 無法 commit 答案 — task description 可能過模糊或需更多 context。建議補 `--criteria <成功標準>` 或拆 task 為更具體 sub-task。**不會 silent stub**。」 |
| native preflight：套件缺檔、不可執行或 hash mismatch | `package_corruption` | unclear | 「codex-pro 套件損壞。重新安裝 plugin。**不會自動 retry**。」 |
| native preflight：unsupported platform、缺 Swift 或 runtime unavailable | `runtime_unavailable` | unclear | 「Producer runtime 不可用。跑 $codex-setup 查看 remediation；consumer skills 仍可使用。**不會自動 retry**。」 |

native preflight failure 的 result body 必須另寫一行
`Runtime preflight detail: <sanitized detail>`，其值來自 `$CODEX_RUNTIME_DETAIL`。
寫入前把 CR／LF／TAB 改為空白、移除其他 control characters，並截到 500 個字元；
不得把未清理或未截斷的 detail 放進 YAML frontmatter。


**所有 failure 仍寫 result file**（讓 user 有 trace、frontmatter `error` field 可觀察 fail mode 頻率）、**所有 failure 都不 retry**（fail-fast circuit-breaker 紀律、避免 #306 token-burn 與 #324 silent stub）。

## Result file structure（完整契約）

```
---
task_description: <user 提供 task brief 截至 200 char>
session_id: <codex-call response 若 surface 則記、否則 null>
model: <$MODEL resolved>          # profile 或 default gpt-5.6-sol
effort: <$EFFORT resolved>        # profile 或 default xhigh
timestamp: 2026-06-01T10:30:48+08:00
outcome: <completed | partial | unclear | requires_external>
profile_source: <default | global | project | mixed>  # v0.2 新增 optional; v0.1.1 file 無此 field 屬 valid
error: <rate_limit | oauth_invalid | timeout | task_unclear | runtime_unavailable | package_corruption>  # 僅 fail-fast 時出現
---

# Codex Rescue — <task brief 截斷>

## Task Brief

<user 提供的完整 task description + --context 檔案清單摘要>

## Outcome

<Codex 的解法 / 分析 / 實作（可含 code block、解釋、reasoning trace）>

## Suggested Next Steps

- <follow-up action 1>
- <follow-up action 2>
- ...
```

Fail-fast case：保留 frontmatter + 空 body 或單行 `Rescue aborted: <error description>`。

## 與 review 的對比

| 面向 | `$codex-review` v0.1 | `$codex-rescue` v0.1 |
|---|---|---|
| Mental model | 對既有 code 跑診斷 | 把待解 task 交給 Codex |
| Argument 結構 | target 三選一（diff / file / --base） | task description + --context + --criteria |
| Result file H2 sections | `## Summary` / `## Findings` | `## Task Brief` / `## Outcome` / `## Suggested Next Steps` |
| Frontmatter outcome | findings_count (整數、無上限) | outcome enum (4 值) |
| Fail-fast 類別 | 3 類 (rate_limit / oauth_invalid / timeout) | **4 類**（rescue 加 `task_unclear`） |
| codex-call invocation | HTTPS direct、無 subprocess | HTTPS direct、無 subprocess（**同 default rule**） |

兩 skill 共享 Design constraint #1 default rule pattern — 與 batch 的 explicit exception 形成主軸對比。
