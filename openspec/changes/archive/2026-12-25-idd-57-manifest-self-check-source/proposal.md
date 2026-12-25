## Why

issue #57：規格要求 `codex-setup` 自我檢查 plugin manifest，卻沒有說讀的是哪一份。#53 的錯誤就是讀了目前工作目錄的 manifest。修正後的行為只有 `tests/setup.sh` 記著，日後改測試時把舊行為帶回來，也不算違反規格。同一份規格還有一句話說 Claude Code 版保留原本的 PATH 查找，這句話在 #15 之後就不對了。

## What Changes

- 規格寫明：這項檢查讀正在執行的 plugin 自己的 manifest，目前工作目錄是哪裡都一樣。
- 規格寫明：檢查不從目前工作目錄或 `PYTHONPATH` 載入模組，也不在那裡寫入任何東西。
- 兩個 scenario 各附一個例子：專案本身是另一個 plugin，以及專案裡有與標準函式庫同名的模組。
- 「Codex setup reports bundled runtime readiness」裡過時的那一句改成現況：Claude Code 版從自己的目錄找自帶的 runtime，只有舊式鏡像才用 PATH 上的 `codex-call`。
- `tests/setup.sh` 裡已經在檢查這些 scenario 的測試加上標記。「All checks pass」的例子原本沒有測試，補一個。
- 「不寫入任何東西」改成比對檔案清單；`$codex-setup` 的 runtime 檢查改成執行產生的那一段，不再測複本。

## Non-Goals

- 不改 `codex-setup` 的行為，也不改 SKILL.md。
- 不改其他 skill 的 Python 呼叫方式，那是 issue #55。

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `setup`: 「Setup command produces structured readiness report」加上 manifest 自我檢查讀哪一份檔案；「Codex setup reports bundled runtime readiness」改正過時的一句。

## Impact

- Affected specs: `setup`
- Affected code:
  - Modified: tests/setup.sh, CHANGELOG.md
  - New: (none)
  - Removed: (none)
