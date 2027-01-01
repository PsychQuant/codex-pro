---
name: codex-review
description: |
  對 code 跑 read-only Codex review — 接受三種 target：current uncommitted diff（無 argument）、specific file path、或 branch comparison（--base <ref>）。
  v0.2 — untracked-by-default：`--diff` mode 現在含 `git diff HEAD` + untracked file enumeration（v0.1 silent omission bug 已修），含 binary path-only + per-file 64KB / aggregate 512KB size cap + pre-first-commit fallback + target_invalid post-filter pre-flight。
  v0.3 — profile-aware：`--model` / `--effort` / `--max-time` 從 `~/.codex-pro/profile.yaml`（global）+ `.codex-pro/profile.yaml`（project）resolve；未設 profile 時沿用 hardcoded default（gpt-5.6-sol / xhigh / 600）；已設 profile 者 100% backward compatible。見 `$codex-config`。
  v0.4 — heading-hardened：Step 3 system instructions 改為 literal-token 寫法（命名 `## Summary` / `## Findings` H2 + `### Finding N:` H3、"exactly two H2 sections, in this order" + CRITICAL 開頭條款），解 Codex 偶爾省略/改寫必要 H2 heading 的漂移（issue #1）；result-file 契約不變。
  透過 codex-call HTTPS direct 執行（無 subprocess），結果寫入 .codex-pro/review-<timestamp>.md 結構化檔案，不直接 inline echo（避免 silent stub failure）。
  Findings 無數量上限。Rate limit / OAuth invalid / timeout / target_invalid（v0.2 第 4 類）走 circuit-breaker fail-fast、不 retry。
  Use when: 使用者輸入 $codex-review、或 review uncommitted changes、code review 在 commit 前。
  Trigger keywords: codex review, review code, review changes, review branch, review uncommitted
allowed-tools:
  - Bash
  - Read
---
<!-- GENERATED FILE — DO NOT EDIT.
     Source: plugins/codex-pro/skills/codex-review/SKILL.md
     Regenerate: scripts/generate-codex-skills.sh
     Drift is caught by tests/codex-skills-parity.sh -->

# $codex-review — Read-only Codex Review (v0.1 single oracle)

對 code 跑 single-oracle read-only review，產出結構化 findings 寫入 disk 檔案。本 skill 是 codex-pro 的第 3 個 capability，v0.1 為 minimal — 單一 reviewer、無 ensemble（多 reviewer 角色平行留 v0.2）。

## 行為原則

本 skill 嚴守 codex-pro **Design constraint #1**「No subprocess spawn for Codex — 一律走 codex-call HTTPS direct」。Review 為 single-shot codex call、不像 batch 需 fan-out parallel job control。因此 review 是 constraint #1 的 **default rule 代表**（與 batch 的 explicit exception 形成明顯對比）。

**Fail-fast 四條件**（v0.2：原 3 class + target_invalid pre-flight、與 adversarial-review template 對齊）：下列四種 failure 觸發 circuit breaker、不 retry：

1. **Rate limit**（HTTP 429 或 output 含 "rate limit"）→ result file frontmatter 寫 `error: rate_limit`、提示等待 Codex tier 限額重置或升級
2. **OAuth invalid**（HTTP 401 或 output 含 "auth"）→ frontmatter 寫 `error: oauth_invalid`、提示跑 $codex-setup 確認 token 狀態
3. **Hard timeout**（超過 --max-time 600 秒）→ frontmatter 寫 `error: timeout`、提示縮小 review target 或檢查 Codex tier
4. **Target invalid**（v0.2 pre-flight class）→ `--diff` mode 在 binary + size filter 後仍 whitespace-only → frontmatter 寫 `error: target_invalid`、`findings_count: 0`、在 codex-call 之前 abort（防空 prompt 燒 quota）

理由：retry 是 `openai/codex-plugin-cc` issue #306 的根因（無限 retry 吃光 Claude token cost）。Review 為 user-initiated、user-observable — fail 後由 user 自己決定 retry 而非 plugin 偷重 spawn。**「不 retry」紀律是 fail-fast circuit breaker 的核心**。

## Step 1: Parse argument

依以下 precedence 解析 review target：

