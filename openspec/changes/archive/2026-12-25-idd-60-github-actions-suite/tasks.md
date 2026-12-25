## 1. Linux 上也能全部通過

- [x] 1.1 Requirement「OAuth check reports the file mode alone」：`tests/setup.sh` 從來源 SKILL.md 取出 Check 1 的區塊，對權限 600 與 644 的檔案各跑一次，要求輸出只有那一行；先看到它在 Linux 上失敗，再把 `stat -c` 移到前面並重新產生 Codex bundle。驗證：`bash tests/setup.sh`、`bash tests/codex-skills-parity.sh`。
- [x] 1.2 `tests/verified.sh` 確認子程序消失時最多等 15 秒。驗證：`bash tests/verified.sh`。

## 2. Workflow

- [x] 2.1 Requirement「Continuous integration runs the automated layers」：新增 `.github/workflows/tests.yml`。
- [x] 2.2 `tests/static.sh` 把 workflow 去掉註解後與具備每一項性質的文字比對，並對十五種改壞的副本確認檢查會印出那一行。驗證：`bash tests/static.sh`。
- [x] 2.3 Requirement「Test runner entry point」：`tests/run.sh` 接受 layer 名稱，macOS 的 job 只跑需要的那些。驗證：`bash tests/run-dispatcher.sh`。
- [x] 2.4 CLAUDE.md 的 Tests 一節與 CHANGELOG 寫明 CI 跑什麼、不跑什麼。
