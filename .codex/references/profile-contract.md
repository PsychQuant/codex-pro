# Profile Resolution Contract（EXTERNAL-CONSUMER CONTRACT，STABLE since 0.7.0，#7）

> 本檔 + [`defaults.json`](defaults.json) 是 codex-pro 治理層（model / effort / max_time）對外的**凍結契約**。外部 consumer（首例：`issue-driven-dev` 的 idd-verify codex leg，見 issue-driven-development#264）依此解析，**不**抄 producer skill 的 prose resolver。契約變更走 semver：欄位增刪 / 路徑變動 = breaking（major）；defaults 值變動（如 model 換代）= minor + `contract_version` 註記。前例：pai#20 → pai 2.18.0 的 STABLE args/return surface。

## 1. Defaults（single source = `defaults.json`）

機器可讀：[`references/defaults.json`](defaults.json)。欄位：

| Field | Type | 現值 | 語意 |
|-------|------|------|------|
| `model` | string | `gpt-5.6-sol` | codex-call `--model`；#3 裁決（backend-api 路徑 5.6 世代僅此名可用） |
| `effort` | string | `xhigh` | codex-call `--effort` |
| `max_time` | int | `600` | codex-call `--max-time`（秒，硬 HTTP timeout） |
| `contract_version` | string | `1.2.1` | 本契約的 semver（consumer 可 gate）；1.1.0 新增角色表（第 5 節，#20）；1.2.0 新增角色 `proof-hard-ultrafast`（#32）；1.2.1 寫明角色名稱與欄位各只出現一次（第 5 節，#34） |

**producer skills 的 prose 表（codex-review / codex-rescue / codex-adversarial-review / codex-batch / codex-config）是本檔的鏡像** — 分歧時以 `defaults.json` 為準。（skills 全面改讀檔屬 follow-up，見 #7 Expected 3。）

## 2. Profile 層（使用者覆蓋）

| Layer | 路徑 | 優先序 |
|-------|------|--------|
| project | `<cwd>/.codex-pro/profile.yaml` | 高（覆蓋 global）|
| global | `~/.codex-pro/profile.yaml` | 中 |
| defaults | `references/defaults.json` | 低（缺欄位時的 fallback）|

**解析順序**：per-field 取第一個有值的層（project > global > defaults）。`profile.yaml` 是扁平 YAML（無巢狀），可解析欄位：`model` / `effort` / `max_time` / `focus_default`（最後者為 codex-pro skill 專用，外部 consumer 可忽略）。缺檔 = 該層跳過（不是錯誤）；欄位值非法（如 effort 不在 codex 支援值域）由 consumer 端自行 fail-loud——本契約不定義 consumer 的錯誤策略。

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
MODEL=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1], encoding="utf-8"))["model"])' "$DEFAULTS")
# 再依序疊 ~/.codex-pro/profile.yaml 與 ./.codex-pro/profile.yaml 的同名欄位（若存在）
```

Claude Code plugin 內的 consumer 應使用 host 提供的 plugin root；外部 plugin 若要消費
本契約，則由其安裝／依賴層明確傳入 codex-pro root。掃描
`~/.claude/plugins/cache/` 不是本契約的一部分，也不保證跨版本正確。

## 4. Stability guarantees

- `defaults.json` 的路徑（`references/defaults.json` 相對 plugin root）、四個欄位名、profile.yaml 兩層路徑與 per-field 優先序 = **STABLE**，非 major 不動
- defaults **值**會隨治理決策變動（model 換代）— consumer 不應 pin 值，應 pin 契約
- executable（codex-call）**不在本 profile 解析契約內，也沒有任何穩定性保證**。它的旗標、
  輸出格式與錯誤字樣目前沒有凍結的外部契約（PsychQuant/parallel-ai-agents#35 追蹤；那裡定案後本段改為指向它）。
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
- 這份表不經 `profile.yaml` 覆蓋：扁平解析器不能表達每個角色的欄位，覆蓋機制等 #18 決定。臨時換一次，由 consumer 的旗標處理。
