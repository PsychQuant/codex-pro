## 1. Re-vendor（Requirement: Pinned runtime provenance）

- [x] 1.1 從上游 repo 的 commit `d6c6cea` 取出 `plugins/parallel-ai-agents/bin/codex-call`（`git show <commit>:<path>`，不是從任何已安裝的副本），核對位元組數、Git blob 與 SHA-256，mode 100755。
- [x] 1.2 更新 provenance JSON（commit、blob、raw_url、bytes、sha256、已知問題 `[35, 93, 94]`）、wrapper 的 `EXPECTED_SHA256`、兩份 notices、README。
- [x] 1.3 `tests/codex-runtime.sh`：已知問題清單、`--json-schema FILE` 與背景模式旗標的說明文字檢查。
- [x] 1.4 以 generator 重新產生副本。驗證：`bash tests/codex-runtime.sh` 132 pass / 0 fail。
- [ ] 1.5 macOS 上的 `bash tests/codex-runtime.sh --smoke`：這次的環境沒有 macOS 與 Swift，沒有跑，留給維護者。
