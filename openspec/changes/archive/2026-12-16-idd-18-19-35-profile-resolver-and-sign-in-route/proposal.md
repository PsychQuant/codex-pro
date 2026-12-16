# Proposal: one strict profile resolver, project profile found upward, sign-in route setting (issues #18, #19, #35)

## Why

- #18: five skills each carried their own profile parser. They disagreed with each other and with
  external consumers, a comment after a value was sent as part of the value, and a `|` in a value
  shifted every later field. Decision: a strict flat parser that stops on error, one implementation,
  no per-role overrides for now.
- #19: the project profile was read from the working directory only, so a run from a subdirectory fell
  back to the defaults in silence. Decision: walk up from the working directory to the repository root,
  nearest file wins; a major contract version; decide where result files go in the same change.
- #35: only the ChatGPT sign-in existed. Decision: both sign-in methods stay supported, the API key is
  opt-in through `auth`; contract major; `codex-config` stays read-only and prints the lines to add; the
  policy part now, the transport once the upstream transport issue lands.

## What Changes

- New `references/resolve_profile.py`, called by the five profile-reading skills; their inline parsers
  are removed. Strict parsing with `error=profile_invalid` naming layer, file and line.
- Project layer: nearest `.codex-pro/profile.yaml` from the working directory up to the repository
  root; outside a repository the working directory only.
- Result files stay under the working directory's `.codex-pro/` (decided in this change; stated in the
  contract and flagged for the maintainer's confirmation).
- New fields `auth` and `api_key_helper`, global layer only; `--auth` on the three prose producers;
  `auth` in result frontmatter; a sign-in check in `codex-setup`; `codex-config` prints the lines.
- Selecting `api-key` stops with `auth_unsupported` until the bundled runtime has the transport.
- Producers gain the failure classes `profile_invalid` and `auth_unsupported`.
- Profile contract 2.0.0 with an upgrade section.

## Not in this change

- The API-key transport (blocked upstream), token counts and served tier in results, the three reserved
  failure classes, `--auth` on `codex-visual-xval` and `codex-batch`, the route in `codex-status`, and
  the rate-limit message naming the other route.
- Per-role overrides in `profile.yaml`.

## Impact

- Affected specs: `config`, `setup`, `review`, `rescue`, `adversarial-review`
- Affected code: `plugins/codex-pro/references/{resolve_profile.py,defaults.json,profile-contract.md}`,
  the SKILL.md of the five profile-reading skills and of `codex-setup`,
  `plugins/codex-pro/skills/codex-visual-xval/scripts/xval.py`, `scripts/generate-codex-skills.sh`,
  `scripts/codex-bundle-resources.manifest`, tests, generated native bundles