- `--base <ref>`（flag）→ branch comparison：跑 `git diff <ref>...HEAD` 取 diff（v0.1 行為不變）
- 顯式 file path argument（例 `plugins/codex-pro/skills/setup/SKILL.md`）→ Read 該檔內容（v0.1 行為不變）
- 無 argument 或 `--diff`（預設）→ **v0.2 untracked-by-default**：跑 `git diff HEAD` 取 tracked changes + `git ls-files --others --exclude-standard` 列舉 untracked（respect `.gitignore`），再走 binary detect / size cap / pre-first-commit fallback / pre-flight 四道 filter

若 argument 同時含 path 與 `--base`，後者勝（branch 範圍涵蓋 single file）。**`--diff` mode 的 v0.1 行為（`git diff` 不含 untracked）已修為 v0.2 untracked-by-default**（無 opt-out flag、避免固化舊 bug 行為）；本 change 是 minor bump (v0.1 → v0.2)、行為 change 反映在 frontmatter description。

### Step 1.1: Binary file detection

對每個 untracked file 用 **雙 stage binary detect**：

- **Stage 1: `git check-attr binary <path>`** — 用 `.gitattributes` user-defined binary marker；若返回 `binary` 則 path-list 不注 content
- **Stage 2: NUL-byte sniff (first 8KB)** — 讀檔前 8KB（industry convention、grep/file(1) 同等技術）、若含 `\x00` (NUL byte) 則為 binary

Binary file 列在 prompt body 內 `### Untracked binaries omitted` heading 下、**只列 path、不注 content**（防 `.png in node_modules` 注入污染 prompt）。

### Step 1.2: Size cap

對非 binary、untracked 的 content-eligible file 套兩道 size cap：

- **Per-file cap 64KB**：超過 truncate、行尾加 marker `… [truncated at 64KB of N bytes]`（N 為原檔 size）
- **Aggregate cap 512KB**：合併所有 included content 後超過 cap、剩餘 file 列在 `### Untracked files omitted (aggregate size cap)` heading 下、**只列 path、不注 content**

理由：未 cap 會 silent 把 un-gitignored `node_modules` / `.swiftpm` cache（動輒 MB 級）灌進 Codex context、real review content 被 truncate 但 user 不知。64KB 是「正常 source file 上限」approximation（≈16k token），512KB 是「給 codex-call xhigh prompt 留 head-room」approximation。

### Step 1.3: Pre-first-commit (empty-repo) fallback

`git diff HEAD` 在 pre-first-commit repo（無任何 commit）會 exit 128 + stderr `unknown revision 'HEAD'` 或 `ambiguous argument 'HEAD'`。偵測雙條件：

```bash
diff_out=$(git diff HEAD 2>&1)
diff_rc=$?
if [ $diff_rc -eq 128 ] && echo "$diff_out" | grep -qE "unknown revision|ambiguous argument 'HEAD'"; then
    # Pre-first-commit: degrade fallback path
    cached_diff=$(git diff --cached 2>/dev/null)        # staged content
    workingtree_diff=$(git diff 2>/dev/null)            # working-tree vs index
    untracked=$(git ls-files --others --exclude-standard)
    target_marker="diff (pre-first-commit)"
fi
```

Frontmatter `target` field 值改為 `diff (pre-first-commit)`（明示 fallback codepath、result file 後可追溯）。

### Step 1.4: target_invalid pre-flight

合併 (a) `git diff HEAD`（或 fallback path）+ (b) 過 binary filter 與 size cap filter 後的 untracked content + (c) binary path-list section + (d) omitted path-list section、若整段 target body 為 whitespace-only → 觸發第 4 fail-fast class `target_invalid`、在 codex-call 之前 abort（防止把空 prompt 送進去燒 Codex quota、見 Step 5）。

實務情境：repo 只有 binary untracked file（純 image asset folder）、或所有 untracked 都 > 64KB binary、或合併後仍空 → 過 pre-flight 紀律守住。

## Step 2: Collect prompt

依 Step 1 結果取得 review 標的內容：

- diff target：將 `git diff` 或 `git diff <ref>...HEAD` 的 stdout 作為 prompt 主體
- file target：直接讀取整檔內容作為 prompt 主體（建議搭配檔案路徑 metadata 寫入 prompt header）

Prompt 主體交 Step 3 包裝 system instructions。

## Step 3: Build instructions

System instructions 內容（會傳給 codex-call 的 `--instructions` flag）：

