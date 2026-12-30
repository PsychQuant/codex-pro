---
name: codex-setup
description: |
  驗證 codex-pro 環境是否就緒 — 檢查 Codex OAuth token、自帶的 producer runtime、plugin manifest，並另外回報 visual-xval 的前置需求。
  Use when: 使用者輸入 /codex-pro:codex-setup、第一次使用 codex-pro、診斷其他 /codex-pro:* command 失敗時。
  輸出 4 欄 markdown readiness report（Check / Status / Detail / Remediation）。純 read-only — 不修改任何環境或設定。
  Trigger keywords: verify codex-pro environment, check codex setup, codex-pro readiness, codex 環境檢查
allowed-tools:
  - Bash
  - Read
---

# /codex-pro:codex-setup — 環境就緒檢查

驗證 codex-pro plugin 執行所需的環境前提是否就緒，以結構化 markdown 表格回報每項檢查的狀態與修復指引。

## 行為原則

- **純 read-only**：不執行任何 mutating 行為。不 mkdir、不 touch、不裝 codex CLI、不呼叫 `codex login`、不修改 PATH、不寫任何檔案。
- **回報而非修復**：所有「缺失項」只輸出 Remediation 文字告訴使用者該執行什麼，由使用者自行決定是否執行。

## 執行流程

按順序執行以下五項檢查、收集每項結果，最後依「Readiness Report 輸出」一節組裝成 4 欄 markdown 表格回傳給使用者。任何一項檢查腳本都嚴格僅讀取資訊、不修改任何狀態。

### Check 1: OAuth token

執行以下純 read-only Bash（用 `test`、`stat`，不寫檔）：

```bash
if [ -r "$HOME/.codex/auth.json" ]; then
  mode=$(stat -c '%a' "$HOME/.codex/auth.json" 2>/dev/null || stat -f '%OLp' "$HOME/.codex/auth.json" 2>/dev/null)
  echo "readable mode=$mode"
elif [ -e "$HOME/.codex/auth.json" ]; then
  echo "exists_but_not_readable"
else
  echo "missing"
fi
```

依輸出決定該列的 Status / Detail / Remediation：

| 輸出 | Status | Detail | Remediation |
|------|--------|--------|-------------|
| `readable mode=600` | ✓ | ``~/.codex/auth.json` 存在 (mode 600)` | N/A |
| `readable mode=<其他>` | ⚠ | ``~/.codex/auth.json` 存在 (mode <X>)，建議 0600` | `chmod 600 ~/.codex/auth.json` |
| `exists_but_not_readable` | ✗ | `OAuth token 檔存在但目前帳號無讀取權限` | `chmod u+r ~/.codex/auth.json` |
| `missing` | ✗ | `OAuth token 檔（~/.codex/auth.json）不存在` | 執行 `codex login` 完成 ChatGPT OAuth 流程後再試 |

### Check 2: Codex producer runtime

Claude Code 載入本 skill 時會顯示本 skill 的 base directory。先以該實際路徑
設定 `SKILL_DIR`，不得從目前工作目錄推測，再執行以下純 read-only Bash：

```bash
if [ -n "${SKILL_DIR:-}" ] && [ -f "$SKILL_DIR/SKILL.md" ]; then
  BUNDLE_ROOT="$(cd "$SKILL_DIR/../.." && pwd -P)"
else
  BUNDLE_ROOT=""
fi
wrapper="$BUNDLE_ROOT/runtime/codex-pro-call"

if [ -z "$BUNDLE_ROOT" ]; then
  echo "skill directory not found path=${SKILL_DIR:-}"
elif [ ! -L "$BUNDLE_ROOT/runtime" ] && [ -d "$BUNDLE_ROOT/runtime" ] && [ ! -L "$wrapper" ] && [ -f "$wrapper" ] && [ -x "$wrapper" ]; then
  wrapper_status=0
  wrapper_output=$("$wrapper" --check 2>&1) || wrapper_status=$?
  if [ "$wrapper_status" -eq 0 ]; then
    echo "bundled path=$wrapper $wrapper_output"
  else
    case "$wrapper_output" in
      error=unsupported_platform*|error=swift_missing*)
        echo "unavailable source=bundled $wrapper_output"
        ;;
      *)
        echo "package corruption source=bundled $wrapper_output"
        ;;
    esac
  fi
elif [ -e "$BUNDLE_ROOT/.claude-plugin/plugin.json" ] \
    || [ -L "$BUNDLE_ROOT/.claude-plugin/plugin.json" ]; then
  echo "package corruption path=$wrapper error=wrapper_missing_or_not_executable"
elif legacy_codex_call=$(command -v codex-call 2>/dev/null); then
  echo "legacy PATH fallback path=$legacy_codex_call"
else
  echo "unavailable error=runtime_unavailable"
fi
```

