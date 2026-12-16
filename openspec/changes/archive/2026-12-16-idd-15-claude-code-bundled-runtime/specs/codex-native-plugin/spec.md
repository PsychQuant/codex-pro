## MODIFIED Requirements

### Requirement: Skill-relative runtime resolution

The generated Codex setup, review, adversarial-review, rescue, and visual-xval skills SHALL set `SKILL_DIR` from the active SKILL.md absolute location supplied by Codex, derive `BUNDLE_ROOT` as two parent directories above it, and prefer `BUNDLE_ROOT/bin/codex-pro-call`. They MUST NOT infer the skill location from the current working directory, scan Codex cache directories, read `CODEX_HOME`, or require `PLUGIN_ROOT`, `CODEX_PLUGIN_ROOT`, `CODEX_SKILL_ROOT`, or `CLAUDE_PLUGIN_ROOT`.

If the bundle contains `.codex-plugin/plugin.json` or `.codex-bundle-files` but its wrapper is missing, not a regular file, or non-executable, the generated skill SHALL fail closed as package corruption. A directory or special file MUST NOT pass as a wrapper merely because its path satisfies `test -x`. A broken symbolic link at either native marker path SHALL still count as native package state and MUST NOT reopen PATH fallback. A final `command -v codex-call` fallback SHALL be permitted only when neither native marker path exists, preserving an explicitly identified legacy project mirror.

The hand-maintained Claude Code skills (setup, review, adversarial-review, rescue) SHALL resolve the same pinned runtime the same way from their own skill directory, with `BUNDLE_ROOT/runtime/codex-pro-call` as the wrapper and `.claude-plugin/plugin.json` as the package marker, so that neither package requires `codex-call` on PATH or the `parallel-ai-agents` plugin. The generator SHALL derive the native resolver from that source by rewriting only the host sentence, the runtime directory and the package markers, and SHALL fail when a Claude package token remains in a generated producer skill. The visual-xval skill SHALL hold no shell resolver in either package: its orchestrator resolves the runtime from its own installed location, as the visual-xval specification states.

The generated producer resolver MUST NOT terminate the skill before result handling. It SHALL set a stable preflight error and detail, skip runtime execution, OAuth access, and network access, and continue to the existing result-writing step. Missing, non-regular, or non-executable native wrapper/runtime and integrity mismatch SHALL map to `package_corruption`; unsupported platform, missing Swift, missing legacy PATH runtime, and other runtime availability failures SHALL map to `runtime_unavailable`. Review, adversarial-review, rescue, and visual-xval SHALL preserve their existing result shapes while permitting these two native-only frontmatter error values, and every such failure SHALL write a result file without retrying. The result body SHALL include a sanitized and bounded representation of the preflight detail; raw control characters or unbounded wrapper output MUST NOT be copied into frontmatter.

#### Scenario: Installed native producer uses bundled runtime

- **WHEN** a native installed producer skill runs with no external `codex-call` on PATH
- **THEN** it invokes the wrapper inside the same installed plugin bundle

#### Scenario: Native corruption does not fall back to PATH

- **WHEN** a native bundle marker exists, its wrapper is missing, and an unrelated `codex-call` exists on PATH
- **THEN** the skill reports package corruption and does not invoke the PATH executable

#### Scenario: Broken native marker still prevents PATH fallback

- **WHEN** a native marker path is a broken symbolic link and the bundled wrapper is missing
- **THEN** the skill reports package corruption and does not resolve or invoke a PATH executable

#### Scenario: Wrapper directory is not executable runtime

- **WHEN** the native wrapper path names a searchable directory instead of a regular executable file
- **THEN** the skill classifies the package as corrupt before attempting execution

#### Scenario: Legacy project mirror retains compatibility

- **WHEN** a legacy Codex mirror has no bundle inventory or native manifest and has `codex-call` on PATH
- **THEN** the skill uses that PATH executable and identifies the resolution as a legacy fallback

#### Scenario: Native preflight failure remains observable

- **WHEN** review, adversarial-review, rescue, or visual-xval encounters a package-corruption or runtime-unavailable preflight state
- **THEN** it does not invoke the runtime and writes its normal structured result file with `error: package_corruption` or `error: runtime_unavailable` plus a sanitized, bounded preflight detail in the result body
