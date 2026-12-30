# Profile Resolution Contract（EXTERNAL-CONSUMER CONTRACT，STABLE since 0.7.0，#7）

> 本檔 + [`defaults.json`](defaults.json) 是 codex-pro 治理層（model / effort / max_time）對外的**凍結契約**。外部 consumer（首例：`issue-driven-dev` 的 idd-verify codex leg，見 issue-driven-development#264）依此解析，**不**抄 producer skill 的 prose resolver。契約變更走 semver：欄位增刪 / 路徑變動 = breaking（major）；defaults 值變動（如 model 換代）= minor + `contract_version` 註記。前例：pai#20 → pai 2.18.0 的 STABLE args/return surface。

## 1. Defaults（single source = `defaults.json`）

機器可讀：[`references/defaults.json`](defaults.json)。欄位：

| Field | Type | 現值 | 語意 |
|-------|------|------|------|
| `model` | string | `gpt-5.6-sol` | codex-call `--model`；#3 裁決（backend-api 路徑 5.6 世代僅此名可用） |
| `effort` | string | `xhigh` | codex-call `--effort` |
| `max_time` | int | `600` | codex-call `--max-time`（秒，硬 HTTP timeout） |
| `auth` | string | `chatgpt` | 登入方式的預設值（2.0.0 起，#35）；另一個值是 `api-key`，見第 2 節 |
| `contract_version` | string | `2.0.0` | 本契約的 semver（consumer 可 gate）；1.1.0 新增角色表（第 5 節，#20）；1.2.0 新增角色 `proof-hard-ultrafast`（#32）；1.2.1 寫明角色名稱與欄位各只出現一次（第 5 節，#34）；**2.0.0**：project 層改為往上找到 repo 根（#19）、profile 改為嚴格解析（#18）、新增 `auth` 與 `api_key_helper`（#35），見第 2 節與第 6 節 |

**producer skills 的 prose 表（codex-review / codex-rescue / codex-adversarial-review / codex-batch / codex-config）是本檔的鏡像** — 分歧時以 `defaults.json` 為準。2.0.0 起，讀 profile 的五個 skill（review / rescue / adversarial-review / visual-xval / config）都經 [`resolve_profile.py`](resolve_profile.py) 讀 `defaults.json`，不再各自寫死預設值（#7 Expected 3、#18）。

## 2. Profile 層（使用者覆蓋）

| Layer | 路徑 | 優先序 |
|-------|------|--------|
| project | 從目前工作目錄往上到 repo 根（第一個含 `.git` 的目錄，含）之間，**最近的** `.codex-pro/profile.yaml`（2.0.0 起，#19）。不在任何 repo 裡時只看 `<cwd>/.codex-pro/profile.yaml` | 高（覆蓋 global）|
| global | `~/.codex-pro/profile.yaml` | 中 |
| defaults | `references/defaults.json` | 低（缺欄位時的 fallback）|

**解析順序**：per-field 取第一個有值的層（project > global > defaults）。缺檔 = 該層跳過（不是錯誤）。project 層找到的檔若與 global 是同一個檔（工作目錄就是家目錄），只算 global 一層。

**例外：`auth` 與 `api_key_helper` 只從 global 層讀**（#35）。哪個帳號付費是使用者的選擇，不是 repo 的選擇；project 層寫了這兩個欄位時照樣嚴格解析，但值不採用，解析器另外給一行說明。

**欄位**（2.0.0）：

| 欄位 | 格式 | 預設 | 備註 |
|---|---|---|---|
| `model` | `[A-Za-z0-9][A-Za-z0-9._:-]{0,63}` | `defaults.json` | |
| `effort` | 小寫英文字（1 到 20 個字母） | `defaults.json` | 值域由後端決定，本契約只檢查形狀 |
| `max_time` | 正整數（秒，最多 6 位數） | `defaults.json` | |
| `focus_default` | 一行、最多 200 字元、可留空 | 空 | codex-pro skill 專用，外部 consumer 可忽略 |
| `auth` | `chatgpt` 或 `api-key` | `chatgpt` | global only。codex-pro 不會自動切換登入方式；環境變數裡有 API key 不構成選擇 |
| `api_key_helper` | 一行、最多 500 字元、可留空 | 空 | global only。放「印出 key 的指令」，不是 key。codex-pro 不儲存 key；目前沒有任何 skill 執行它（傳輸等 parallel-ai-agents#112） |

**嚴格解析**（2.0.0 起，#18）：`profile.yaml` 是 UTF-8 文字，最大 64 KiB，一行只能是下列三種之一：