`--check` 不執行 runtime snapshot、不讀取或修改 OAuth，也不存取網路。依輸出判定：

| 輸出 | Producer Status | Detail | Remediation |
|------|-----------------|--------|-------------|
| `bundled path=... ok runtime=...` | ✓ | bundled runtime、Swift 與 SHA-256 完整 | N/A |
| `legacy PATH fallback path=...` | ⚠ | 沒有 plugin manifest 的舊式副本透過 PATH 相容 | 更新或重新安裝 codex-pro plugin |
| `package corruption ...` | ✗ | 套件缺檔、權限或完整性驗證失敗 | 重新安裝 codex-pro plugin；不得改走 PATH |
| `unavailable ... error=unsupported_platform` | ✗ | producer 僅支援 macOS | consumer skills 仍可使用 |
| `unavailable ... error=swift_missing` | ✗ | 找不到可執行的 Swift compiler | 安裝或修復 Xcode Command Line Tools |
| `unavailable error=runtime_unavailable` | ✗ | 無 bundled runtime，也無 legacy PATH 相容路徑 | 更新或重新安裝 codex-pro |
| `skill directory not found path=...` | ✗ | 找不到本 skill 的目錄，runtime 沒有檢查，也沒有使用 PATH 上的 `codex-call` | 把 `SKILL_DIR` 設成本 skill 的目錄，再執行這一段 |

> codex-pro 自帶 `codex-call`（`runtime/codex-pro-call` 驗過雜湊才執行 `runtime/codex-call`），不需要另外安裝
> `parallel-ai-agents`，也不使用 PATH 上的 `codex-call`（#15）。runtime 放在 `runtime/` 而不是 `bin/`：Claude Code
> 會把 plugin 的 `bin/` 加進 PATH，放進去會蓋掉其他 plugin 的同名指令。
>
> producer（review、adversarial-review、rescue、visual-xval）需要 macOS 與 Xcode Command Line
> Tools Swift；consumer（`/codex-pro:codex-status`、`/codex-pro:codex-result`、`/codex-pro:codex-config`、
> `/codex-pro:codex-cancel`）只讀本機檔案，在 producer unavailable 時仍可使用。

### Check 3: Plugin manifest self-check

執行以下純 read-only Bash 解析 plugin 自身 manifest（`python3` 只 parse JSON、不寫檔）。
Claude Code 載入 skill 時，plugin 根目錄變數只有一字不差的寫法會被替換：錢字號加大括號，大括號裡只有變數名稱。
大括號裡多了任何東西（例如預設值的 `:-`），或是沒有大括號，都會原樣留下，
而執行這段的 shell 沒有這個變數：有預設值的寫法會改讀預設值指的目錄，沒有預設值的會從檔案系統的根目錄找起，
兩種都讀不到這個 plugin 的 manifest，所以這裡只用那個寫法（#53）。
`python3` 加上 `-I -B`：不從目前工作目錄與 `PYTHON*` 環境變數載入模組，也不寫 `__pycache__`，
專案裡若有 `json.py` 之類與標準函式庫同名的檔案，不會被載入，也不會留下檔案。
`-X utf8` 讓讀 manifest 與印出路徑都用 UTF-8，和 locale 無關：

```bash
plugin_root="${CLAUDE_PLUGIN_ROOT}"
manifest="$plugin_root/.claude-plugin/plugin.json"

if [ ! -r "$manifest" ]; then
  echo "not_found path=$manifest"
elif ! python3 -I -B -c '' >/dev/null 2>&1; then
  echo "python_missing path=$manifest"
else
  python3 -I -B -X utf8 - "$manifest" <<'PY'
import json, sys
path = sys.argv[1]
try:
    d = json.load(open(path, encoding="utf-8"))
    print(f"ok name={d.get('name','?')} version={d.get('version','?')} path={path}")
except json.JSONDecodeError as e:
    print(f"parse_error: line {e.lineno} col {e.colno}: {e.msg} (path={path})")
except Exception as e:
    print(f"parse_error: {type(e).__name__}: {e} (path={path})")
PY
fi
```

依輸出決定該列的 Status / Detail / Remediation：

| 輸出 | Status | Detail | Remediation |
|------|--------|--------|-------------|
| `ok name=codex-pro version=<v> path=...` | ✓ | `.claude-plugin/plugin.json` 解析成功（`codex-pro` v<v>） | N/A |
| `ok name=<其他>` | ⚠ | manifest 解析成功但 name 非 `codex-pro` | 確認 plugin 安裝來源是否正確 |
| `not_found path=...` | ✗ | 找不到 manifest（`.claude-plugin/plugin.json`） | 確認 plugin 目錄結構完整、重新安裝 plugin |
| `python_missing path=...` | ⚠ | 找到 manifest，但找不到或無法執行 `python3` | 執行 `python3 --version` 查看錯誤訊息。若 macOS 提示缺少 Xcode Command Line Tools，執行 `xcode-select --install` |
| `parse_error: ...` | ✗ | 顯示 parse error 訊息（含行列號）| 檢查 manifest JSON syntax；若 plugin 由 marketplace 安裝，重新跑 `/plugin update codex-pro` |

