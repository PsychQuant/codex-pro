<!-- SPECTRA:START v1.3.0 -->

# Spectra Instructions

This project uses Spectra for Spec-Driven Development(SDD). Specs live in `openspec/specs/`, change proposals in `openspec/changes/`.

## Skills

Each `/spectra-*` skill carries its own trigger description; these are the groups:

- Shape and plan → `/spectra-discuss`, `/spectra-propose`
- Continue tasks for an identified change → `/spectra-apply`
- Update requirements or plans for an identified change → `/spectra-ingest`
- Quality gate → `/spectra-verify`, `/spectra-review`, `/spectra-analyze`, `/spectra-audit`, `/spectra-drift`, `/spectra-debug`
- Finish → `/spectra-archive`, `/spectra-commit`

Explicit skill invocation takes precedence. Apply existing authorization within its unchanged scope.

## Workflow

discuss? → propose → apply ⇄ ingest → verify / review → archive

- `discuss` is optional — skip if requirements are clear
- Requirements change mid-work? Plan mode → `ingest` → resume `apply`

## Parked Changes

Changes can be parked（暫存）— temporarily moved out of `openspec/changes/`. Parked changes won't appear in `spectra list` but can be found with `spectra list --parked`. To restore: `spectra unpark <name>`. The `/spectra-apply` and `/spectra-ingest` skills disclose parking and restore when the named operation is already explicitly requested; respect a known refusal, otherwise ask for missing authorization.

<!-- SPECTRA:END -->

---

# codex-pro — Claude Code Marketplace（進階版）

## 隱私：這是公開 repo，任何隱私都不能洩漏（CRITICAL）

本 repo 是 **public**。下列內容推上去就公開，刪掉也可能已被快取或索引，等於無法收回：

- commit 內容與 commit 訊息
- issue、PR、comment
- tag、release notes
- 測試 fixture

**判準是性質，不是清單**：凡是能讓讀者知道或推得出「某個真實的人」或「某個非公開專案」的資訊，都不能出現在本 repo 的任何公開面。不確定算不算，就當作算。

### 一律不得出現（必查項目，不是判準的邊界；沒列到但符合判準的一樣不行）

1. **真實人名**：學員、病患、合作者、受訪者都算。包括拼音、英文名、縮寫，以及代號與真名的對照。
2. **真實資料**：從真實資料取出的影像、影格、截圖、音檔、逐字稿，以及能指認個人的描述（例如畫面上名牌寫了什麼）。
3. **下游私有專案的資訊**：名稱、repo 名、研究內容與進度、未發表的結果。說明用途時只寫通稱，例如「下游評分流程」。
4. **本機絕對路徑**：`/Users/<帳號>/…`、`/var/folders/…` 會帶出帳號名與私有目錄結構。
5. **秘密**：憑證、token、帳密、API key。

### 推送與發文前，每次都做

- **掃描**：要 commit 的檔案、commit 訊息、要發的 issue／PR／comment 文字，都跑以下三種掃描。任何一種有命中就停下，不推、也不發：
  - 姓名掃描。私有名單只放在下游 repo，**不得複製進本 repo**。
  - 路徑掃描。
  - secret 掃描。
- **二進位檔**：新增的影像、影片、模型權重，先確認來源；真實資料不得進 repo。
- **測試 fixture**：只用虛構資料，例如合成圖、通用的虛構人名。不能為了「方便測試」拿真實資料來用。

### 確認是誤判，也不能寫出命中的字

掃描命中、確認是誤判之後，**任何公開文字都不能寫出那個字**。說明誤判時只描述它屬於哪一類（例如「程式裡的一般英文單字」「測試用的虛構假名」），不寫字面。掃描工具的原始輸出會印出命中的字，所以只留在本機，不貼進 issue、PR 或 commit。

**失敗紀錄（2026-10-12）**：

- 經過：#23 結案摘要的初稿為了說明掃描結果，寫出了「人名比對命中都是誤判，其中一個是程式裡的某個字」，並把那個字照錄。那個字在程式裡只是普通英文單字，但和「人名比對命中」寫在一起，就等於公開了「這個字在私有名單上」。
- 怎麼抓到的：發出前的第二次掃描，改寫成只寫類別後才發出。
- 為什麼留下這段紀錄：日後的維護者可能想「把誤判的字寫清楚比較透明」，但那正是洩漏本身。

## Purpose

