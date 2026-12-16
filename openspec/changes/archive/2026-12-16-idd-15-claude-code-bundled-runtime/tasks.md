## 1. Claude Code 版使用自帶 runtime（Requirement: Skill-relative runtime resolution）

- [x] 1.1 三個 producer 的來源 SKILL.md 加上 resolver（`runtime/codex-pro-call`、標記 `.claude-plugin/plugin.json`）、有錯就不執行的呼叫、preflight 失敗列與 `error` 列舉。
- [x] 1.2 generator 對這三個 skill 改為只改寫宿主說明、runtime 目錄、套件標記；殘留檢查。驗證：產生結果與改動前逐位元相同（`diff -r`）。
- [x] 1.3 `tests/codex-runtime.sh`：從來源 SKILL.md 取出 resolver，對 fixture plugin 執行（健康、缺 wrapper、不支援的平台、舊式鏡像）。

## 2. setup（Requirement: Setup command produces structured readiness report；Setup reports visual-xval prerequisites）

- [x] 2.1 Check 2 改為自帶 runtime 的 `--check`；報表與補救文字不再要求安裝 parallel-ai-agents。
- [x] 2.2 新增 visual-xval 前置需求的檢查與兩行報告；原生版由 generator 轉換。
- [x] 2.3 `tests/setup.sh` 改為執行來源 SKILL.md 裡的檢查區塊；`tests/codex-skills-parity.sh` 同步。

## 3. 契約與文件

- [x] 3.1 契約第 4 節：無穩定性保證、釘選、smoke check、失敗分類。
- [x] 3.2 README、AGENTS.md、CLAUDE.md、CHANGELOG。
- [ ] 3.3 在 macOS 上以真的 Claude Code 安裝跑一次 producer（自帶 runtime 需要 macOS 與 Swift）：這次的環境是 Linux，沒有跑，留給維護者。