### Check 4: visual-xval 前置需求

`/codex-pro:codex-visual-xval` 比其他 producer 多幾項需求。這一項**不影響其他檢查的總結**：其他 skill 不需要它們，
缺項只表示 visual-xval 不能用。執行以下純 read-only Bash（只印版本、只查檔案是否存在，不載入 SAM 模型）：

```bash
if py_version=$(python3 -I -B -c 'import sys; print("%d.%d" % sys.version_info[:2])' 2>/dev/null); then
  case "$py_version" in
    2.*|3.[0-9]) echo "python old version=$py_version" ;;
    *) echo "python ok version=$py_version" ;;
  esac
else
  echo "python missing"
fi

if ! command -v sips >/dev/null 2>&1; then
  echo "sips missing"
elif [ ! -r "/System/Library/ColorSync/Profiles/sRGB Profile.icc" ]; then
  echo "sips no_srgb_profile"
else
  echo "sips ok"
fi

if [ -x "$HOME/.codex-pro/sam-env/bin/python" ]; then
  echo "sam installed"
else
  echo "sam not_installed"
fi
```

`--image`（送圖）依 Check 2 的輸出判定，不另外執行 bundled runtime：

- Check 2 是 `bundled ...`：自帶的快照支援 `--image`，完整性檢查通過就涵蓋這一項，記為 `image ok`。
- Check 2 是 `legacy PATH fallback path=<path>`：PATH 上的版本不一定支援，執行以下指令問程式自己：

  ```bash
  if image_help=$(codex-call --help </dev/null 2>/dev/null); then
    case "$image_help" in
      *--image*) echo "image ok" ;;
      *) echo "image unsupported" ;;
    esac
  else
    echo "image help_failed exit=$?"
  fi
  ```

- Check 2 是其他結果：記為 `image unavailable`（producer runtime 本身不可用）。

缺項的說法：

| 輸出 | 缺項說明 |
|------|----------|
| `python old version=<v>` | `python3` 是 <v>，需要 3.10 以上（macOS 內建的 `/usr/bin/python3` 是 3.9）；安裝 3.10 以上並放在 PATH 前面 |
| `python missing` | 找不到或無法執行 `python3`。執行 `python3 --version` 查看錯誤訊息。若 macOS 提示缺少 Xcode Command Line Tools，執行 `xcode-select --install` |
| `sips missing` | 沒有 `sips`（macOS 內建工具） |
| `sips no_srgb_profile` | 找不到系統的 sRGB 色彩描述檔 |
| `image unsupported` | PATH 上的 `codex-call` 不支援 `--image`；更新或重新安裝 codex-pro plugin 以使用自帶的 runtime |
| `image help_failed exit=<n>` | PATH 上的 `codex-call --help` 執行失敗（結束碼 <n>），無法確認是否支援 `--image`。直接執行該指令查看錯誤訊息 |
| `image unavailable` | producer runtime 不可用（見 Producer runtime 一列） |

SAM 2.1 是選用的，`sam not_installed` **不算缺項**。

### Check 5: 登入方式（#35）

codex-pro 支援兩種登入方式：ChatGPT 登入（預設，Check 1 檢查的就是它的 token 檔）與 OpenAI API key（由 global
profile 的 `auth: api-key` 或 producer 的 `--auth api-key` 明確選擇）。本檢查只回報目前選的是哪一種，**不讀、不印
任何 key，也不執行 `api_key_helper`**。`SKILL_DIR` 與 Check 2 相同。

```bash
ROUTE_STATUS=0
ROUTE_LINES=$(python3 -I -B -X utf8 "$SKILL_DIR/../../references/resolve_profile.py" --format lines 2>&1) || ROUTE_STATUS=$?
if [ "$ROUTE_STATUS" -eq 0 ]; then
  printf 'route=%s\n' "$(printf '%s\n' "$ROUTE_LINES" | sed -n 5p)"
else
  printf 'route=unresolved\n%s\n' "$ROUTE_LINES"
fi
if [ -n "${OPENAI_API_KEY:-}" ] || [ -n "${CODEX_API_KEY:-}" ]; then
  echo "api_key_env=set"
else
  echo "api_key_env=unset"
fi
```