```
You are a senior code reviewer. Review the following <diff | file | branch comparison>.

Output requirements:
- Produce output in exactly two H2 sections, in this order:
  ## Summary
  ## Findings
- CRITICAL: the output MUST begin with the literal line "## Summary"
  (one paragraph overall assessment), followed by the literal line "## Findings".
- Under "## Findings", each finding MUST use the literal H3 heading format
  "### Finding N: <severity> — <file>:<line>" where severity is one of
  critical / high / medium / low / info.
- Each finding's body MUST contain a concise message describing the issue,
  followed by a single line starting with "**Suggestion:**" with concrete remediation.
- No findings cap — report ALL material issues you observe.
- Output format is Markdown. Do NOT wrap in code fences.
```

## Step 4: Invoke codex-call

### Step 4.1: Resolve profile

在呼叫 codex-call 之前、先 resolve profile。五個讀 profile 的 skill 共用同一個解析器
[`references/resolve_profile.py`](../../references/resolve_profile.py)（#18），本 skill 不自帶解析邏輯：

- **global layer**：`~/.codex-pro/profile.yaml`
- **project layer**（優先於 global）：從目前工作目錄往上到 repo 根（第一個含 `.git` 的目錄）之間，最近的
  `.codex-pro/profile.yaml`（#19）。不在任何 repo 裡時只看目前工作目錄
- 缺的欄位用 [`references/defaults.json`](../../references/defaults.json) 的值（`gpt-5.6-sol` / `xhigh` / `600`；
  EXTERNAL-CONSUMER CONTRACT，見 [`references/profile-contract.md`](../../references/profile-contract.md)）
- **嚴格解析**：一行只能是空行、以 `#` 開頭的整行註解，或 `key: value`。引號、值後面的註解、不認得的 key、
  重複的 key、不合欄位格式的值都會讓解析停下，訊息指出哪一層、哪個檔、第幾行；不修正、不改用預設值
- `auth`（`chatgpt` 預設／`api-key`）只從 global layer 讀；project layer 寫了會被忽略並印出一行說明（#35）

`SKILL_DIR` 的設定方式見 Step 4.2 第一段（先設好再執行本段）。`AUTH_FLAG` 是使用者這次給的 `--auth` 值，
沒給就留空；它優先於 profile。

```bash
AUTH_FLAG=""
PROFILE_ERROR=""
PROFILE_DETAIL=""
PROFILE_NOTICE=""
PROFILE_STATUS=0
PROFILE_RESOLVED=$(python3 -I -B -X utf8 "$SKILL_DIR/../../references/resolve_profile.py" --format lines --relevant model,effort,max_time 2>&1) || PROFILE_STATUS=$?
if [ "$PROFILE_STATUS" -eq 0 ]; then
  {
    IFS= read -r MODEL; IFS= read -r EFFORT; IFS= read -r MAX_TIME; IFS= read -r FOCUS_DEFAULT
    IFS= read -r AUTH; IFS= read -r PROFILE_SOURCE; IFS= read -r PROFILE_NOTICE
  } <<< "$PROFILE_RESOLVED"
  if [ -n "$AUTH_FLAG" ]; then AUTH="$AUTH_FLAG"; fi
  case "$AUTH" in
    chatgpt) ;;
    api-key)
      PROFILE_ERROR="auth_unsupported"
      PROFILE_DETAIL="auth=api-key needs a codex-call with API-key mode; this version bundles none"
      ;;
    *)
      PROFILE_ERROR="profile_invalid"
      PROFILE_DETAIL="--auth must be chatgpt or api-key"
      ;;
  esac
else
  PROFILE_ERROR="profile_invalid"
  PROFILE_DETAIL="$PROFILE_RESOLVED"
fi
printf 'profile_error=%s\nprofile_detail=%s\nprofile_notice=%s\n' "$PROFILE_ERROR" "$PROFILE_DETAIL" "$PROFILE_NOTICE"
```

解析器每個值各印一行（順序固定：model、effort、max_time、focus_default、auth、profile_source、notice），
所以值裡的任何字元都不會讓後面的欄位錯位。

