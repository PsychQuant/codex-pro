## Why

issue #83：#68 之後，`codex-visual-xval` 在放大輪請求之前核對已登記的紀錄。還有兩種情況會先送出請求，之後 `adjudicate` 才拒絕整個 run，那一次請求就浪費了：沒有登記的紀錄（`sam` 被強制結束時留下的 `anchors.json`、`sam_frames.json`、`track.json`），以及第一輪之前已經不見或改過、但第一輪不讀的紀錄（例如 `init_attempt.json`）。

## What Changes

- 兩輪請求送出之前，都用 `adjudicate` 的規則核對 run 裡的每一筆紀錄。這一輪自己的 prompt 除外：它會重寫，沒有送出的請求留下的那一份不必保留。
- 規格把這條規則寫在「Blind Codex judgment」，「Zoom round」指過去。#68 的「沒有登記的檔案不擋放大輪」不再成立。
- SKILL.md 說明 `sam` 被強制結束之後怎麼復原。

## Non-Goals

- `sam` 不自己清掉上一次留下的檔案：由使用者看過訊息後刪除。
- `crops` 與 `seal --zoom` 不多做核對：它們不送出請求。

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `visual-xval`: 請求送出之前核對哪些紀錄。

## Impact

- Affected specs: `visual-xval`
- Affected code:
  - Modified: plugins/codex-pro/skills/codex-visual-xval/scripts/xval.py, plugins/codex-pro/skills/codex-visual-xval/SKILL.md, skills/codex-visual-xval/scripts/xval.py, skills/codex-visual-xval/SKILL.md, .codex/skills/codex-visual-xval/scripts/xval.py, .codex/skills/codex-visual-xval/SKILL.md, tests/visual-xval.sh, CHANGELOG.md
  - New: (none)
  - Removed: (none)