- 空行（只有空白）
- 整行註解：第一個字元是 `#`
- `key: value`：key 從第 0 欄開始，冒號後恰好一個空格，值的前後沒有多餘空白；值可留空的欄位寫 `key:`

其他一律是錯誤，解析**停下**，不修正、不略過那一行、不改用預設值：值加引號、值後面接註解（` #`）、不認得的 key、同一個檔裡重複的 key、不合上表格式的值、縮排、以及任何其他 YAML 語法（list、巢狀、`|`／`>` 區塊、anchor）。錯誤訊息是一行 `error=profile_invalid layer=<global|project> file=<檔> [line=<行號>] reason=<原因>`。codex-pro 的 producer 以失敗類別 `profile_invalid` 停下、不送出請求。自己解析的 consumer 應採同一套規則，或直接呼叫第 3 節的解析器；**不得**對同一個檔做比這寬鬆的解析（那正是兩個 consumer 對同一個檔得出不同值的來源）。

**結果檔的位置不跟著 profile 走**：producer 的結果檔仍寫在 `<cwd>/.codex-pro/`，`codex-status`／`codex-result` 也只看 `<cwd>/.codex-pro/`。從子目錄執行時，profile 取自上層、結果寫在子目錄。這是 2.0.0 明定的行為，不是遺漏：結果檔的位置不在本契約的穩定範圍內。

## 3. Consumer 端的解析範例（non-normative）

本契約規範的是「已知 codex-pro bundle root 後」的穩定相對路徑，不規範 host
如何發現或安裝 plugin。Consumer 應使用 active skill／plugin context 提供的絕對路徑，
不得掃描版本 cache 或從目前工作目錄猜測安裝位置。

Codex 原生 plugin 或 repo-local bundle 內的 skill，可從 Codex 提供的 active
`SKILL.md` 絕對位置設定 `SKILL_DIR`：

```bash
SKILL_DIR="/absolute/path/from/active-skill-context/skills/codex-review"
BUNDLE_ROOT=$(cd "$SKILL_DIR/../.." && pwd -P)
DEFAULTS="$BUNDLE_ROOT/references/defaults.json"
[ -f "$DEFAULTS" ] || { echo "codex-pro defaults missing: $DEFAULTS" >&2; exit 1; }
MODEL=$(python3 -I -B -X utf8 -c 'import json,sys; print(json.load(open(sys.argv[1], encoding="utf-8"))["model"])' "$DEFAULTS")
# 再依序疊 global 與 project 兩層的同名欄位（規則見第 2 節）
```

內嵌的 Python 請在程式之前加上 `-I -B`。`-I` 排除目前目錄與 `PYTHONPATH`，避免載入專案裡的同名模組。
`-B` 避免寫入位元組碼，`-X utf8` 讓不同語系下的輸出都使用 UTF-8。

執行腳本時也要保留這些旗標。以路徑啟動的 Python 仍可能透過 `PYTHONPATH` 載入專案的同名模組。

不想自己實作第 2 節的規則時，直接執行同一個 bundle 裡的解析器（2.0.0 起；只讀檔、只用 python3 標準函式庫、
不寫檔、不執行任何指令）：

```bash
python3 -I -B -X utf8 "$BUNDLE_ROOT/references/resolve_profile.py" --format json --relevant model,effort,max_time
# exit 0：stdout 是一個 JSON 物件（model、effort、max_time、focus_default、auth、api_key_helper、
#         profile_source、sources、notice、global、project）
# exit 3：profile 無效，stderr 是一行 error=profile_invalid …，stdout 沒有內容
# exit 2：defaults.json 缺少或無效
```

Claude Code plugin 內的 consumer 應使用 host 提供的 plugin root；外部 plugin 若要消費
本契約，則由其安裝／依賴層明確傳入 codex-pro root。掃描
`~/.claude/plugins/cache/` 不是本契約的一部分，也不保證跨版本正確。

## 4. Stability guarantees

