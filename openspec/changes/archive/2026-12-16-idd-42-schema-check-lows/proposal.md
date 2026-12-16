## Problem

issue #42：#24 第 6 輪 verify 留下九項 LOW／INFO。案例表檢查放過沒有外側 `|` 的列、被空行切開的表、與表頭欄數不同的分隔線；`codex_plugin_schema.py ""` 檢查目前目錄而不是回 64；gate 計數表沒有與測試的 stub 清單比對；gate 忽略 repo-root 引數時測試抓不到；marketplace entry 缺 `name`／`source`／`policy` 與本 repo 沒用到的欄位的型別錯誤沒有案例；被移除的 Codex validator 會擋的 placeholder 文字沒有對應檢查；exit 3 的 import 探測會在 `tests/lib/` 留下 `__pycache__`；重複 key 的訊息用 `repr`；兩個 trace block 列了那些 change 沒動過的 `tests/run.sh`。

## Root Cause

前六輪逐輪補洞，這九項被判定不擋 merge 而延後。

## Proposed Solution

- Modified capability：`tests`（requirement「Native plugin static contract test」）。九項逐一處理，沒有一項放棄：
  1. 案例表讀取器改成一個函式，嚴格判定三種格式錯誤，並用三個 fixture 檢查讀取器本身。
  2. 空的 repo-root 引數回 64。
  3. gate 計數表與測試的 stub 清單比對。
  4. 用真的檢查對一份壞掉的副本跑 gate，預期多一個失敗。
  5. 補三個缺欄位案例；型別錯誤由檢查自己的 `*_FIELDS` 表產生，每個欄位一個。
  6. placeholder：釘選的上游文件沒有這條規則，所以不放進 schema 檢查，改在 `tests/codex-plugin.sh` 檢查兩份 manifest 沒有 `[TODO`。
  7. import 探測加 `-B`。
  8. 重複 key 用與其他欄位相同的 JSON 跳脫。
  9. 兩個 trace block 拿掉 `tests/run.sh`。

## Non-Goals

- 不改釘選的上游 commit，不改其他 requirement。

## Success Criteria

- `bash tests/codex-plugin.sh` 全部通過。

## Impact

- Affected code:
  - Modified: tests/codex-plugin.sh, tests/lib/codex_plugin_schema.py, CHANGELOG.md
  - New: (none)
  - Removed: (none)
- Affected specs: openspec/specs/tests/spec.md
