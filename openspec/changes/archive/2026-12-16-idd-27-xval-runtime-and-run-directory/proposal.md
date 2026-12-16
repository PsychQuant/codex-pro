## Problem

issue #27：`codex-visual-xval` 的 `ask` 執行 run 目錄裡 `runtime.txt` 所寫的路徑（`--help` 探測與送出各一次），而那個檔不在帳本裡、是 skill 的 shell 寫的；run 目錄本身也沒有「屬於誰、誰能寫」的檢查。能寫進 run 目錄的另一個帳號可以讓使用者以自己的身分執行任意程式，預先建好的目錄也會被接管。

## Root Cause

要執行的程式由 run 目錄裡一個不受核對的檔決定；`--run` 的進入規則只擋 `..` 與 symlink。

## Proposed Solution

維護者的決定：A1 + B。

- A1（Modified `visual-xval`「Blind Codex judgment」「Sealed Claude answers」「Structured result file」）：`ask` 自己從 script 的安裝位置解析 runtime（自帶 wrapper 與它的 `--check`；有套件標記卻沒有 wrapper 是 `package_corruption`；沒有標記才用 PATH，而且只看絕對路徑）。skill 不再寫 `runtime.txt`、`runtime_error.txt`，「不是紀錄」的清單移除這兩項；結果檔不再從 `runtime_error.txt` 取錯誤類別。原生版不再注入 resolver。
- B（Modified `visual-xval`「Sealed Claude answers」）：run 目錄必須屬於目前帳號且 group／others 不可寫；放 run 的那一層目錄（以實際到達的位置判斷）必須屬於目前帳號或 root，others 可寫時要有 sticky bit。`init` 建的 run 目錄是 0700、途中的上層是 0755。3.9 的停止路徑重述同一條規則。
- 測試接縫：在 fixture 套件裡執行 scripts 的副本，wrapper 交給 stub；產品程式沒有測試用的設定或環境變數。

## Non-Goals

- 不保證使用者選的儲存位置安全：同一台機器上別的帳號能寫入更上層目錄時，檢查與使用之間仍有時間差（issue 的 Residue）。
- 不改結果檔的預設位置。

## Success Criteria

- run 目錄裡放一個指向別的程式的 `runtime.txt`，`ask` 不執行它。
- 別的帳號建的目錄、others 可寫的目錄與上層目錄都被拒絕，而且什麼都不寫。
- `tests/visual-xval.sh` 的 orchestrator 段落通過。

## Impact

- Affected code:
  - Modified: plugins/codex-pro/skills/codex-visual-xval/scripts/xval.py, plugins/codex-pro/skills/codex-visual-xval/scripts/run_files.py, plugins/codex-pro/skills/codex-visual-xval/scripts/result_file.py, plugins/codex-pro/skills/codex-visual-xval/SKILL.md, scripts/generate-codex-skills.sh, tests/visual-xval.sh, CHANGELOG.md，以及產生出的副本
  - New: (none)
  - Removed: (none)
- Affected specs: openspec/specs/visual-xval/spec.md