- `profile_error` 是空的：`$MODEL` / `$EFFORT` / `$MAX_TIME` 為 resolved value；`$PROFILE_SOURCE` 為 aggregate enum
  （`default` / `global` / `project` / `mixed`）供 Step 5 frontmatter；`$AUTH` 是這次呼叫的登入方式。review 不使用 `$FOCUS_DEFAULT`（focus_default 僅 adversarial-review 用）。
  `profile_notice` 不是空的就原樣告訴使用者，然後繼續。
- `profile_error` 不是空的：**停在這裡，不做 Step 4.2 與 4.3、不送出任何請求**，照 Step 5 的對照表寫 failure
  result file，並把 `profile_detail` 原樣告訴使用者。`profile_invalid` 是 profile 檔或 `--auth` 的值有問題，
  使用者改好再跑；`auth_unsupported` 是選了 `api-key` 但這一版自帶的 codex-call 還沒有 API key 傳輸
  （等上游 parallel-ai-agents#112）。**不會自動改用另一種登入方式**：選了 `api-key` 就不會退回 ChatGPT 登入，
  反過來也一樣；環境變數裡有 `OPENAI_API_KEY`／`CODEX_API_KEY` 不會讓 skill 改走 API key。
- 本 skill 不讀、不印、不儲存任何 API key，也不執行 profile 的 `api_key_helper`。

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

呼叫 `codex-call` 寫結果到 `.codex-pro/review-<timestamp>.md`（首次跑 skill 需 `mkdir -p .codex-pro/`）。`<timestamp>` 是這次執行的時間，用 `date -u +%Y%m%dT%H%M%SZ` 取一次（例 `20260601T003048Z`），檔名與 `--usage-call-id` 填同一個值；帶 `+08:00` 的寫法不能當標籤，`codex-call` 會拒絕，請求送不出去。

等 Codex 回覆的時間可能比單一 Bash 呼叫的上限還長（宿主對單一 shell 呼叫的執行時間有上限，`max_time` 可以設得更長），
所以呼叫分成「啟動」與「輪詢」兩種短呼叫（#26）：`--detach` 啟動一個由 codex-call 自己守 `--max-time` 的 worker，
之後每一次 `--poll … --wait 100` 都在 Bash 的預設逾時之內結束。何時停下只由 `max_time` 決定，不由 shell 工具的逾時決定。

**(a) 啟動**（一個 Bash 呼叫，約一秒返回）。只有用舊式 PATH 退路、而且 `"$CODEX_CALL" --help` 沒有列出 `--usage-task`（2.27.0 之前）時，先拿掉所有 `--usage-*`：

```
if [ -z "$CODEX_RUNTIME_ERROR" ]; then
  CODEX_FOLDER=$(basename "$(git rev-parse --show-toplevel 2>/dev/null || pwd)")
  CODEX_PROJECT="repo:$(printf '%s' "$CODEX_FOLDER" | LC_ALL=C tr -c 'A-Za-z0-9_.-' '_' | cut -c1-100)"
  [ "$CODEX_PROJECT" = "repo:$CODEX_FOLDER" ] || CODEX_PROJECT="$CODEX_PROJECT.$(printf '%s' "$CODEX_FOLDER" | shasum -a 256 | cut -c1-8)"
  CODEX_RUN_ID=$("$CODEX_CALL" --detach \
  --output .codex-pro/review-<timestamp>.md \
  --model "$MODEL" \
  --effort "$EFFORT" \
  --max-time "$MAX_TIME" \
  --usage-task review --usage-call-id review-<timestamp> --usage-project "$CODEX_PROJECT" \
  --instructions "<Step 3 system instructions>" \
  --prompt-file <Step 2 prompt 寫入的暫存檔>)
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
`max_time` 超過 570 時先告訴使用者這個 codex-call 太舊、等待可能被 shell 工具截斷。自帶的 runtime 一律走 (a)(b)。

關鍵 flag：

- `--detach`／`--poll <id> --wait N`／`--abort <id>`：codex-call 2.23.0 起的背景模式；`--wait N`（1–120）在 codex-call 內部等待，不用 shell 的 `sleep`
- `--usage-task`／`--usage-call-id`：寫進本機用量紀錄的名稱，讓 `$codex-usage` 對得回這一個結果檔；不送給服務端。`--usage-project` 是 `repo:` 加上這個 repo 的資料夾名稱（有其他字元時換成 `_`，再接一段雜湊，讓不同名稱分得開）。使用者說了是哪一張 issue、第幾輪或哪一席時，另加 `--usage-issue`、`--usage-round`、`--usage-seat`：只填識別碼本身，用單引號包住（issue 72 寫 `'72'`，不寫 `#72`），而且只能是英數字與 `_ . : -`、以英數字或 `_` 開頭，不超過 128 個字元，不是 32 個英數字的整串，也不像憑證（`sk-`、`ghp_` 這類開頭）；不合的、拿不準的，就不加那個標籤
- `--max-time "$MAX_TIME"`：hard timeout（由 worker 自己守；profile `max_time` 或 default `600`）、超過即 fail-fast 為 timeout
- `--model "$MODEL"`：profile `model` 或 default `gpt-5.6-sol`
- `--effort "$EFFORT"`：profile `effort` 或 default `xhigh`（review 任務需深度推理）
- `--output <path>`：codex-call 直接寫 markdown 到該路徑（不 echo stdout）

