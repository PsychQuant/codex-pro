# 本機用量帳本（#72）

本工具只讀取本機事件。Python 3.10 以上，僅用標準函式庫。跑測試另需 Git。所有時間統一換成 UTC，時間欄位需帶時區。無法由既有結果檔復原未記錄的用量。

## 離線驗收

在含 tools 與 tests 的目錄執行。以下測試和示範均使用臨時資料庫。請勿將測試資料放入日常帳本。

```bash
bash tests/run.sh usage-ledger
demo=$(mktemp -d)
for n in 71367 71487 71513 simultaneous; do
  python3 tools/usage_ledger.py --db "$demo/$n.db" import --jsonl "tests/usage-fixtures/$n.jsonl"
done
python3 tools/usage_ledger.py --db "$demo/71367.db" report --view counter
python3 tools/usage_ledger.py --db "$demo/71487.db" report --view meter --format csv
python3 tools/usage_ledger.py --db "$demo/71513.db" report --view meter --format csv
python3 tools/usage_ledger.py --db "$demo/71513.db" report --sort task,model,speed,at --format csv
python3 tools/usage_ledger.py --db "$demo/simultaneous.db" report --view meter
python3 tools/usage_ledger.py --db "$demo/sse.db" import --sse tests/usage-fixtures/terminal.sse --attempt demo --at 2000-01-01T00:00:01Z
python3 tools/usage_ledger.py --db "$demo/sse.db" report
```

