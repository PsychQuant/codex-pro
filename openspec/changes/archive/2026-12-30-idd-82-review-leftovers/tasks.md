## 1. 使用者看得到的缺陷

- [x] 1.1 Requirement「Status output is a markdown table of result file frontmatter summary」：跳脫 `$`。驗證：`bash tests/status.sh`，拿掉 `$` 或大小寫不分的旗標時各有一項失敗。
- [x] 1.2 Requirement「Zoom round」：`prompt_zoom.md` 不在放大輪之前核對的紀錄裡；其他登記過的紀錄逐筆測試，指到 run 之外的鍵不讀。驗證：`tests/visual-xval.sh` 的 macOS 部分。
- [x] 1.3 Requirement「Setup reports the sign-in route」：`python3` 不能執行時照實說明。驗證：`bash tests/setup.sh`。
- [x] 1.4 `codex-visual-xval` 的 SKILL.md 與 Requirement「Blind Codex judgment」照程式實際的順序說明。

## 2. 測試

- [x] 2.1 Requirement「Shipped inline Python is isolated」：靜態檢查涵蓋以路徑啟動的腳本與 `-X utf8`。驗證：`bash tests/static.sh`，拿掉一處旗標時失敗。
- [x] 2.2 `tests/verified.sh`、`tests/setup.sh`、`tests/visual-xval.sh` 補上審查列出的情況與標記。
- [x] 2.3 重新產生兩份 Codex bundle，更新 `CHANGELOG.md`。驗證：`bash tests/codex-skills-parity.sh`。
- [x] 2.4 #80 的審查指出的測試缺口：沒有 manifest 而 wrapper 不能執行的情況、報告範本的三列與「全部通過」的規則。驗證：`bash tests/setup.sh`，各拿掉一次都有一項測試失敗。