對 [openai/codex-plugin-cc](https://github.com/openai/codex-plugin-cc) 的進階重寫。
原 plugin 有 200+ open issues，系統性痛點集中在四類：

- **Delegate silent fail** — subagent 回 stub、large prompt 被 silently rejected、IPC pipe deadlock（#324、#308、#330）
- **無 circuit breaker** — rate limit 後無限 retry，吃光 Claude token（#306）
- **Hardcode 不可配置** — max-findings 寫死 3、sandbox 寫死 workspace-write（#298、#304）
- **零 observability** — token / cost / quota / tier 完全不可見

`codex-pro` 用 ensemble pattern + 自家 Swift HTTPS runtime 從架構層解決這些問題，對外維持 drop-in 相容的 command 介面。**codex-pro 是一個 Claude Code marketplace 殼，底下永遠只有一個與之同名的 plugin `codex-pro`，所有 capability 都當作此 plugin 的 skill 並存於 `plugins/codex-pro/skills/` 內**。

## What this marketplace is NOT

- **不是 codex-plugin-cc 的 fork / patch** — 是 architectural redesign，code 完全不共享
- **不是 multi-plugin marketplace** — marketplace 殼仍在以保留發布結構，但 single-vendor / single-product 設計下底下只有一個 plugin（與 marketplace 同名為 `codex-pro`）；未來所有 capability 直接加為此 plugin 的 skill
- **不是 parallel-ai-agents 的子集** — 它自帶一份從 `parallel-ai-agents` 釘選的 `codex-call` snapshot（`plugins/codex-pro/runtime/`，#15），ensemble logic、command surface、circuit breaker 都獨立
- **不是 OpenAI 官方** — 與 `openai/codex-plugin-cc` 無關，是自家對標版本

## 核心設計差異 vs openai/codex-plugin-cc

| 面向 | codex-plugin-cc | codex-pro |
|------|----------------|-----------|
| Plugin organization | single plugin（root `.claude-plugin/plugin.json`） | marketplace 殼 + 同名 single plugin（多 skill 並存） |
| Delegate pattern | 1-on-1 single-shot（Claude → Codex） | N-on-N ensemble（4 Claude teammates + N Codex 角色） |
| Codex 呼叫 | `spawn('codex', ['exec', ...])` + JSONL pipe | Swift `codex-call` 直連 `chatgpt.com/backend-api`，無 subprocess |
| Hang / timeout | IPC pipe 易 deadlock（#330） | `URLSession + DispatchSemaphore` hard timeout |
| Silent failure | subagent 回 stub（#324）、rate limit 無限 retry（#306） | 強制 structured result file；rate limit 鎖 session（circuit breaker） |
| Observability | 看不到 cost / quota / tier | 每 session 顯示 token usage、Codex tier、quota 預警 |
| Configurability | max-findings、sandbox、model alias hardcode | Profile-based 全可配置 |
| Steerable | adversarial-review focus text 有 bug（#333） | Ensemble 每角色 prompt 獨立、focus 可指定 |
| 平台 | 號稱 cross-platform，Windows 一堆 bug | 初期 macOS only，不背 Windows IPC 包袱 |

## Marketplace structure

```
codex-pro/                                ← marketplace root（自身為 catalog）
├── .claude-plugin/
│   └── marketplace.json                  ← catalog manifest（plugins[] 永遠只列一個 codex-pro plugin）
├── plugins/
│   └── codex-pro/                        ← 唯一 plugin，與 marketplace 同名
│       ├── .claude-plugin/plugin.json    ← name: codex-pro
│       └── skills/
│           ├── codex-setup/SKILL.md            ← 已落地：/codex-pro:codex-setup（read-only 環境檢查）
│           ├── codex-batch/SKILL.md            ← 已落地：/codex-pro:codex-batch（codex exec 平行批次；Design constraint #1 的 explicit exception）
│           ├── codex-review/SKILL.md           ← 已落地：/codex-pro:codex-review v0.4（codex-call HTTPS direct、Design constraint #1 default rule；v0.2 untracked-by-default + binary path-only + 64KB/512KB size cap + pre-first-commit fallback + target_invalid post-filter pre-flight；v0.3 profile-aware model/effort/max_time + profile_source；v0.4 heading-hardened：Step 3 instructions literal-token 化（`## Summary`/`## Findings` H2 + `### Finding N:` H3 + "exactly two H2 sections" + CRITICAL 開頭條款），issue #1）
│           ├── codex-rescue/SKILL.md           ← 已落地：/codex-pro:codex-rescue v0.2（codex-call HTTPS direct、Design constraint #1 default rule；task delegation；fail-fast 4 類含 task_unclear；session continuity 為 known limitation、待 upstream codex-call 加 session support；v0.2 profile-aware model/effort/max_time + profile_source）
│           ├── codex-adversarial-review/SKILL.md ← 已落地 v0.3（hostile review、4 mandatory H2 sections 各 non-empty、fail-fast 4 類含 target_invalid pre-flight；v0.2 untracked-by-default + binary path-only + 64KB/512KB size cap + pre-first-commit fallback；--focus 200-char cap + fenced delimiter 防 #333、--depth shallow|deep；v0.3 profile-aware model/effort/max_time + focus_default fallback + profile_source）
│           ├── codex-visual-xval/SKILL.md      ← 已落地 v0.1（兩個模型對同一批圖片各自判讀、程式比對、只用第三種證據裁決；Claude 答案先封存、Codex 經 codex-call --image 盲答；內建 SAM 2.1 追蹤需使用者同意才安裝；所有步驟在 scripts/xval.py）
│           ├── codex-verified/SKILL.md         ← 已落地 v0.1（verified delegation：沙盒副本裡跑 codex exec、harness 自己重跑 check 通過才接受；Design constraint #1 的第二個有界例外；所有步驟在 scripts/verified.py）
│           ├── codex-status/SKILL.md            ← 已落地 v0.1（read-only consumer — 掃 .codex-pro/*.md + markdown table summary、--skill filter）
│           ├── codex-usage/SKILL.md             ← 已落地 v0.1（read-only consumer — 讀 codex-call 的用量紀錄 `~/.codex-call-usage/`，Swift 腳本，#72）
│           ├── codex-result/SKILL.md            ← 已落地 v0.1（read-only consumer — 顯示特定 result file、三 selection mode）
│           ├── codex-cancel/SKILL.md            ← 已落地 v0.1（informational only — stateless explainer + 3 remediation、永遠 exit 0）
│           └── codex-config/SKILL.md            ← 已落地 v0.1（read-only consumer — display resolved profile、global + project two-layer、4 field schema：model / effort / max_time / focus_default）
├── openspec/                             ← Spectra SDD 工件
├── README.md                             ← marketplace 對外入口（install user）
└── CLAUDE.md                             ← AI / collaborator 設計指引
```

### Single-plugin within marketplace convention

- Marketplace name = plugin name = `codex-pro`。安裝命令採 `/plugin install codex-pro@codex-pro` 形式（marketplace name 與 plugin name 同名）
- Plugin name = skill namespace prefix，**且每個 skill 的 `name:` 一律再帶 `codex-` 前綴**。所有 skill 觸發名統一形如 `/codex-pro:codex-<skill>`（例如 `/codex-pro:codex-setup`、`/codex-pro:codex-review`、`/codex-pro:codex-config`）。namespace prefix（`codex-pro:`）擋 slug 字面撞名，`codex-` skill 前綴進一步讓每個 skill 名 distinctive、與系統命令（如 `/config`／「設定」）語意隔離
- **所有 future capability 直接加為 `plugins/codex-pro/skills/codex-<skill-name>/SKILL.md`（目錄名與 `name:` 皆帶 `codex-` 前綴），不開新 sub-plugin**。理由：codex-pro 是 single-vendor / single-product，跨 capability 共用 namespace 對 user 一致、無 capability 名重複
- **命名慣例演進紀錄**：本段先前訂「所有 skill 觸發名統一形如 `/codex-pro:<skill>`… 此為 final naming convention，無下次 reverse 計畫」（無 `codex-` skill 前綴）。`rename-skills-codex-prefix`（issue #2）**明文反轉**該慣例 —— 起因是裸 skill 名（尤其 `config`）與系統「設定」／內建 `/config` 語意撞名、trigger keyword 過度泛用導致 Claude 誤選；全 9 skill 加 `codex-` 前綴 + 收斂各 description 的 trigger keyword 一併解決。此為當前 convention；「final」措辭已作廢，未來若再有結構性命名調整仍走 Spectra change 誠實記錄

### 安裝 / dev-test 路徑

- **正規 install**：先 `/plugin marketplace add <codex-pro 路徑或 GitHub repo>`，再 `/plugin install codex-pro@codex-pro`
- **Plugin dev test**：`claude --plugin-dir <codex-pro>/plugins/codex-pro`（指 plugin 目錄、不是 marketplace root）

## 與相關 marketplace 的關係

| Marketplace / Plugin | 關係 | 用途 |
|---|---|---|
| [openai/codex-plugin-cc](https://github.com/openai/codex-plugin-cc) | 對標、要超越；**常態參照**（協定比對基準之一） | 痛點來源、design 反例；它送給 Codex 的請求與處理的事件，是 `codex-call` 必須涵蓋的範圍 |
| `psychquant/parallel-ai-agents`（plugin） | **`codex-call` 的上游來源**（不是安裝時的相依） | `codex-call` 的原始碼在那裡維護；codex-pro 釘選一份 snapshot 隨套件分發（`plugins/codex-pro/runtime/`，經 `codex-pro-call` 驗雜湊後執行），使用者不需要安裝它（#15） |
| `psychquant/codex-batch`（plugin） | sibling | 給 Codex CLI 端用的 plugin（不是 Claude Code 端） |

`parallel-ai-agents/CLAUDE.md` 已記載 `codex-call` 的技術選擇理由（為什麼是 Swift script、為什麼不是 Python、為什麼不走 subprocess）— 那份是 source of truth，本專案不複述。

### 常態參照：官方協定（2026-11-21 起，#36）

codex-pro 不收斂成官方 CLI 的薄殼，全部 skill 保留自帶的 `codex-call`（#36 的決定）。換來的設計空間有一個硬條件：**`codex-call` 送出與處理的協定，必須與官方一致，或至少包含官方的部分**——官方 client 會送的欄位、會處理的事件，`codex-call` 都要能送、能處理；硬 timeout、circuit breaker 這類多出來的行為照舊保留。

比對基準有兩個，都屬常態參照：動到 `codex-call` 的請求格式、事件處理、認證或 service tier 時，先對照它們，不憑記憶。

1. 官方 Codex CLI 的原始碼（`openai/codex`）
2. [`openai/codex-plugin-cc`](https://github.com/openai/codex-plugin-cc)

機械檢查放在 `codex-call` 的原始碼所在處：PsychQuant/parallel-ai-agents#123（每天檢查官方 release、程式抽取欄位與事件清單後做集合比對、有差異就自動開 issue 並跑 `/idd-all --review`）。codex-pro 經 re-vendor（#29）拿到驗過的快照。

## Design constraints（implementation 期必守）

1. **No subprocess spawn for Codex** — 一律走 `codex-call` HTTPS direct（防 #330 deadlock）。**有界例外只有兩個，各自寫明界線，其他 skill 不得引用為先例**：(a) `codex-batch`：fan-out 的 shell job control，每個 `codex exec` 是獨立的背景 job；(b) `codex-verified`（#21）：`codex-call` 不能執行檢查指令，所以在沙盒裡跑 `codex exec -s workspace-write`，界線由 `scripts/verified.py` 執行：stdin 關閉、輸出寫檔不經 pipe、獨立 process group、hard timeout 到時殺掉整個 group、不 retry、每種結局都寫 result file，而且是否接受只由 harness 自己重跑的 check 決定。constraint #2、#3、#4 對兩個例外照樣適用
2. **Hard timeout mandatory** — 任何 Codex call 必須有 `DispatchSemaphore` 或等價 timeout，無 unbound wait
3. **Circuit breaker on rate limit** — 一次 rate limit fail 後鎖 session、persist degraded state，禁止 same-session retry（防 #306）
4. **Structured result file** — Codex output 一律寫進 disk 結構化檔案，禁止 silent stub return（防 #324）
5. **Profile-based config** — `max-findings`、`sandbox` mode、`model` alias、`focus` 全部可在 profile 配置。**v0.5 部分落地**：`model` / `effort` / `max_time` / `focus_default` 4 fields 經 `~/.codex-pro/profile.yaml`（global）+ `.codex-pro/profile.yaml`（project）two-layer 配置、`/codex-pro:codex-config` 顯示 resolved profile、producer skills（review / rescue / adversarial-review）read profile 決定 codex-call flags；`max_findings`（會 conflict review uncapped findings 承諾）+ `sandbox`（batch-specific）留 future cycle。**Profile 2.0**（#18、#19、#35）：五個讀 profile 的 skill 共用 `references/resolve_profile.py`（嚴格的扁平解析，錯就停下並指出檔案與行號；不支援 per-role 覆寫）；project 層從目前目錄往上找到 repo 根、最近的優先；結果檔仍寫在目前目錄的 `.codex-pro/`；`auth`（`chatgpt` 預設／`api-key`）與 `api_key_helper` 只從 global 層讀，兩種登入方式並存、不自動切換、不儲存 key，`api-key` 的傳輸等上游 parallel-ai-agents#112，在那之前選了就以 `auth_unsupported` 停下
6. **Observability default ON** — token usage、cost estimate、Codex tier 對 user visible，無 opt-in
7. **macOS only（初期）** — Windows IPC 包袱大、用戶不需，明確不支援

## Commands surface（drop-in 對照）

| codex-plugin-cc command | codex-pro command | 備註 |
|---|---|---|
| `/codex:setup` | `/codex-pro:codex-setup` — 已落地 | 檢查 `~/.codex/auth.json`、plugin 自帶的 producer runtime（`runtime/codex-pro-call --check`）與 plugin manifest，另外回報 visual-xval 的前置需求（#25）；純 read-only |
| （無對應）| `/codex-pro:codex-batch` — 已落地 | `codex exec --full-auto` 平行批次處理大型 reference doc 多 chunk（textbook 解題 / 翻譯 / 摘要）；**Design constraint #1 的 explicit exception**（fan-out shell job control，非 single-shot pipe）；mutating（產生 shell script + 寫 output dir）|
| `/codex:review` | `/codex-pro:codex-review` — 已落地 v0.4 | 走 codex-call HTTPS direct、Design constraint #1 default rule 範例（與 batch exception 對比）；結果寫 `.codex-pro/review-<ts>.md`；fail-fast 4 類含 v0.2 `target_invalid` pre-flight；**v0.2 untracked-by-default**：`--diff` mode 含 `git diff HEAD` + untracked enumeration、binary path-only、per-file 64KB / aggregate 512KB size cap、`diff (pre-first-commit)` fallback、target_invalid post-filter pre-flight；**v0.3 profile-aware**：`--model` / `--effort` / `--max-time` 從 `~/.codex-pro/profile.yaml` + `.codex-pro/profile.yaml` resolve、frontmatter 加 `profile_source`、未設 profile 100% backward compatible（見 `/codex-pro:codex-config`）；**v0.4 heading-hardened**：Step 3 system instructions 改 literal-token 寫法（命名 `## Summary` / `## Findings` H2 + `### Finding N:` H3、"exactly two H2 sections, in this order" + CRITICAL 開頭條款），解 Codex 偶爾漂移必要 heading（issue #1）；e2e heading 檢查已升 hard 斷言（2026-07-12 12-combo matrix warn=0，issue #1 完結）|
| `/codex:adversarial-review` | `/codex-pro:codex-adversarial-review` — 已落地 v0.3 | 走 codex-call HTTPS direct、Design constraint #1 default rule（與 review / rescue 同模板、與 batch exception 對比、3:1 default vs exception）；single-oracle hostile reviewer pass；結果寫 `.codex-pro/adversarial-review-<ts>.md` 含 4 mandatory H2 sections（Assumptions Challenged / Failure Modes / Alternative Approaches / Trade-off Counterarguments）各 non-empty；fail-fast 4 類含 adversarial-specific **`target_invalid`** pre-flight class（防空 prompt 浪費 quota、v0.2 延伸 condition：post binary+size filter empty）；**v0.2 untracked-by-default**：`--diff` mode 含 `git diff HEAD` + untracked enumeration、binary path-only、per-file 64KB / aggregate 512KB size cap、`diff (pre-first-commit)` fallback；`--focus <area>` 經 200-char cap + fenced delimiter（`<<<USER_FOCUS_START>>>` / `<<<USER_FOCUS_END>>>`）+ role-protection 防 prompt-injection（解上游 #333）；`--depth shallow\|deep` 控制 adversarial 強度（預設 deep）；**v0.3 profile-aware**：`--model` / `--effort` / `--max-time` + `--focus` 未給時用 profile `focus_default`、frontmatter 加 `profile_source`（見 `/codex-pro:codex-config`）|
| `/codex:rescue` | `/codex-pro:codex-rescue` — 已落地 v0.2 | 走 codex-call HTTPS direct、Design constraint #1 default rule（與 review 同模板、與 batch exception 對比）；task delegation；fail-fast 4 類含 task_unclear；結果寫 `.codex-pro/rescue-<ts>.md`；**known limitation**：session continuity 暫已移除（codex-call 尚無 session flag upstream support、待 restore）；**v0.2 profile-aware**：`--model` / `--effort` / `--max-time` 從 profile resolve、frontmatter 加 `profile_source`（見 `/codex-pro:codex-config`）|
| （無對應）| `/codex-pro:codex-visual-xval` — 已落地 v0.1 | 走 codex-call HTTPS direct（`--image`）、Design constraint #1 default rule；兩個模型對同一批圖片各自判讀，Claude 答案先封存，分歧只用放大輪、SAM 2.1 量測、物理約束裁決，不用多數決；結果寫 `.codex-pro/visual-xval-<ts>.md`；fail-fast 6 類含 `runtime_unsupported`、`parse_failed` |
| （無對應）| `/codex-pro:codex-verified` — 已落地 v0.1 | **Design constraint #1 的第二個有界例外**（#21）：`codex exec -s workspace-write` 在工作目錄的副本裡執行，stdin 關閉、獨立 process group、hard timeout 殺整個 group；Codex 結束後 harness 用原始檔加上允許修改的部分重建驗證目錄、自己再跑一次 check，exit 0 且印出 pass token 才接受；結果寫 `.codex-pro/verified-<ts>.md`，run 目錄保留 `pristine/`、`work/`、`verify/`、`accepted/`；start + poll 等待；不 retry；harness 以替身測過，尚未對真的 Codex CLI 跑過 |
| `/codex:status` | `/codex-pro:codex-status` — 已落地 v0.1 | Read-only consumer — 掃 `.codex-pro/*.md` + markdown table summary（columns：filename / skill type / target / outcome summary / timestamp / error）、`--skill <review\|rescue\|adversarial-review\|visual-xval\|verified>` filter、missing/empty `.codex-pro/` 為 informational case（exit 0、不建目錄） |
| （無對應）| `/codex-pro:codex-usage` — 已落地 v0.1 | Read-only consumer — 讀 `codex-call` 的用量紀錄，依日期、任務、模型等加總並匯出 CSV；`--view limits` 對照帳戶額度，不把額度的變化分給任何一次請求（#72）|
| `/codex:result` | `/codex-pro:codex-result` — 已落地 v0.1 | Read-only consumer — 顯示特定 result file（frontmatter + body verbatim）、三 selection mode 互斥：位置 `<filename>` / `--latest <skill>` / `--latest`（無 arg）；用 filename ISO8601 portion 決定 most recent（不查 mtime / frontmatter timestamp）；fail-fast with `/codex-pro:codex-status` 或 producer skill 之 remediation、不 silent fallback |
| `/codex:cancel` | `/codex-pro:codex-cancel` — 已落地 v0.1 | **informational only** — producer 是 stateless single-shot（每次啟動一個自己守 `--max-time` 的 codex-call worker，#26），本 skill 不保存 run id、不殺任何 PID、無 upstream cancel API；輸出 deterministic explainer + 3 remediation（由啟動 run 的 session 執行 `codex-call --abort <run id>` / `--max-time 600` timeout / future 版本代為 abort）；零 file ops、零 process signal、永遠 exit 0；displayed limitation 而非 silent stub |
| （無對應）| `/codex-pro:codex-config` — 已落地 v0.1 | Read-only consumer — display resolved profile（global `~/.codex-pro/profile.yaml` + project `.codex-pro/profile.yaml` two-layer、field-level merge、project override global）；4-row markdown table（field / resolved value / source）+ 2 行 file 存在性；schema v0.1（4 fields：`model` / `effort` / `max_time` / `focus_default`）；missing field → hardcoded default（gpt-5.6-sol / xhigh / 600 / 空）；零 file mutation、零 Codex 互動；codex-plugin-cc 無對應（codex-pro 自有 capability、補 Design constraint #5）；**Profile 2.0**：6 個欄位（加 `auth`、`api_key_helper`）、project 層往上找到 repo 根、嚴格解析、只印出要加進 global profile 的行（不寫檔）|

codex-pro 與 codex-plugin-cc 的命令名不衝突，可同時安裝做 A/B 比較。

## Review vs adversarial-review — when to use which

`/codex-pro:codex-review` 與 `/codex-pro:codex-adversarial-review` 共用 single-oracle codex-call infrastructure、但 mental model 不同：review 找 bug（assessment）、adversarial-review 找盲點（challenge）。Decision table 給 user 一眼對應自己情境：

| 情境 | 用 `/codex-pro:codex-review` | 用 `/codex-pro:codex-adversarial-review` |
|---|---|---|
| 我寫了 code、不確定有沒有 bug | ✓ | ✗（過 hostile） |
| 我設計了方案、想被挑刺 | ✗（assessment 不 challenge） | ✓ |
| Code review 為主、附帶建議 | ✓ | ✗ |
| 想 stress-test trade-off | ✗ | ✓ |
| 找 bug + 想 alternatives | 跑 review 先、有疑慮再跑 adversarial-review | — |
| 需要 ensemble 多角度 | 留 v0.2 review-v2-ensemble | 留 v0.2 |

兩個 skill 的 output 結構也反映 mental model 差異 — review 的 `## Findings` 是 enumerative（findings count 可變），adversarial-review 的 4 H2 sections（Assumptions Challenged / Failure Modes / Alternative Approaches / Trade-off Counterarguments）是 perspectival（固定四個視角、每段 non-empty）。

## Read-only consumer skills（status / result / cancel / config / usage）— v0.2 起 mental model 轉軸

v0.2 起 codex-pro 把 skill 分四 category：

| Category | Skills | 屬性 |
|---|---|---|
| **Read-only environment** | setup | 環境檢查、無 disk mutation、無 Codex 互動 |
| **Read-only consumer**（v0.2 新增、v0.5 加 config、#72 加 usage）| status / result / cancel / config / usage | 讀 `.codex-pro/` producer output、`~/.codex-pro/` + `.codex-pro/` profile，或 `~/.codex-call-usage/`（usage；需要 macOS 的 Swift）（cancel 不讀）、無 disk mutation、無 Codex 互動 |
| **Mutating producer** | review / rescue / adversarial-review / visual-xval | 寫 `.codex-pro/<skill>-<ts>.md`、走 Codex HTTP wrapper、Design constraint #1 default rule；v0.5 起 profile-aware（讀 profile 決定 model/effort/max_time/focus_default、但仍不寫 profile）|
| **Mutating exception** | batch / verified | 都用 `codex exec` subprocess，是 Design constraint #1 的兩個有界例外：batch 是平行批次；verified 是在沙盒副本裡跑 Codex、harness 自己重跑 check 通過才接受（protocol skill，#36 的意義下） |

User 一眼看出「我跑這 skill 會不會動 disk / 燒 Codex quota」— 是 mental model 必備 affordance：

- Read-only category（6 skill：setup + status + result + cancel + config + usage）跑都安全、不耗 quota、不破壞既有 disk 狀態
- Producer category（4 skill）會建 `.codex-pro/` + 寫 result file + 燒 quota（一次 codex-call）；v0.5 起額外讀 profile（read-only）決定 codex-call flags
- Exception（batch）會 fan-out shell jobs + 寫 output dir + 燒大量 quota；Exception（verified）會啟動一個 `codex exec`、寫 run 目錄與 result file，而且 harness 的 check 會以使用者的權限執行 Codex 改過的內容

Future skill design：先決定 category 再寫 SKILL.md、prevent 散亂的 skill 屬性蔓延。如 v0.3 可能加 `/codex-pro:doctor` 既檢查環境（read-only）也修配置（mutating）— 走 design 一輪歸主屬性類、配 secondary tag。

## Development workflow

本專案走 Spectra SDD（見上方 Spectra block）。實作節奏：

1. 每個新 skill（屬 `plugins/codex-pro/skills/<skill-name>/`）用 `/spectra-propose <change-name>` 開 change proposal
2. 用 `/spectra-apply` 實作
3. 實作 / 變更 SKILL 或 manifest 後跑 `bash tests/run.sh`，確認 Layer 1+2 全綠再 `/spectra-archive`
4. 重大 namespace / spec 變更（過去 marketplace-pivot、consolidate-naming 級的）archive 後手動跑 `tests/e2e-checklist.md`
5. 本 marketplace 目前以 local dev 為主；對外發布（push 到 GitHub 並廣告）留待主要 skill（setup / review / rescue）穩定後再評估
6. `codex-call` runtime 隨套件分發：`plugins/codex-pro/runtime/` 放從 `parallel-ai-agents` 釘選的 snapshot 與完整性 wrapper，Claude Code 版與 Codex 原生版的 skill 都從自己的位置解析它，不依賴 PATH（#15）。更新 snapshot 走 re-vendor（#29 的做法：改 snapshot、provenance、wrapper 的雜湊與 notices，一次 commit）
7. **IDD 的本機設定 `.claude/.idd/local.json` 不進 git**（#33）：IDD 的本機 CI gate 拒絕讀被追蹤的設定檔（被追蹤的檔案裡的指令會隨任何 commit 改變），所以每個維護者的 clone 自己建這個檔，`.gitignore` 已排除它與 `.claude/.idd/state/`。內容：

   ```json
   {
     "github_repo": "PsychQuant/codex-pro",
     "github_owner": "PsychQuant",
     "attachments_release": "attachments",
     "pr_policy": "never",
     "ci": { "mode": "local", "command": "bash tests/run.sh" }
   }
   ```

   - **權限**：這個檔，以及 `.claude` 與 `.claude/.idd` 兩層目錄，都要由自己的帳號擁有，而且 group 與 others 不能寫入（檔案 644、目錄 755 或更嚴）。gate 逐層檢查，任一層不符就回 exit 4。umask 是 002 時，`git clone` 建出來的兩層目錄通常是 775、新建的 `local.json` 通常是 664，都會被拒；以 `ls -ld` 看到的實際權限為準，比 755／644 寬的就改，不論目錄是誰建的。
   - `ci.timeout_seconds` 可省略（預設 3600 秒，足夠跑完 `tests/run.sh`）。
   - **gate 保護的是指令設定，不是指令執行的程式**：`bash tests/run.sh` 本身是被追蹤的檔案，跑的是被檢查那個 commit 裡的測試。所以只對自己信任的 commit 跑 gate，不要拿它檢查還沒審過的外部分支。
   - **既有 clone 的遷移**：先把自己的 `local.json` 備份到工作樹之外，再拉移除追蹤的那個 commit。檔案沒改過時 git 會直接刪掉它；改過時（例如已經加了 `ci`）`git pull` 會因本機修改而中止。這時**不要照 git 的提示 stash 或 commit**：stash 會在之後 `git stash pop` 時、commit 會在 merge 時撞上 modify/delete 衝突，解衝突時 `git add` 這個檔就讓它重新被追蹤（`.gitignore` 擋不住已在 index 裡的檔），下一個 commit 又把它帶回 repo。正確做法是備份後用 `git restore --source=HEAD --staged --worktree -- .claude/.idd/local.json` 捨棄本機修改（含已暫存的），再 pull。拉完後照上面重建或放回備份。`git clean -x`／`-X` 與 `git stash -a` 也會刪掉這個被忽略的檔（以及 `state/`），跑之前同樣先備份。之後 checkout 或 bisect 到這個 commit 之前的版本時，git 會用舊的追蹤內容（沒有 `ci`）蓋掉這個被忽略的檔，切回來時再把它刪掉；所以跨過這個 commit 之前同樣先備份。
8. **每次發版推 `v<version>` tag**（#12）：版本號改完、`tests/run.sh` 全綠、release commit 進 `main` 之後，`git tag v<version> <release commit>` 並 `git push origin v<version>`。用 lightweight tag，不加 `-a`、`-m` 或 `-s`：Codex 會在每次啟動時重裝 annotated tag 的安裝。tag 是公開面，推之前照例向維護者確認。推上去的 `v*` tag 永遠不移動，也不刪掉重推：Codex 更新時會重新解析 tag，移動它就會換掉使用者已經安裝的程式；發錯了就發下一版。README 與 `tests/e2e-checklist.md` 的穩定安裝指令寫 `--ref v<version>`（`tests/codex-plugin.sh` 會檢查它與 manifest 版本一致），最新開發版寫 `--ref main`。0.8.0 到 0.11.0 當時沒有推 tag，補不補由維護者決定。

## Tests

三層 test scenarios（見 `tests/` 目錄）：

| Layer | Entry | 內容 | 自動化 | 跑 cadence |
|---|---|---|---|---|
| 1 static | `bash tests/static.sh` | manifest JSON schema、SKILL.md frontmatter、`bash -n`、batch template sha256（hardcoded invariant）、namespace consistency grep | 全自動 | per commit |
| 2 behavioral | `bash tests/setup.sh` + 各 skill `.sh` + `lib/assert.sh` | setup isolated env、producer skill collection logic mock + fixture、read-only consumer behavioral runtime test、batch exception markers | 全自動 | per commit |
| 3 e2e (automated) | `bash tests/e2e.sh --skill X --scenario Y` | 跑 `claude --print --plugin-dir` 真正觸發 SKILL.md、5 scenario × 2 producer skill = 10 組合、result file 結構 + behavioral marker verify | 全自動 **opt-in**（不入 `tests/run.sh`）| per release（~10 codex-call quota + ~500k Claude tokens + 10-30min + retry policy on rate limit） |
| 3 manual | `tests/e2e-checklist.md` | plugin install UI flow、marketplace add / install / setup 觸發 + 輸出比對 | 手動 checklist | per release |

一條命令跑 Layer 1+2：

```
bash tests/run.sh
```

GitHub Actions（`.github/workflows/tests.yml`，#60）在每個 PR 與每次 push 到 `main` 時，於標準的 Linux runner 上跑這條命令；標準的 macOS runner 只跑非 Mac 不可的部分：使用者會在 macOS 上執行的那些 layer，以及各有一項檢查需要系統 bash 或 Python 的 `static` 與 `codex-plugin`（`bash tests/run.sh <layer>...`，用系統內建的 bash 3.2 與 Python 3.9；`visual-xval` 需要 3.10，用 runner 自己的 Python），以及離線的 `bash tests/codex-runtime.sh --smoke`。它沒有 secret、不呼叫 Codex，所以 Layer 3 仍是每次發版的手動步驟。workflow 該有的性質由 `tests/static.sh` 檢查。

跑完顯示 aggregate「N pass / N fail / N total」與 layer-level pass/fail count、exit 0 表全綠。詳見 [openspec/specs/tests/spec.md](openspec/specs/tests/spec.md)。

## References

- 原 plugin: <https://github.com/openai/codex-plugin-cc>
- Claude Code 官方文檔：
  - Plugins: <https://code.claude.com/docs/en/plugins.md>
  - Plugin marketplaces: <https://code.claude.com/docs/en/plugin-marketplaces.md>
- 關鍵 issues 作為 design 反例：
  - [#330](https://github.com/openai/codex-plugin-cc/issues/330) IPC pipe deadlock
  - [#324](https://github.com/openai/codex-plugin-cc/issues/324) subagent stub return
  - [#306](https://github.com/openai/codex-plugin-cc/issues/306) rate limit 無限 retry
  - [#298](https://github.com/openai/codex-plugin-cc/issues/298) max-findings hardcode
  - [#304](https://github.com/openai/codex-plugin-cc/issues/304) sandbox hardcode
- `codex-call` 設計理由：`psychquant-claude-plugins/plugins/parallel-ai-agents/CLAUDE.md` § "bin/codex-call"
