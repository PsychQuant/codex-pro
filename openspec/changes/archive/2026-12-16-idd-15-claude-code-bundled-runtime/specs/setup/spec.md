## ADDED Requirements

### Requirement: Setup reports visual-xval prerequisites

The setup skill, in the Claude Code plugin and in the generated Codex bundles alike, SHALL report the prerequisites of `codex-visual-xval` separately from the readiness table: a `python3` of version 3.10 or later, the `sips` tool and the system sRGB colour profile, and a runtime that accepts `--image`. A bundled runtime that passed its integrity check SHALL count as accepting `--image` without being executed; only a legacy PATH fallback SHALL be probed through `codex-call --help`. The report SHALL end with one line that says `visual-xval: available.` or `visual-xval: unavailable — <each missing item>.`, and one line on whether the SAM 2.1 environment is installed, decided by the presence of its interpreter file alone and without running it. These lines SHALL NOT be counted in the number of checks and SHALL NOT change the summary sentence: a missing prerequisite makes visual-xval unavailable and leaves the other skills ready. The checks SHALL be read-only.

#### Scenario: Everything visual-xval needs is present

- **WHEN** setup runs where `python3` is 3.10 or later, `sips` and the sRGB profile exist, and the bundled runtime passed its check
- **THEN** the report ends with `visual-xval: available.` and the summary sentence is the one the three checks decide

#### Scenario: An old Python makes only visual-xval unavailable

- **WHEN** setup runs where `python3` is older than 3.10 and the three checks pass
- **THEN** the summary still says codex-pro is ready, and the visual-xval line says it is unavailable and names the Python version requirement

#### Scenario: SAM is reported without being run

- **WHEN** the SAM environment's interpreter file is absent
- **THEN** the report says SAM 2.1 is not installed and that visual-xval asks for consent before installing it, and nothing is installed or executed

## MODIFIED Requirements

### Requirement: Setup command produces structured readiness report

The plugin SHALL expose a `/codex-pro:codex-setup` command that, when invoked, outputs a Markdown table containing at least three checks: Codex OAuth token file presence, the plugin's bundled producer runtime (`runtime/codex-pro-call --check`, resolved from the skill's own directory), and plugin manifest self-check. The runtime check SHALL NOT require `codex-call` on PATH or the `parallel-ai-agents` plugin; a `codex-call` on PATH SHALL be used only when the tree has neither the bundled wrapper nor a plugin manifest (a legacy mirror), and SHALL be reported as a legacy PATH fallback. A plugin that has its manifest and no usable wrapper SHALL be reported as package corruption and SHALL NOT fall back to PATH. Each row MUST contain four columns: Check name, Status indicator (✓ / ✗ / ⚠), Detail describing the current state, and Remediation describing how to resolve a non-passing state or `N/A` when nothing is required.

#### Scenario: All checks pass

- **WHEN** the user invokes `/codex-pro:codex-setup` in an environment where `~/.codex/auth.json` exists and is readable, the bundled wrapper's `--check` passes, and the plugin manifest parses successfully
- **THEN** the command outputs a Markdown table with at least three rows, every Status cell set to ✓
- **AND** the trailing summary contains the literal substring "ready"

##### Example: passing environment

| Check | Status | Detail | Remediation |
|-------|--------|--------|-------------|
| OAuth token | ✓ | `~/.codex/auth.json` present (mode 0600) | N/A |
| Producer runtime | ✓ | bundled runtime verified (`runtime/codex-pro-call --check`) | N/A |
| Plugin manifest | ✓ | `.claude-plugin/plugin.json` parsed (codex-pro v0.1.0) | N/A |

All checks passed — codex-pro ready.

#### Scenario: OAuth token missing

- **WHEN** the user invokes `/codex-pro:codex-setup` in an environment where `~/.codex/auth.json` does not exist
- **THEN** the OAuth-token row Status is ✗
- **AND** the Remediation cell explicitly names the corrective command `codex login`
- **AND** the trailing summary states that one or more checks need attention

#### Scenario: Bundled runtime works without codex-call on PATH

- **WHEN** the user invokes `/codex-pro:codex-setup` from an installed plugin whose bundled wrapper passes its check, and no `codex-call` resolves on PATH
- **THEN** the producer runtime row Status is ✓
- **AND** no cell tells the user to install `parallel-ai-agents`

#### Scenario: Bundled runtime is corrupt

- **WHEN** the plugin manifest exists and the bundled wrapper is missing, not executable, or reports a digest mismatch, while an unrelated `codex-call` exists on PATH
- **THEN** the producer runtime row Status is ✗ and names package corruption
- **AND** the Remediation cell instructs the user to reinstall the codex-pro plugin, and the PATH executable is not used

#### Scenario: Bundled runtime cannot run on this machine

- **WHEN** the bundled wrapper reports an unsupported platform or a missing Swift toolchain
- **THEN** the producer runtime row Status is ✗ with that reason, and the report says the consumer skills still work
