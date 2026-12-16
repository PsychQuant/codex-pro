# Proposal: the generator converts all Claude-only wording and checks for residue (issue #13)

## Why

Native Codex skills still carried instructions that hold only in Claude Code: tool names and options,
skill names without their prefix, and sentences that name the host. The generator converted the
namespace and the runtime sections only, and nothing checked for what was left.

Decision: the source skills keep their Claude Code wording; every Claude-only phrase is converted by
the generator; a check fails the generation when a Claude-only token survives.

## What Changes

- A table of host-wording rules in `scripts/generate-codex-skills.sh`, one rule per phrase with its
  expected match count, for batch, cancel, status, config, result, review, rescue, adversarial-review
  and visual-xval.
- A residue gate after the conversions: a closed token list, an explicit list of allowed compatibility
  and history phrases, a message naming the class, the line and where to add a rule.
- Tests that add one residue line of each class to a copy of the sources and expect the stop.

## Impact

- Affected specs: `codex-native-plugin`
- Affected code: `scripts/generate-codex-skills.sh`, `tests/codex-skills-parity.sh`, generated native skills