| 來源 | 預期結果 |
| --- | --- |
| [#71367 的重算反例](https://github.com/PsychQuant/codex-pro/issues/72#issuecomment-8170360519) | 已知零基準後的增量為 255375、0、255376。中間的 19434 留在 last，無請求列。 |
| [#71487 的窗口反例](https://github.com/PsychQuant/codex-pro/issues/72#issuecomment-8175348024) | remaining 依序為 48、100、48、100、99。A→B→A→C 三次中斷，只在相鄰 C→C 報下降 1 個百分點。 |
| [#71513 的混合事件反例](https://github.com/PsychQuant/codex-pro/issues/72#issuecomment-8180951707) | R1、R2 共兩筆。R1 的新輸入為 166。t1 各窗口分別增加 77 和 12 個百分點。t7 沿用快照，t8 與 t1 的新鮮觀測差為 0。 |
| [SSE 與失敗狀態](https://github.com/PsychQuant/codex-pro/issues/72#issuecomment-8154638048) | 同一回覆重播只留 100 tokens，新輸入 40，cache write 5，推理 6 已包含在輸出 10 內。 |
| [同時收到矛盾快照](../tests/usage-fixtures/simultaneous.jsonl) | 帳戶使用率依序為 1%、同時 2% 與 90%、91%、92%。保留五筆觀測，兩筆衝突都標示中斷。91% 重新建立基準，僅最後一段可報增加 1 個百分點。倒序或分批匯入結果相同。 |

這些都是依公開反例設計的測試資料，包含合成時間、識別碼和對照組。未使用任何個人歷史紀錄。

## 讀取新事件與產出報表

當套用上游補丁的 runtime 往後產生事件後，先匯入再查詢。匯入可重跑。預設 SQLite 路徑為 `~/.codex-call-usage/usage.sqlite3`，可用全域參數 `--db` 指定另一份本機資料庫。報表只查已匯入的資料。

```bash
python3 tools/usage_ledger.py import --directory "$HOME/.codex-call-usage"
python3 tools/usage_ledger.py report --sort task,model,speed,at --format csv > attempts.csv
python3 tools/usage_ledger.py report --sort=-elapsed_ms
python3 tools/usage_ledger.py report --group day,project,task,model,speed,speed_source --sort=-observed_tokens
python3 tools/usage_ledger.py report --view meter --sort at --format csv > windows.csv
python3 tools/usage_ledger.py report --view counter
python3 tools/usage_ledger.py report --view raw
```

- 依 UTC 起始日篩選用 `--date YYYY-MM-DD`。缺起始時間時用已知的結束時刻排序，start 保留空值。可用 `--project`、`--task`、`--issue`、`--round`、`--seat`、`--call-id`、`--model`、`--effort`、`--requested-tier`、`--effective-tier`、`--speed`、`--status` 篩選請求。多欄排序用逗號，遞減加負號，未知值排最後。
- model 優先用 returned_model，speed 優先用 effective_tier，其次才用 requested_tier 並標示 speed_source。wire_tier 另存，保留原始名稱，例如 fast 和 priority。未明示任何速度時保留 null。帳戶的 normal_model_slug 不參與模型判定。
- observed_tokens 只加總有 total_tokens 的唯一回覆。unknown_totals 顯示缺值筆數，整組都缺則合計為 null。attempt_ms 加總各次執行時間，平行時會重疊。first_start 與 last_finish 供查整批起訖。回覆狀態與本機傳輸結果分列，輸出檔驗證成功與否仍看原本的 result contract。
- meter 的 observed_pp 表示相鄰、可比且新鮮的帳戶快照差。overlapping_attempts 只標示同帳戶已知起訖區間的交集。沒有逐筆扣款、週額度百分比估算或跨窗口加總。讀取延遲、取整和其他裝置活動均可能影響觀測。
- raw 顯示版本化、經允許清單過濾的原始觀測，排除內容和憑證。不同 attempt 的同一 response ID 仍可在 raw 找到。provider 優先採最早收到終態的那次請求，只計一次。不同副本可補足缺少的 token 欄位。數值互相矛盾時標記 `replay_conflict=true`，該回覆的用量留空，請從 raw 檢查。

### 哪些差值可以解讀

同一個 thread 與 epoch 只有首次觀測可採用外部基準。假設三筆通知都帶 `baseline=0`，累積值為 100、200、200，觀測增量依序是 100、100、0。最後一筆沒有增加，無從判定是否有新請求。來源或 epoch 切換時中斷差分，同一時刻有互相矛盾的累積值也會中斷。

額度表會在查詢時重算。同帳戶、同一種窗口在同一時刻出現互相矛盾的新鮮觀測時，兩筆都不能當基準。即使其中一筆較晚匯入，報表也會撤回先前的差值。沿用的快照和新鮮度不明的 rollout 只供對照，不能改變基準。新的主動讀取即使讀值相同，仍能證明兩端的觀測差為零。

## 事件輸入與識別

- 上游 Swift 在通過驗證、即將啟動模型 HTTP task 時配置 attempt UUID。前景與 detach 共用同一路徑。每次重試有獨立 UUID。呼叫端可傳 `--usage-project`、`--usage-task`、`--usage-issue`、`--usage-round`、`--usage-seat`、`--usage-call-id`，只放短識別碼，同一邏輯工作可沿用 call ID。未傳則為 null。不要以提示詞、路徑、帳密或 run ID 作標籤。這份補丁沒有改寫技能來自動填入這些參數。
- Swift 將 start、header、stream、terminal、end 分開存到私人目錄。每個檔案先以 0600 寫入暫存檔並 fsync，再以 hard link 原子發布。暫存檔不會被讀取。以雜湊區分帳戶，沒有帳戶識別時不做帳戶差分。abort 和 poll 逾時僅針對已有 start 的 attempt 補記實際觀測到的結束狀態。非正常中斷可能只有 start，報表顯示 open_unknown，不能由此證明服務端已接受請求。記帳失敗會寫到 stderr，detach 時由既有 worker log 接收，不重送請求。
- `import --jsonl FILE` 每行一個事件，欄位見 fixtures。提供 at 或 timestamp。start、terminal、end 需 attempt_id。terminal 的 usage 為 Responses 格式。即使傳輸逾時，end 仍可保留先前觀測到的 response ID。相同 attempt 的 end、terminal 與 sse_eof 若提供互相矛盾的 ID，整批匯入會回滾。
- `import --sse FILE --attempt ID --at TIME` 讀取單次請求。若終態缺 ID，可沿用同一串流已觀測到的 response ID。發現兩個不同 ID 會回滾匯入。已讀到回應事件卻缺終態時，以 `sse_eof` 保留觀測，狀態為 `missing_terminal`，明確的錯誤則為 `failed`。檔案結尾不代表實際請求已結束，後續仍可補入正式終態及傳輸結果。僅有 `[DONE]` 的檔案沒有請求證據。
- App Server 的 thread/tokenUsage/updated、account/rateLimits/read、account/rateLimits/updated 使用帶觀測時間的封裝，欄位見 fixtures。每次觀測要有穩定 event_id 或 poll_id。也可為同一個固定順序的來源指定 `--capture ID`，以來源和行號識別觀測，這個 ID 只做匯入去重。不要對重排或截短的檔案沿用同一個 ID。相同鍵的內容衝突會回滾整批匯入。
- 純 rollout 使用 `import --jsonl FILE --rollout --capture ID`。只處理 token_count，從 session_meta 取 thread ID，必要時可給 `--thread ID`。可比計數區間要有已知相同的 `--epoch ID` 和 thread。首次無明確 baseline 時增量未知，之後僅差分相鄰可比 total。reconnect 值獨立保存。計數下降時重建基準。last、total 與 provider 互不加總。
- 額度需要穩定的匿名 account、limit ID、窗口分鐘數、reset 時間及 used percent。rollout 可傳 `--account ID`。只有確認同一來源才可共用帳戶識別。combined rollout 的 arrival_at 與 effective_at 均未知，freshness 預設 unknown。只有已知沿用才給 reused=true。header、stream、read 以接收時間為觀測時間。當使用率超過 100 時仍保留。只有外部明確證據才可給 confirmed_refill=true。gap=true 可標記斷線，預設也只說明兩端觀測。
- 本工具不輪詢、不找憑證、不讀網路、不代為重置、不估價。SQLite 是可重建的本機索引，請保留原始私人事件。不要將帳本或匯出的報表提交到 Git。資料庫需由本人擁有且無群組或其他人的讀寫權。使用本機檔案系統。

## 發布前檢查

先對上游修改後的檔案執行 `python3 -B tests/check_usage_runtime.py /path/to/plugins/parallel-ai-agents/bin/codex-call`。macOS 會以 swiftc 檢查完整檔案，再把主程式換成使用臨時目錄的離線測試，不觸發登入或 HTTP。其他平台只確認接線並明列 SKIP。上游正式提交後才有可釘選的 commit。屆時依原專案流程更新 runtime 來源、provenance 和 wrapper 雜湊，重新生成 bundle，再跑 tests/codex-runtime.sh 和 tests/codex-skills-parity.sh。請勿手改生成檔或捏造來源 commit。
