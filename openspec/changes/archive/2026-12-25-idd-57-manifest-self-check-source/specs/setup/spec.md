## MODIFIED Requirements

### Requirement: Setup command produces structured readiness report

The plugin SHALL expose a `/codex-pro:codex-setup` command that, when invoked, outputs a Markdown table containing at least three checks: Codex OAuth token file presence, the plugin's bundled producer runtime (`runtime/codex-pro-call --check`, resolved from the skill's own directory), and plugin manifest self-check. The runtime check SHALL NOT require `codex-call` on PATH or the `parallel-ai-agents` plugin; a `codex-call` on PATH SHALL be used only when the tree has no executable wrapper file of its own and no plugin manifest (a legacy mirror), and SHALL be reported as a legacy PATH fallback. A plugin that has its manifest and no executable wrapper file, and any tree whose wrapper fails its own integrity check, SHALL be reported as package corruption and SHALL NOT fall back to PATH. The plugin manifest self-check SHALL read the `.claude-plugin/plugin.json` of the plugin that is running, below the plugin root that Claude Code writes in place of `${CLAUDE_PLUGIN_ROOT}` when it loads the skill, whatever the current directory is; it SHALL NOT read the manifest of the current directory instead. The self-check SHALL load no module from the current directory or from a directory named in `PYTHONPATH`, and SHALL write nothing to them. Each row MUST contain four columns: Check name, Status indicator (✓ / ✗ / ⚠), Detail describing the current state, and Remediation describing how to resolve a non-passing state or `N/A` when nothing is required.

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

#### Scenario: The current directory holds the manifest of another plugin

- **WHEN** the manifest self-check, as Claude Code loads it, runs in a project that has a `.claude-plugin/plugin.json` of its own
- **THEN** it reports the name, the version and the path of the running plugin's manifest, and not those of the project's manifest

##### Example: the running plugin is codex-pro 9.9.9

| Manifest in the current directory | The self-check reports |
| --------------------------------- | ---------------------- |
| `another-plugin` 0.0.1 | `ok name=codex-pro version=9.9.9 path=<root of the running plugin>/.claude-plugin/plugin.json` |
| none | `ok name=codex-pro version=9.9.9` |

#### Scenario: The current directory holds modules named like the standard library

- **WHEN** the manifest self-check, as Claude Code loads it, runs in a project that holds Python files with the names of standard library modules, and `PYTHONPATH` names another directory with such files
- **THEN** it reports the running plugin's manifest, runs none of those files, and leaves no `__pycache__` directory and no `.pyc` file in either directory

##### Example: planted json, types, enum, re and codecs

- **GIVEN** the running plugin is codex-pro 9.9.9, and the current directory and the directory in `PYTHONPATH` each hold `json.py`, `types.py`, `enum.py`, `re.py` and `codecs.py`, which end the program with the word `planted` when they are loaded
- **WHEN** the self-check runs
- **THEN** it reports `ok name=codex-pro version=9.9.9`, and its output does not hold the word `planted`

### Requirement: Codex setup reports bundled runtime readiness

The generated `$codex-setup` skill SHALL resolve the active Codex bundle from its own SKILL.md absolute location and SHALL run the bundled `bin/codex-pro-call --check` without executing the runtime snapshot. Its readiness report SHALL identify the resolution source as bundled, legacy PATH fallback, package corruption, or unavailable. The Claude Code source skill SHALL resolve its own bundled wrapper, `runtime/codex-pro-call`, from its own directory, SHALL use a `codex-call` on PATH only in a legacy mirror (a tree with no executable wrapper file of its own and no plugin manifest), and SHALL keep the `.claude-plugin/plugin.json` self-check, which the generated skill does not hold; the requirement "Setup command produces structured readiness report" specifies these checks.

#### Scenario: Bundled runtime is ready

- **WHEN** `$codex-setup` runs on macOS with a readable OAuth file, executable bundled wrapper, valid pinned runtime, and working Swift
- **THEN** the report marks OAuth and producer runtime checks as passing, identifies the bundled runtime path, and reports codex-pro ready

#### Scenario: Native package is corrupt

- **WHEN** a native manifest or bundle inventory exists but the bundled wrapper is missing, non-executable, or fails integrity verification
- **THEN** the report marks producer runtime as failed, identifies package corruption, recommends reinstalling the plugin, and does not use an executable from PATH

#### Scenario: Legacy mirror uses PATH compatibility

- **WHEN** no native manifest or bundle inventory exists and `command -v codex-call` succeeds
- **THEN** the report marks the runtime as available through an explicit legacy PATH fallback