| 輸出 | 報告裡的那一行 |
|---|---|
| `route=chatgpt` | `Sign-in: ChatGPT（預設；狀態見 OAuth token 一列）. API key: 未選用.` |
| `route=api-key` | `Sign-in: API key（global profile 選用）. 這一版自帶的 codex-call 還沒有 API key 傳輸，producer skills 會以 auth_unsupported 停下、不會改用 ChatGPT 登入；把 ~/.codex-pro/profile.yaml 的 auth 改回 chatgpt 即可.` |
| `route=unresolved`，第二行以 `error=profile_invalid` 開頭 | `Sign-in: 無法判定 — profile 無法解析（<第二行原樣>）；producer skills 會以 profile_invalid 停下.` |
| `route=unresolved`，第二行是別的內容或沒有第二行 | `Sign-in: 無法判定 — 找不到或無法執行 python3（<第二行原樣>）；producer skills 也讀不到 profile.` |
| `api_key_env=set` 而且 route 是 `chatgpt` | 多一行 `環境裡有 OPENAI_API_KEY 或 CODEX_API_KEY；它不會讓 codex-pro 改走 API key，要用得明確選擇.` |

## Readiness Report 輸出

五項檢查完成後，把前三項的 Status / Detail / Remediation 組裝成 4 欄 markdown 表格直接回傳給使用者：

```
| Check | Status | Detail | Remediation |
|-------|--------|--------|-------------|
| OAuth token | <Check 1 Status> | <Check 1 Detail> | <Check 1 Remediation 或 N/A> |
| Producer runtime | <Check 2 Producer Status> | <Check 2 Detail> | <Check 2 Remediation 或 N/A> |
| Plugin manifest | <Check 3 Status> | <Check 3 Detail> | <Check 3 Remediation 或 N/A> |
```

表格後空一行，依以下規則輸出總結句：

- 三項 Status 皆為 ✓ → `All checks passed — codex-pro ready.`
- 有任何 ✗ 或 ⚠ → `N check(s) need attention — see Remediation column above.`（其中 N = 非 ✓ 的列數）

再空一行，另外輸出 visual-xval 的兩行。它們不計入上面的 N，也不改變總結句：

- Check 4 沒有缺項 → `visual-xval: available.`
- 有缺項 → `visual-xval: unavailable — <每一個缺項的說明，以「；」分隔>.`（其他 skill 不受影響）
- `sam installed` → `SAM 2.1: installed.`
- `sam not_installed` → `SAM 2.1: 未安裝，visual-xval 首次使用時會先徵求同意。`

最後輸出 Check 5 的那一行（或兩行）。它們同樣不計入 N。

### 完整輸出範例（全綠路徑）

```
| Check | Status | Detail | Remediation |
|-------|--------|--------|-------------|
| OAuth token | ✓ | `~/.codex/auth.json` 存在 (mode 600) | N/A |
| Producer runtime | ✓ | bundled runtime、Swift 與 SHA-256 完整 | N/A |
| Plugin manifest | ✓ | `.claude-plugin/plugin.json` 解析成功（codex-pro v0.1.0） | N/A |

All checks passed — codex-pro ready.

visual-xval: available.
SAM 2.1: 未安裝，visual-xval 首次使用時會先徵求同意。
Sign-in: ChatGPT（預設；狀態見 OAuth token 一列）. API key: 未選用.
```

### 完整輸出範例（缺 OAuth token、python3 是 3.9）

```
| Check | Status | Detail | Remediation |
|-------|--------|--------|-------------|
| OAuth token | ✗ | OAuth token 檔（~/.codex/auth.json）不存在 | 執行 `codex login` 完成 ChatGPT OAuth 流程後再試 |
| Producer runtime | ✓ | bundled runtime、Swift 與 SHA-256 完整 | N/A |
| Plugin manifest | ✓ | `.claude-plugin/plugin.json` 解析成功（codex-pro v0.1.0） | N/A |

1 check(s) need attention — see Remediation column above.

visual-xval: unavailable — `python3` 是 3.9，需要 3.10 以上（macOS 內建的 `/usr/bin/python3` 是 3.9）；安裝 3.10 以上並放在 PATH 前面.
SAM 2.1: 未安裝，visual-xval 首次使用時會先徵求同意。
Sign-in: ChatGPT（預設；狀態見 OAuth token 一列）. API key: 未選用.
```

## 結束時的約束

不論結果如何，**絕對不要**：

- 替使用者執行 `codex login`、`chmod`、`npm install` 或任何修復步驟
- 寫入、修改、刪除任何檔案（含 `~/.codex/`、`~/.codex-pro/`、`PATH`、plugin 內檔）
- 嘗試重新安裝 plugin、安裝 Python 或 SAM

使用者讀完 readiness report 後自行決定下一步。
