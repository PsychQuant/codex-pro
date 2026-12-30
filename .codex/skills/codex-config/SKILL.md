---
name: codex-config
description: |
  顯示 codex-pro 已 resolve 的 profile 內容 — 列出 model / effort / max_time / focus_default / auth / api_key_helper 的當前值與來源（global / project / default）。
  Profile 來源兩 layer：global `~/.codex-pro/profile.yaml` + project（從目前目錄往上到 repo 根，最近的 `.codex-pro/profile.yaml`）、project per-field override global、missing field fall back hardcoded default；嚴格解析，檔案有錯就停下並指出檔案與行號。
  Read-only consumer category — 純檔案讀取、無 file mutation、不呼叫 Codex、stdout-only markdown table。
  與 setup / status / result / cancel 同 category；對 producer skills（review / rescue / adversarial-review）以及 batch exception 不互動。
  Trigger keywords: codex profile, codex config, codex-pro profile, show resolved profile, which model, which max-time
allowed-tools:
  - Bash
  - Read
---
<!-- GENERATED FILE — DO NOT EDIT.
     Source: plugins/codex-pro/skills/codex-config/SKILL.md
     Regenerate: scripts/generate-codex-skills.sh
     Drift is caught by tests/codex-skills-parity.sh -->

# $codex-config — Display Resolved Profile (read-only consumer)

讀 `~/.codex-pro/profile.yaml`（global layer）與 project layer（從目前工作目錄往上到 repo 根，最近的 `.codex-pro/profile.yaml`）、field-level merge、missing field 用 hardcoded default、輸出 markdown table + 2 行 profile file 存在性。解析由五個 skill 共用的 [`references/resolve_profile.py`](../../references/resolve_profile.py) 做（#18），本 skill 只負責顯示。本 skill 屬 **read-only consumer category**。

## 行為原則

本 skill 嚴守 codex-pro **read-only consumer category** 紀律：

- **無 Codex HTTP wrapper 呼叫**：不送 HTTPS request、不耗 Codex quota
- **無 Codex CLI subprocess**：完全不 spawn 任何 codex 相關 subprocess；`api_key_helper` 只顯示、**絕不執行**
- **無 file mutation**：**不建立** `~/.codex-pro/` 或 `<cwd>/.codex-pro/` 目錄、不寫任何 file、stdout-only
- **無外網 call**：純本機 file ops、純 Bash + Read + python3 parse
- **不互動 producer 邏輯**：不 simulate review / rescue / adversarial-review invocation、純 display profile state

與 producer skills 的 mutating-write category 對比、與 batch 的 mutating-exception category 對比、config 屬 **read-only consumer category** — 與 setup（環境檢查）+ status（list result files）+ result（display single result file）+ cancel（informational explainer）並列五件套。

## Step 1: Profile resolution algorithm

兩 layer profile load + field-level merge + hardcoded fallback：

```
Layer 1 (global) :  ~/.codex-pro/profile.yaml                      ← optional
Layer 2 (project):  最近的 .codex-pro/profile.yaml                 ← optional, 較高優先
                    （從 <cwd> 往上找到 repo 根為止；不在 repo 裡時只看 <cwd>）

Resolution per field:
  if field in project_layer → source = project, value = project_layer[field]
  elif field in global_layer → source = global, value = global_layer[field]
  else                       → source = (default), value = HARDCODED_DEFAULT[field]

例外：auth 與 api_key_helper 只從 global layer 讀；project layer 寫了會被忽略，並印出一行 Notice。
```

**Lazy resolution per invocation** — 每次跑 skill 都重讀 profile、user edit profile 後立即生效、不 cache。Missing file 視為 empty layer（不 error）。

**嚴格解析（#18）**：一行只能是空行、以 `#` 開頭的整行註解，或 `key: value`（冒號後一個空格、不縮排）。下列任何一種都讓解析停下，不輸出表格，改印一行 `error=profile_invalid layer=<global|project> file=<檔> line=<行號> reason=<原因>`：

- 值加了引號（`model: "gpt-5.6-sol"`）
- 值後面接註解（`model: gpt-5.6-sol # note`）
- 不認得的 key、同一個檔裡重複的 key
- 值不合欄位格式（例如 `max_time: abc`、`auth: apikey`）
- YAML 的其他語法（縮排、list、`|` 區塊等）

不修正、不略過、不改用預設值：送出一個壞掉的值，或安靜地掉回預設，都比停下來糟。producer skills 遇到同樣的檔會以 `profile_invalid` 停下、不送出請求。

## Step 2: Schema — 6 fields

| Field | 格式 | Hardcoded default | 誰使用 |
|---|---|---|---|
<!-- 本表為鏡像；single source = references/defaults.json（#7 EXTERNAL-CONSUMER CONTRACT，profile-contract.md）-->
| `model` | model 名稱（英數與 `. _ : -`，最多 64 字元） | `gpt-5.6-sol` | review / rescue / adversarial-review / visual-xval |
| `effort` | 小寫英文字 | `xhigh` | review / rescue / adversarial-review / visual-xval |
| `max_time` | 正整數（秒） | `600` | review / rescue / adversarial-review / visual-xval |
| `focus_default` | 一行、最多 200 字元、可留空 | 空 | adversarial-review only（review / rescue 忽略） |
| `auth` | `chatgpt` 或 `api-key`；**global only** | `chatgpt` | 四個 producer（#35；`api-key` 的傳輸尚未落地，選了會以 `auth_unsupported` 停下） |
| `api_key_helper` | 一行、最多 500 字元；**global only** | 空 | 保留給 API key 傳輸（#35）；目前沒有任何 skill 執行它 |

