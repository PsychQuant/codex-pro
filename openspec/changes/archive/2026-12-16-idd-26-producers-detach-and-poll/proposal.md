# Proposal: producers start Codex detached and poll (issue #26)

## Why

The three producer skills ran `codex-call` as one foreground command with `--max-time 600`. The
harness ends a foreground command after about two minutes, so a long xhigh call was cut off by the
harness instead of by the runtime's own timeout, and no result file recorded what happened.

## What Changes

- Step 4.3 of `codex-review`, `codex-rescue` and `codex-adversarial-review` starts the call with
  `codex-call --detach` and reads the outcome with `--poll <run id> --wait 100`.
- Every poll outcome maps to an existing failure class or to success; no answer is never success.
- The number of polls is bounded from `--max-time`; past the bound the run is aborted.
- A legacy mirror whose PATH `codex-call` has no `--detach` keeps the synchronous call.
- `codex-visual-xval` stays synchronous because `--image` is synchronous-only; its limitation says so.
- `codex-cancel` explains that an abort is possible only from the session that holds the run id.

## Impact

- Affected specs: `review`, `rescue`, `adversarial-review`, `cancel`
- Affected code: the four SKILL.md files, `tests/codex-runtime.sh`, generated native bundles
