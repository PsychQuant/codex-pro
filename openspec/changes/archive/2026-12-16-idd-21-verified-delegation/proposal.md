# Proposal: verified delegation skill (issue #21)

## Why

Nothing in codex-pro let Codex check its own work against a command and report back only what
passed. `codex-call` sends and receives text and cannot run a check. Decision: Design constraint #1
gets a second bounded exception; a verified-delegation skill in codex-pro may run `codex exec` in a
sandbox with a hard timeout, a check command and a structured result file, and accepts only results
that pass the check; it waits by polling.

## What Changes

- New skill `codex-verified` with harness `scripts/verified.py` (`start`, `poll`, `abort`).
- The harness copies the work directory, runs `codex exec -s workspace-write` on a copy with stdin
  closed, in its own process group, under a hard timeout, then rebuilds a verify directory from the
  original plus only the editable parts and runs the check there itself.
- Result file `.codex-pro/verified-<ts>-<id>.md` for every outcome; run directory kept for inspection.
- `CLAUDE.md`: the exception and its bounds next to Design constraint #1; category table.
- `codex-status` and `codex-result` recognize `verified` result files.

## Not in this change

- A run against the real Codex CLI (the harness is tested with a stand-in).
- Moving any downstream consumer onto the skill.
- Running the harness's check inside a sandbox.

## Impact

- Affected specs: `verified` (new), `status`
- Affected code: `plugins/codex-pro/skills/codex-verified/`, `scripts/codex-skills.manifest`,
  `scripts/codex-bundle-resources.manifest`, `scripts/generate-codex-skills.sh`, `tests/verified.sh`,
  `tests/run.sh`, status and result skills, README, AGENTS, CLAUDE.md