**Skill 嚴禁 spawn `codex` CLI**。所有 review 必經 `codex-call` HTTPS direct。若未來 future skill 想 spawn subprocess，須在 design.md 明列 explicit exception（如 batch skill）並於 SKILL body 明文標記。

**codex-call MUST 前景同步執行（foreground, synchronous）**：`--detach` 是 codex-call 自己的背景模式，不是 shell 的背景化：(a) 與每一次 (b) 都是前景、同步的 Bash 呼叫，而且要一直輪詢到終態為止。以 Bash 呼叫 codex-call 時**嚴禁**任何形式的背景化（`&` / nohup / 丟背景 task 後結束回合）。result file 寫入完成前本 task 未完成 — 不得提前結束回合、不得以「已在背景執行，稍後接手」回報（result file is the contract，Design constraint #4；背景孤兒化即上游 #324 silent-stub 的變體，issue #6 實證於 `--print` 單輪）。`--max-time` 已是 hard timeout，前景等待（最長 `$MAX_TIME` 秒）是預期行為、不是要繞開的問題。

## Step 5: Handle exit code

依 codex-call exit code 與 stdout/stderr 內容決定 result file 構造：

**Success（exit 0）**：

- codex-call 已將 review markdown 寫入 `--output` 指定路徑
- skill 額外於 result file 開頭 prepend YAML frontmatter：
  - `target`: `diff` / `diff (pre-first-commit)` / `file:<path>` / `branch:<ref>`
  - `model`: `$MODEL`（Step 4.1 resolved value、profile 或 default `gpt-5.6-sol`）
  - `effort`: `$EFFORT`（Step 4.1 resolved value、profile 或 default `xhigh`）
  - `timestamp`: ISO8601 含時區（例 `2026-06-01T08:30:48+08:00`）
  - `findings_count`: 解析 body 內 `### Finding N:` heading 數量
  - `profile_source`: `$PROFILE_SOURCE`（v0.3 新增 optional field、aggregate enum `default` / `global` / `project` / `mixed`）。**v0.2 result file 沒此 field 屬 valid frontmatter**（forward-compat、`$codex-status` 與 `$codex-result` 容忍 missing `profile_source`）
  - `auth`: `$AUTH`（Step 4.1 的登入方式；這一版成功的呼叫一律是 `chatgpt`，#35）
  - `error`: 不寫（success 不出現此 field）
- 回報 user：result file 路徑 + findings count

**Failure（exit non-zero 或 pre-flight target_invalid）**：

依 stderr / output / pre-flight 判定 error class、寫 result file frontmatter `error` field、`findings_count: 0`、body 空或單行 error description：