- `defaults.json` 的路徑（`references/defaults.json` 相對 plugin root）、其欄位名、第 2 節的兩層路徑規則、欄位表、嚴格解析規則與 per-field 優先序、`resolve_profile.py` 的路徑與上列三個 exit code = **STABLE**，非 major 不動
- defaults **值**會隨治理決策變動（model 換代）— consumer 不應 pin 值，應 pin 契約
- executable（codex-call）**不在本 profile 解析契約內，也沒有任何穩定性保證**。它的旗標、
  輸出格式與錯誤字樣，codex-pro 不替它做任何保證。上游在釘選的那個 commit 已經有一份
  `references/codex-call-contract.md`（v1），但 PsychQuant/parallel-ai-agents#35 仍列為未結案的已知問題；
  codex-pro 不把那份檔當成已凍結的契約引用，等 #35 結案後本段才改為指向它。
  codex-pro 自己的兩種套件（Claude Code plugin 與 Codex 原生 bundle）都釘選同一份 bundled snapshot，
  來源與雜湊記在 `codex-call-provenance.json`、`THIRD_PARTY_NOTICES.md`，並只經完整性 wrapper
  `codex-pro-call` 執行（Claude Code plugin 在 `runtime/`，原生 bundle 在 `bin/`）；codex-pro 的 skill
  不依賴 PATH 上的 `codex-call`，所以 codex-pro 不宣告 parallel-ai-agents 的最低版本
- **自己呼叫 `codex-call` 的 external consumer 要自行負責三件事**（本檔的治理值不替你保證 executable）：
  1. **釘選**：以 commit 或內容雜湊（SHA-256）釘住你呼叫的那一份，不要執行「PATH 上剛好有的那一個」；
     升級是一次明確的改動，連同你用到的旗標一起複驗
  2. **啟動時先做 smoke check**：不連網、不讀 OAuth，確認檔案存在、可執行、雜湊相符，且 `--help` 列出你用到的
     每一個旗標（舊版會把不認得的旗標當成 prompt 吞掉）。`codex-pro-call --check` 是這種檢查的範例，
     它印出 `ok …` 或 `error=<class>`
  3. **失敗要分類並停下**：找不到或不能執行（runtime unavailable）、雜湊不符或缺檔（package corruption）、
     缺少需要的旗標（runtime unsupported）各自回報，不靜默退回別的 executable，也不重試
- 外部 consumer 不應從本檔推論 executable 的位置或穩定性

## 5. 角色表（`references/roles.yaml`，#20，1.1.0 起）

要的是「哪一種工作」而不是「哪個模型」時，consumer 依角色名稱讀這份表，自己不寫模型名。這裡是唯一決定某個角色用哪個模型的地方，要改就改這份表。

- 目前有三個角色：`default` 的 `model`、`effort`、`max_time` 就是 `defaults.json` 的頂層欄位，測試檢查兩者一致；`proof-hard` 給 Lean 證明，有 `model`、`effort`、`service_tier`；`proof-hard-ultrafast`（1.2.0 起，#32）是 `proof-hard` 換到 Ultrafast tier，`model` 與 `effort` 和 `proof-hard` 相同，測試檢查兩者一致。
- `service_tier` 目前用到的值是 `fast` 與 `ultrafast`。`codex-call` 把 `fast` 送成 `priority`，`ultrafast` 原樣送出；`codex exec` 的 `service_tier` 設定收同樣兩個名稱。
- `proof-hard-ultrafast` 要 consumer 自己的設定指名才會用到：Ultrafast 依帳號的方案開放，用量倍率也比 Fast 高。後端拒絕這個 tier 時，consumer 應停下報錯，不要退回別的 tier 或別的角色。
- 格式：角色名稱在第 0 欄，欄位縮排兩格，每行一個 `field: value`，欄位行不放註解。一個角色名稱在表裡只出現一次，一個欄位在一個角色裡只出現一次（1.2.1 起寫明，#34）；測試拒絕重複的角色或欄位。
- 只新增、不改名：第 4 節穩定的項目都不動，既有 consumer 不受影響。讀不到角色或缺欄位時，consumer 應停下報錯，不要退回別的模型。
- 這份表不經 `profile.yaml` 覆蓋：扁平解析器不能表達每個角色的欄位。#18 的決定是目前不支援 per-role 覆蓋，等 #17 的建議模組定案後再設計格式。臨時換一次，由 consumer 的旗標處理。

## 6. 從 1.x 升到 2.0.0

- **路徑**：只在 repo 根放 profile、從 repo 根執行的 consumer 不受影響。從子目錄執行時，1.x 會安靜地掉回 global／defaults，2.0.0 會採用上層的 profile。
- **解析**：1.x 會去掉值的引號、略過看不懂的行；2.0.0 遇到就停下。升級前把 `profile.yaml` 改成第 2 節的形式：拿掉引號（`focus_default: ""` 改成 `focus_default:`）、把值後面的註解移到自己的一行、刪掉不認得的 key。
- **欄位**：新增 `auth`、`api_key_helper`（global only）與 `defaults.json` 的 `auth`。不讀這些欄位的 consumer 不需要改，但自己解析 profile 時必須認得這兩個 key（否則依嚴格規則它們是「不認得的 key」）。
