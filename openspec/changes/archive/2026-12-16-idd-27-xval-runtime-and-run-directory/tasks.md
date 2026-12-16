## 1. A1：runtime 由 script 自己解析（Requirement: Blind Codex judgment）

- [x] 1.1 `xval.py`：`resolve_runtime()` 從安裝位置找 wrapper、跑 `--check`、分類失敗；沒有套件標記才看 PATH 的絕對路徑。在登入檢查之前執行。
- [x] 1.2 移除 `runtime.txt`／`runtime_error.txt` 的讀寫：SKILL.md Step 4.2、generator 的注入、`result_file.py` 的 `runtime_failure`。
- [x] 1.3 測試改用 fixture 套件；新增「run 裡的 `runtime.txt` 不被執行」、兩種套件佈局、三種標記、symlink wrapper、symlink 目錄、PATH 退路的案例。

## 2. B：run 目錄的擁有者與權限（Requirement: Sealed Claude answers）

- [x] 2.1 `run_files.py`：`run_place_problem()`，由 `named_run()` 在每一步開始時檢查；`run_dir()` 以 0700／0755 建目錄，建好後再檢查一次。
- [x] 2.2 `xval.py` 的 3.9 路徑重述同一條規則。
- [x] 2.3 測試：別的帳號的目錄（含帶標記的）、others 可寫的 run、others 可寫的上層、指到那種目錄的 `.codex-pro` symlink、sticky 目錄、umask 002 下的權限。

## 3. 驗證

- [x] 3.1 orchestrator 測試在 Linux 上以本機的 `sips` 替身跑過：與修改前相同的 6 項（替身與真 `sips` 的差異）之外全部通過。
- [ ] 3.2 在 macOS 上跑 `bash tests/visual-xval.sh`：這次的環境沒有 macOS，沒有跑，留給維護者。3.9 路徑的新規則沒有可用的 3.9 直譯器，只做了語法層面的檢查。
