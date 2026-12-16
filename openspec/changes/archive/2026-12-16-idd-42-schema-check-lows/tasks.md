## 1. #42 的九項（Requirement: Native plugin static contract test）

- [x] 1.1 案例表讀取器嚴格化並抽成 `read_case_table`；三個格式錯誤的 fixture 各自被指名。驗證：`bash tests/codex-plugin.sh` 的四個 `case-table shape` 斷言通過。
- [x] 1.2 空引數回 64；重複 key 訊息用 `key_label`；import 探測加 `-B`。
- [x] 1.3 gate 計數表與 stub 清單比對；真的檢查對壞掉的副本多一個失敗。
- [x] 1.4 三個缺欄位案例加入 `SCHEMA_CASES` 與 spec 的案例表；43 個欄位的型別錯誤由 `*_FIELDS` 表產生。
- [x] 1.5 兩份 manifest 不含 `[TODO`，並以一份含 placeholder 的副本確認檢查會指名欄位。
- [x] 1.6 兩個 trace block 拿掉 `tests/run.sh`。驗證：`bash tests/codex-plugin.sh` 169 pass / 0 fail。