`max_findings` / `sandbox` 等 Constraint #5 列出但尚未收（max_findings 會 conflict review「findings_count uncapped」承諾、sandbox 屬 batch 範疇；留 future cycle）。per-role 的 profile 覆寫目前不支援（#18 的決定，等 #17 的建議模組）。

## Step 3: Output format

stdout-only markdown table、6 row（schema 固定）+ 2 informational line：

```
| field          | resolved value          | source              |
| -------------- | ----------------------- | ------------------- |
| model          | gpt-5.6-sol             | (default)           |
| effort         | xhigh                   | (default)           |
| max_time       | 1200                    | project             |
| focus_default  | security                | global              |
| auth           | chatgpt                 | (default)           |
| api_key_helper |                         | (default)           |

Global profile:  ~/.codex-pro/profile.yaml (exists)
Project profile: ../.codex-pro/profile.yaml (exists)
```

`source` enum 值：`(default)` / `global` / `project`。Table column 順序固定為 `field | resolved value | source`、row 順序固定為 `model` → `effort` → `max_time` → `focus_default` → `auth` → `api_key_helper`。

兩 informational line 顯示兩 layer 的 profile file 是否存在。Project 那一行印出**實際找到的檔**（相對目前目錄，例如 `../.codex-pro/profile.yaml`）；沒找到時印 `.codex-pro/profile.yaml (does not exist; looked from the working directory up to <目錄>)`，所以從子目錄執行時看得出它找過哪裡（#19）。project layer 寫了 `auth` 或 `api_key_helper` 時多一行 `Notice:`。

任何 argument 都 silently ignored — skill 仍 display profile（與 cancel skill informational-only convention 對齊）。profile 檔有錯時印出 `error=profile_invalid …` 那一行並告訴使用者要改哪個檔的哪一行。

## Step 4: Run the shared resolver

Codex 載入本 skill 時會提供 active `SKILL.md` 的絕對路徑，以該路徑的目錄設定 `SKILL_DIR`（不得從目前工作目錄猜測），然後執行：

```bash
python3 -I -B -X utf8 "$SKILL_DIR/../../references/resolve_profile.py" --format table
```

關鍵：

- **不依賴 PyYAML**：解析器只用 python3 標準函式庫
- **No write operations**：純讀 + stdout print；read-only invariant
- **Lazy per invocation**：每次跑都重 read、user edit profile 後 immediate effect
- **單一實作**：producer skills 用同一個檔的 `--format lines`／`--format json`，所以這裡顯示的就是它們會用的值

## Step 5: 設定登入方式（只印出要加的行）

本 skill 不寫任何檔。使用者要改登入方式時，告訴他們把下面的行加進 **`~/.codex-pro/profile.yaml`**（global；project profile 裡的 `auth` 不會被採用），由他們自己編輯：

```yaml
auth: api-key
```

要改回 ChatGPT 登入就把那一行改成 `auth: chatgpt` 或刪掉。同時要說明：

- 兩種登入方式並存，預設是 ChatGPT 登入；**不會自動切換**，環境裡有 `OPENAI_API_KEY`／`CODEX_API_KEY` 也不會讓 skill 改走 API key
- **codex-pro 不儲存 API key**：profile 裡不能放 key。`api_key_helper` 放的是「印出 key 的指令」，不是 key 本身
- 這一版自帶的 runtime 還沒有 API key 傳輸（等上游 parallel-ai-agents#112）；現在選 `api-key`，producer skills 會以 `auth_unsupported` 停下、不送出請求，也不會退回 ChatGPT 登入

## 與 setup / status / result / cancel 的對比

| 面向 | `$codex-setup` | `$codex-status` | `$codex-result` | `$codex-cancel` | `$codex-config` |
|---|---|---|---|---|---|
| Mental model | 環境檢查 | list result files | display single file | informational only | display profile |
| 讀什麼 | `~/.codex/auth.json` + 自帶的 producer runtime | `.codex-pro/*.md` | 特定 `.codex-pro/<skill>-<ts>.md` | 無檔依賴 | `~/.codex-pro/profile.yaml` + `.codex-pro/profile.yaml` |
| Argument | 無 | optional `--skill <name>` filter | 位置 / `--latest [<skill>]` 三 mode | 零 argument | 零 argument |
| Output | env check result | markdown table summary | verbatim file content | static explainer + 3 remediation | markdown table + 2 行 file 存在性 |
| File mutation | 無 | 無 | 無 | 無 | 無 |

五 skill 同屬 codex-pro **read-only consumer category** — 與 review / rescue / adversarial-review 的 mutating producer 對比、與 batch 的 mutating exception 對比。Config 是 read-only category 內最新成員（v0.5）、補 Constraint #5「Profile-based config」部分落地（model / effort / max_time / focus_default 4 fields；max_findings + sandbox 留 future cycle）。

## Sample profile.yaml

User 自己建立 profile file（skill 不會自動建立目錄或檔案）。先建立 `~/.codex-pro/` 目錄（global）或 `<repo>/.codex-pro/` 目錄（project），再寫入 `profile.yaml`。

Global profile（per-user、適用每個 codex-pro project，除非 project 覆蓋）：`~/.codex-pro/profile.yaml`

```yaml
# 整行註解可以；值不加引號、後面不接註解
model: gpt-5.6-sol
effort: xhigh
max_time: 600
focus_default:
```

Project profile（per-repo、優先於 global；從 repo 內任何子目錄執行都找得到，子目錄自己的 `.codex-pro/profile.yaml` 更近、會優先）：`<repo>/.codex-pro/profile.yaml`

```yaml
max_time: 1200
focus_default: security
```

> Note: `.codex-pro/` 在 codex-pro repos 預設 gitignored。若要與 team 分享 project profile、un-gitignore 或 commit 到非 ignored path。

跑 `$codex-config` 即顯示 resolved value 與 per-field source。
