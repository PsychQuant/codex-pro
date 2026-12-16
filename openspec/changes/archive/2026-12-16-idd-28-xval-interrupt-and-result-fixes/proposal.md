# Proposal: visual-xval interrupt handling and result-step fixes (issue #28)

## Why

Issue #28 collects the review findings left open after `codex-visual-xval` 0.11.0 shipped: an
interrupt handled after `codex-call` had already ended was reported with the wrong wording, the
stop path committed the written files twice, the `result` step ran with signals masked for its whole
length, and the relations limitation was missing from the last-resort result text.

## What Changes

- `stop_run` commits the written files once, before the note is added.
- The message for a call that had already ended on a signal says so.
- Signals are unmasked for every command; `result` blocks them only around the final write.
- The relations limitation line is part of the fixed last-resort text and of the 3.9 path.
- Spec and SKILL text state the precedence and return-code rules the code follows.

## Impact

- Affected specs: `visual-xval`
- Affected code: `plugins/codex-pro/skills/codex-visual-xval/scripts/{xval,result_file,run_files}.py`,
  `tests/visual-xval.sh`, generated native bundles
