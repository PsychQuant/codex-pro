## 1. 規格說明讀哪一份 manifest

- [x] 1.1 Requirement「Setup command produces structured readiness report」：`tests/setup.sh` 裡 Check 3 的三項測試加上兩個新例子的標記，並為既有例子「passing environment」補一個測試：三項檢查的出貨區塊在全部就緒的環境裡執行，SKILL.md 的全綠範例與規格的例子有相同的檢查項目、狀態、處理方式與總結句。驗證：`bash tests/setup.sh`，以及把 Check 3 改回舊寫法時測試會失敗。
- [x] 1.2 Requirement「Codex setup reports bundled runtime readiness」：過時的一句改成現況，檢查這條 requirement 的兩組既有測試加上標記。驗證：`bash tests/setup.sh`。
- [x] 1.3 CHANGELOG 寫明規格改了什麼。
