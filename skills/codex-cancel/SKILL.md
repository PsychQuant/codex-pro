---
name: codex-cancel
description: |
  informational only — codex-pro 的 producer 是 stateless single-shot：每次 invocation 啟動一個自己守 `--max-time` 的 codex-call worker，本 skill 不保存 run id、沒有東西可 cancel。本 skill 輸出 explainer + 3 remediation lines、永不 error、永不 mutate disk、永不 signal any process。
  與 status / result / setup 同屬 read-only consumer category — 本 skill 屬 stdout-only informational subtype。Drop-in 對應上游 codex-plugin-cc /codex:cancel、但因 codex-pro stateless model 而為 displayed limitation 而非 silent stub。
  零 argument acceptance（任何 argument 都印 usage 但仍 exit 0、因為 cancel 永不為 error）。
  Trigger keywords: cancel codex-pro, cancel codex run, abort codex review, 取消 codex, codex-pro cancel
allowed-tools:
  - Bash
---
<!-- GENERATED FILE — DO NOT EDIT.
     Source: plugins/codex-pro/skills/codex-cancel/SKILL.md
     Regenerate: scripts/generate-codex-skills.sh
     Drift is caught by tests/codex-skills-parity.sh -->

# $codex-cancel — Informational Only (v0.2 stateless limitation)

**informational only** — codex-pro 的 producer 是 stateless single-shot：每個 `$codex-review` / `:codex-rescue` / `:codex-adversarial-review` invocation 以 `codex-call --detach` 啟動一個 worker（一次 HTTPS 請求、由 `--max-time` 自己結束），再以 `codex-call --poll` 等它（#26）；`$codex-visual-xval` 帶圖片，仍是同步呼叫。codex-pro 不保存 job 清單或 run id，chatgpt.com/backend-api 也沒有 cancel API，所以**本 skill 沒有東西可以終止**；要中止進行中的 run，由啟動它的那個 session 執行 `codex-call --abort <run id>`（見下方第 1 條）。

本 skill 為 stdout-only informational explainer + 3 條 remediation：不殺 PID、不送 HTTPS、不寫任何 file、不建立 `.codex-pro/`、不 signal 任何 process。Output deterministic（同 invocation 永遠 byte-identical），讓 user 一眼認出這是 known displayed limitation 而非 transient failure。

## 行為原則（4 條紀律）

本 skill 嚴守 codex-pro **read-only informational** 紀律 — 比 status / result 更嚴：

1. **無 Codex HTTP wrapper 呼叫**：完全不送 HTTPS request、零 Codex quota cost
2. **無 Codex CLI subprocess**：完全不 spawn 任何 codex 相關 subprocess（與 batch 的 mutating exception 對比）
3. **無 process signal**：不執行任何 process termination 命令、不發送任何 termination signal（不對任何 PID 動作；本 skill 不知道任何 run id，中止由啟動 run 的 session 以 `codex-call --abort` 進行）
4. **無 file mutation**：不建立目錄、不寫任何 file、stdout-only；甚至不讀取 `.codex-pro/`（cancel 與 `.codex-pro/` 完全解耦）

**任何 argument 都 exit 0**：cancel 永不為 error。給 PID / job ID / flag、skill 印 usage hint 提醒「本 skill 為 informational only、零 argument」、但仍 `exit 0`。這個設計避免 user shell script 內 `set -e` 因 cancel 跳 trap。

## Output 契約（deterministic byte-identical）

本 skill 每次跑都 print **exactly** 以下文字到 stdout、然後 exit 0：

```
codex-pro cancel — informational only

Each $codex-review / :codex-rescue / :codex-adversarial-review
invocation is single-shot and stateless: it starts one codex-call worker
(codex-call --detach) that sends one HTTPS request, and the skill waits for it
with codex-call --poll. The worker stops by itself at --max-time. This skill
keeps no job list and no run id, so there is nothing for $codex-cancel
to terminate, and it signals no process.

If you need to abort a running invocation, choose one:

  1. In the session that started it, ask Claude to abort the run. It runs
     `codex-call --abort <run id>` with the run id the start step printed.
     Ctrl-C alone stops the waiting, not the worker
     ($codex-visual-xval sends synchronously: there Ctrl-C stops it).
  2. Wait for the --max-time 600 hard timeout (10 minutes by default). The
     invocation will fail-fast with frontmatter `error: timeout`.
  3. A future codex-pro may let this skill abort a run for you. Until then,
     this is a displayed limitation.

This message is not an error. exit 0.
```

Output deterministic — bytes 永遠相同。Claude Code 在 SKILL.md 內可用 heredoc / printf 直接寫死、bash function 或 inline command 印出。**No template expansion / no env var interpolation / no timestamp 等動態元素**。

## 與 status / result 的對比

| 面向 | `$codex-status` | `$codex-result` | `$codex-cancel` |
|---|---|---|---|
| Mental model | list summary | detail display | informational limitation |
| File ops | scan `.codex-pro/*.md` | read single file | 不讀 `.codex-pro/`（解耦）|
| Argument | optional `--skill <name>` | 位置 / `--latest [<skill>]` | 零 argument（給也 exit 0）|
| Exit code | 0 (informational) | 0 / 非 0 (fail-fast) | **永遠 0** |
| Mutation | 無 | 無 | 無 |
| Process signal | 無 | 無 | 無（紀律 #3）|

三 skill 同屬 codex-pro **read-only consumer category** — 與 setup（read-only environment）+ review/rescue/adversarial-review（mutating producer）+ batch（mutating exception）區隔。Cancel 是 read-only category 內最嚴格的 subtype：stdout-only informational、零 file ops、零 process signal、deterministic output、永遠 exit 0。

## Drop-in 對應上游 codex-plugin-cc

上游 codex-plugin-cc 有 `/codex:cancel` row。codex-pro 不保存 job 清單，本 skill 無法替使用者 cancel — 但**不採 silent stub return**（會重演 #324 痛點）、改採 **displayed limitation** 路線：

- 顯式列出三條 remediation = user 自助力強、有 actionable next step
- Exit 0 因為「informational only」非「failure」
- Future 版本若保存 run id、本 skill 可改為真的代為 `--abort`

drop-in 命令名為 user 轉場降低成本、行為誠實表達 architectural constraint。