| 來源 stderr/output / pre-flight | frontmatter `error` 值 | 回報訊息 |
|---|---|---|
| `rate limit` / `429` | `rate_limit` | 「Codex 限額耗盡。等待限額重置或升級 tier 後重 retry。**不會自動 retry**。」 |
| `auth` / `401` / `unauthorized` | `oauth_invalid` | 「OAuth token 失效。跑 $codex-setup 確認 ~/.codex/auth.json 狀態並重 login。」 |
| 輪詢回報 `TIMEOUT`、`FAILED TIMEOUT …`、輪詢次數用盡後 `--abort`，或同步退路的 timeout | `timeout` | 「Review 超過 hard timeout（`max_time`，預設 600 秒）。考慮縮小 review target（如 `--base` 指更近 ref、改 review 單檔），或檢查 Codex tier 處理速度。」 |
| shell 工具在 codex-call 回覆前結束了那一次呼叫（harness 的逾時或中斷） | 輪詢 (b)：不算失敗，worker 不受影響，再輪詢一次。啟動 (a) 在印出 run id 之前被結束：`timeout` | 「啟動呼叫在回報 run id 之前被結束，無法確認請求是否送出。**不會自動 retry**；確認限額後再重新 invoke。」 |
| pre-flight：`--diff` mode 過 binary + size filter 後 body 仍 whitespace-only（v0.2 第 4 類）| `target_invalid` | 「Target body 為空 after binary 與 size filter — verify there are real changes to review (uncommitted tracked changes, or untracked text files within 64KB each)。**不會自動 retry**、也不會發送空 prompt 給 Codex。」 |
| Step 4.1：profile 檔無法解析，或 `--auth` 的值不是 `chatgpt`／`api-key` | `profile_invalid` | 「Profile 無法解析：<profile_detail>。改好後重跑；`$codex-config` 可以看解析結果。沒有送出任何請求。」 |
| Step 4.1：登入方式是 `api-key` | `auth_unsupported` | 「這一版自帶的 codex-call 還沒有 API key 傳輸。把 `auth` 改回 `chatgpt`（或拿掉 `--auth api-key`）後重跑。**不會自動改用 ChatGPT 登入**。沒有送出任何請求。」 |
| native preflight：套件缺檔、不可執行或 hash mismatch | `package_corruption` | 「codex-pro 套件損壞。重新安裝 plugin。**不會自動 retry**。」 |
| native preflight：unsupported platform、缺 Swift 或 runtime unavailable | `runtime_unavailable` | 「Producer runtime 不可用。跑 $codex-setup 查看 remediation；consumer skills 仍可使用。**不會自動 retry**。」 |

native preflight failure 的 result body 必須另寫一行
`Runtime preflight detail: <sanitized detail>`，其值來自 `$CODEX_RUNTIME_DETAIL`。
寫入前把 CR／LF／TAB 改為空白、移除其他 control characters，並截到 500 個字元；
不得把未清理或未截斷的 detail 放進 YAML frontmatter。

Step 4.1 的兩類失敗（`profile_invalid`、`auth_unsupported`）發生在解析出 model 之前或送出之前：result file 的
`model` 與 `effort` 在 `profile_invalid` 時寫 `unresolved`、不寫 `profile_source`；body 另寫一行
`Profile detail: <profile_detail>`（清理方式與上一段的 detail 相同：CR／LF／TAB 改為空白、移除其他 control
characters、截到 500 個字元）。`api_key_missing`、`api_key_invalid`、`api_billing` 三個類別保留給 API key 傳輸
落地之後（#35），這一版不會出現。


**所有 failure 仍寫 result file**（讓 user 有 trace、可從 frontmatter `error` field 觀察 fail mode 頻率）、**所有 failure 都不 retry**（fail-fast circuit-breaker 紀律、避免 #306 token-burn）。**target_invalid 為 pre-flight class**（在 codex-call 之前 abort、保留 0 quota cost）、不像前 3 class 需 Codex round-trip 才知道。

## Result file structure（完整契約）

```
---
target: <diff | diff (pre-first-commit) | file:<path> | branch:<ref>>
model: <$MODEL resolved>          # profile 或 default gpt-5.6-sol
effort: <$EFFORT resolved>        # profile 或 default xhigh
timestamp: 2026-06-01T08:30:48+08:00
findings_count: <N>
profile_source: <default | global | project | mixed>  # v0.3 新增 optional; v0.2 file 無此 field 屬 valid
auth: <chatgpt>                   # 這次呼叫的登入方式（#35）；舊檔沒有此 field 屬 valid
error: <rate_limit | oauth_invalid | timeout | target_invalid | runtime_unavailable | package_corruption | profile_invalid | auth_unsupported>  # 僅 fail-fast 時出現
---

# Codex Review — <target descriptor>

## Summary

<one-paragraph overall assessment from Codex>

## Findings

### Finding 1: <severity> — <file>:<line>

<message>

**Suggestion:** <suggestion>

### Finding 2: <severity> — <file>:<line>

...
```

Fail-fast case：保留 frontmatter + 空 body 或單行 `Review aborted: <error description>`。
