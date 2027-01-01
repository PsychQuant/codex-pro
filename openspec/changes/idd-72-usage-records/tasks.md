## 1. 讀取端

- [x] 1.1 `tests/usage.py` 與 `tests/usage.sh`：規格裡每個 Example 一個帶標記的測試，全部用虛構的紀錄。
- [x] 1.2 `scripts/usage.swift`：三個 view、篩選、加總、排序、三種格式與 `--output`。驗證：`bash tests/run.sh usage`。
- [x] 1.3 `codex-usage` 的 SKILL.md，以及 README、CLAUDE.md、AGENTS.md、兩份 manifest 與產生的 Codex bundle。驗證：`bash tests/run.sh static codex-plugin codex-skills-parity`。
- [x] 1.4 `usage` 加進 `tests/run.sh` 與 CI 的 macOS job。

## 2. 紀錄端（上游合併之後）

- [ ] 2.1 re-vendor `codex-call`：snapshot、provenance、wrapper 雜湊一次更新。驗證：`bash tests/run.sh codex-runtime`。
- [ ] 2.2 四個送請求的 skill 帶上 `--usage-task`、`--usage-call-id`。驗證：各 skill 的測試。
- [ ] 2.3 用釘選的 `codex-call` 對本機的假伺服器產生紀錄，再用 `usage.swift` 讀回來。
