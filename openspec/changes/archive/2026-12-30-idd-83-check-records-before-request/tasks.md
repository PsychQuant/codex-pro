## 1. 請求之前核對每一筆紀錄

- [x] 1.1 `tests/visual-xval.sh`：放大輪之前放入沒有登記的 `anchors.json`、`sam_frames.json`、`track.json`、`frames/f99.png`，以及第一輪之前逐一移除每一筆紀錄，請求都不得送出。先看到測試失敗。
- [x] 1.2 Requirement「Blind Codex judgment」：`xval.py` 的 `before_request` 以 `adjudicate` 的規則核對每一筆紀錄，這一輪自己的 prompt 除外。驗證：1.1 的測試，以及沒有送出的請求留下的 prompt 不擋下一次請求。
- [x] 1.3 Requirement「Zoom round」指到 1.2 的規則；SKILL.md 說明 `sam` 被強制結束之後怎麼復原。
- [x] 1.4 重新產生兩份 Codex bundle，更新 `CHANGELOG.md`。驗證：`bash tests/codex-skills-parity.sh`、`bash tests/static.sh`。
