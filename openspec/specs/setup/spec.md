# setup Specification

## Purpose

The setup capability verifies that a Claude Code user's environment is ready to run `codex-pro` commands. It checks for the Codex OAuth token file, the `codex-call` runtime wrapper, and the plugin's own manifest, then reports the result as a structured Markdown readiness table without performing any mutating action.

## Requirements

### Requirement: Plugin local development load

The `codex-pro` marketplace SHALL list the `codex-pro` sub-plugin in its catalog manifest at `.claude-plugin/marketplace.json`, and the sub-plugin SHALL be loadable through both production-style marketplace installation and direct sub-plugin development testing. The marketplace catalog manifest MUST declare the marketplace `name` and `owner`, and MUST list each sub-plugin with at minimum `name` and `source`. Each sub-plugin manifest (`plugins/<plugin-name>/.claude-plugin/plugin.json`) MUST declare `name`, `version`, and `description`. The sub-plugin's declared `name` MUST be the namespace prefix used for its skill triggers (for example, a plugin named `codex-pro` exposes skills as `/codex-pro:<skill>`, where each `<skill>` is itself `codex-`-prefixed such as `codex-setup`). When the marketplace and sub-plugin share the same name, the `/plugin install` command takes the form `/plugin install codex-pro@codex-pro`.

#### Scenario: Marketplace install path exposes sub-plugin

- **WHEN** a developer adds the codex-pro marketplace via `/plugin marketplace add` pointing at the codex-pro project root
- **AND** then installs the sub-plugin via `/plugin install codex-pro@codex-pro`
- **THEN** the marketplace catalog at `.claude-plugin/marketplace.json` is parsed without error
- **AND** the `/plugin` listing shows the `codex-pro` marketplace containing the `codex-pro` plugin entry
- **AND** the `/codex-pro:codex-setup` skill becomes available

#### Scenario: Sub-plugin dev-test path loads sub-plugin directly

- **WHEN** a developer starts Claude Code with `--plugin-dir` pointing at the sub-plugin directory `plugins/codex-pro` inside the codex-pro project
- **THEN** the sub-plugin manifest at `plugins/codex-pro/.claude-plugin/plugin.json` is parsed without error
- **AND** the sub-plugin appears in the plugin listing under the name `codex-pro`
- **AND** the `/codex-pro:codex-setup` skill becomes available without needing to add the marketplace first

#### Scenario: Sub-plugin manifest missing or malformed

- **WHEN** Claude Code attempts to load the sub-plugin and `plugins/codex-pro/.claude-plugin/plugin.json` is missing or syntactically invalid
- **THEN** Claude Code SHALL report a manifest parse error and refuse to register the sub-plugin
- **AND** no `/codex-pro:*` command becomes available


<!-- @trace
source: rename-skills-codex-prefix
updated: 2026-07-07
code:
  - tests/adversarial-review.sh
  - plugins/codex-pro/skills/codex-adversarial-review/SKILL.md
  - tests/result.sh
  - plugins/codex-pro/skills/codex-setup/SKILL.md
  - tests/status.sh
  - CLAUDE.md
  - tests/cancel.sh
  - tests/static.sh
  - plugins/codex-pro/skills/codex-result/SKILL.md
  - tests/rescue.sh
  - plugins/codex-pro/skills/codex-batch/SKILL.md
  - plugins/codex-pro/skills/codex-review/SKILL.md
  - tests/batch.sh
  - tests/e2e-checklist.md
  - plugins/codex-pro/skills/codex-batch/references/script-template.sh
  - plugins/codex-pro/skills/codex-cancel/SKILL.md
  - README.md
  - plugins/codex-pro/skills/codex-rescue/SKILL.md
  - tests/config.sh
  - tests/review.sh
  - plugins/codex-pro/skills/codex-status/SKILL.md
  - tests/setup.sh
  - plugins/codex-pro/skills/codex-config/SKILL.md
  - plugins/codex-pro/.claude-plugin/plugin.json
-->

---
### Requirement: Setup command produces structured readiness report

The plugin SHALL expose a `/codex-pro:codex-setup` command that, when invoked, outputs a Markdown table containing at least three checks: Codex OAuth token file presence, the plugin's bundled producer runtime (`runtime/codex-pro-call --check`, resolved from the skill's own directory), and plugin manifest self-check. The runtime check SHALL NOT require `codex-call` on PATH or the `parallel-ai-agents` plugin; a `codex-call` on PATH SHALL be used only when the tree has no executable wrapper file of its own and no plugin manifest (a legacy mirror), and SHALL be reported as a legacy PATH fallback. When the skill's own directory cannot be found, the runtime check of either version of the skill (Claude Code and Codex) SHALL say so and SHALL NOT use a `codex-call` on PATH. A plugin that has its manifest and no executable wrapper file, and any tree whose wrapper fails its own integrity check, SHALL be reported as package corruption and SHALL NOT fall back to PATH. The plugin manifest self-check SHALL read the `.claude-plugin/plugin.json` of the plugin that is running, below the plugin root that Claude Code writes in place of `${CLAUDE_PLUGIN_ROOT}` when it loads the skill, whatever the current directory is; it SHALL NOT read the manifest of the current directory instead. The self-check SHALL load no module from the current directory or from a directory named in `PYTHONPATH`, and SHALL write nothing to them. Each row MUST contain four columns: Check name, Status indicator (✓ / ✗ / ⚠), Detail describing the current state, and Remediation describing how to resolve a non-passing state or `N/A` when nothing is required.

#### Scenario: All checks pass

- **WHEN** the user invokes `/codex-pro:codex-setup` in an environment where `~/.codex/auth.json` is readable and has mode 600, the bundled wrapper's `--check` passes, and the plugin manifest parses successfully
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

#### Scenario: The skill's own directory cannot be found

- **WHEN** the directory given to the runtime check is empty, does not exist, or holds no `SKILL.md`, while a `codex-call` exists on PATH
- **THEN** the producer runtime row Status is ✗ and says that the directory was not found
- **AND** the PATH executable is neither run nor reported as a fallback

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


<!-- @trace
source: idd-15-claude-code-bundled-runtime
updated: 2026-12-16
code:
  - plugins/codex-pro/skills/codex-setup/SKILL.md
  - plugins/codex-pro/skills/codex-review/SKILL.md
  - scripts/generate-codex-skills.sh
  - tests/setup.sh
  - tests/codex-runtime.sh
-->

<!-- @trace
source: idd-57-manifest-self-check-source
updated: 2026-12-25
code:
  - CHANGELOG.md
  - tests/setup.sh
-->

<!-- @trace
source: idd-84-setup-own-directory
updated: 2026-12-30
code:
  - .codex/skills/codex-setup/SKILL.md
  - CHANGELOG.md
  - plugins/codex-pro/skills/codex-setup/SKILL.md
  - scripts/generate-codex-skills.sh
  - skills/codex-setup/SKILL.md
  - tests/setup.sh
-->

---
### Requirement: Setup reports visual-xval prerequisites

The setup skill, in the Claude Code plugin and in the generated Codex bundles alike, SHALL report the prerequisites of `codex-visual-xval` separately from the readiness table: a `python3` of version 3.10 or later, the `sips` tool and the system sRGB colour profile, and a runtime that accepts `--image`. A bundled runtime that passed its integrity check SHALL count as accepting `--image` without being executed; only a legacy PATH fallback SHALL be probed through `codex-call --help`. The report SHALL end with one line that says `visual-xval: available.` or `visual-xval: unavailable — <each missing item>.`, and one line on whether the SAM 2.1 environment is installed, decided by the presence of its interpreter file alone and without running it. These lines SHALL NOT be counted in the number of checks and SHALL NOT change the summary sentence: a missing prerequisite makes visual-xval unavailable and leaves the other skills ready. The checks SHALL be read-only.

#### Scenario: Everything visual-xval needs is present

- **WHEN** setup runs where `python3` is 3.10 or later, `sips` and the sRGB profile exist, and the bundled runtime passed its check
- **THEN** the report ends with `visual-xval: available.` and the summary sentence is the one the three checks decide

#### Scenario: An old Python makes only visual-xval unavailable

- **WHEN** setup runs where `python3` is older than 3.10 and the three checks pass
- **THEN** the summary still says codex-pro is ready, and the visual-xval line says it is unavailable and names the Python version requirement

#### Scenario: Python is missing or cannot run

- **WHEN** `python3` is missing or its startup fails, including a version manager with no installed interpreter
- **THEN** the visual-xval line and the Claude plugin's manifest check for a readable manifest SHALL explain that Python is missing or cannot run
- **AND** both SHALL direct the user to `python3 --version` and limit Command Line Tools advice to macOS when it reports missing tools

#### Scenario: The legacy PATH probe fails

- **WHEN** the legacy `codex-call --help` exits with a nonzero status
- **THEN** the visual-xval line SHALL report the failed command and exit status without claiming the runtime lacks `--image`

#### Scenario: SAM is reported without being run

- **WHEN** the SAM environment's interpreter file is absent
- **THEN** the report says SAM 2.1 is not installed and that visual-xval asks for consent before installing it, and nothing is installed or executed

<!-- @trace
source: idd-15-claude-code-bundled-runtime
updated: 2026-12-16
code:
  - plugins/codex-pro/skills/codex-setup/SKILL.md
  - plugins/codex-pro/skills/codex-review/SKILL.md
  - scripts/generate-codex-skills.sh
  - tests/setup.sh
  - tests/codex-runtime.sh
-->


---
### Requirement: Setup performs no mutating actions

The `/codex-pro:codex-setup` command SHALL be strictly read-only. It MUST NOT create directories, modify files, install dependencies, alter environment variables, or invoke any external command that performs writes.

#### Scenario: Setup leaves environment unchanged

- **WHEN** the user invokes `/codex-pro:codex-setup` regardless of which checks pass or fail
- **THEN** no file under `~/.codex/`, no entry on PATH, and no plugin-managed file MUST be created, modified, or deleted as a side effect of the command
- **AND** rerunning the command produces an identical report given an unchanged environment

---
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


<!-- @trace
source: add-native-codex-plugin
updated: 2026-08-10
code:
  - THIRD_PARTY_NOTICES.md
  - tests/codex-plugin.sh
  - scripts/generate-codex-skills.sh
  - tests/rescue.sh
  - plugins/codex-pro/runtime/codex-pro-call
  - skills/codex-review/SKILL.md
  - .codex/skills/codex-setup/SKILL.md
  - .codex/skills/codex-adversarial-review/SKILL.md
  - tests/adversarial-review.sh
  - tests/review.sh
  - tests/setup.sh
  - tests/run-dispatcher.sh
  - plugins/codex-pro/THIRD_PARTY_NOTICES.md
  - tests/codex-runtime.sh
  - AGENTS.md
  - plugins/codex-pro/runtime/codex-call
  - skills/codex-adversarial-review/SKILL.md
  - tests/run.sh
  - .codex/skills/codex-review/SKILL.md
  - tests/codex-skills-parity.sh
  - .codex/skills/codex-rescue/SKILL.md
  - plugins/codex-pro/LICENSE
  - scripts/codex-bundle-resources.manifest
  - skills/codex-setup/SKILL.md
  - skills/codex-rescue/SKILL.md
-->

<!-- @trace
source: idd-57-manifest-self-check-source
updated: 2026-12-25
code:
  - CHANGELOG.md
  - tests/setup.sh
-->

---
### Requirement: Codex setup distinguishes platform support from consumer availability

The generated `$codex-setup` skill SHALL state that bundled producer skills require macOS and Xcode Command Line Tools Swift. An unsupported platform or missing Swift SHALL mark producer runtime unavailable while explicitly stating that status, result, config, and cancel remain usable. The setup workflow SHALL NOT install Swift, invoke `codex login`, change file permissions, execute the runtime snapshot, or modify any file.

#### Scenario: Unsupported platform is reported without disabling consumers

- **WHEN** `$codex-setup` runs on a non-macOS host
- **THEN** the report surfaces `unsupported_platform`, marks producer runtime unavailable, and lists the four pure local consumer skills as still available

#### Scenario: Swift is missing on macOS

- **WHEN** `$codex-setup` runs on macOS and the Swift compiler cannot execute
- **THEN** the report surfaces `swift_missing`, recommends installing or repairing Xcode Command Line Tools, and performs no installation action

#### Scenario: Setup remains read-only

- **WHEN** `$codex-setup` completes in any readiness state
- **THEN** OAuth files, plugin files, PATH, permissions, and network state remain unchanged

<!-- @trace
source: add-native-codex-plugin
updated: 2026-08-10
code:
  - THIRD_PARTY_NOTICES.md
  - tests/codex-plugin.sh
  - scripts/generate-codex-skills.sh
  - tests/rescue.sh
  - plugins/codex-pro/runtime/codex-pro-call
  - skills/codex-review/SKILL.md
  - .codex/skills/codex-setup/SKILL.md
  - .codex/skills/codex-adversarial-review/SKILL.md
  - tests/adversarial-review.sh
  - tests/review.sh
  - tests/setup.sh
  - tests/run-dispatcher.sh
  - plugins/codex-pro/THIRD_PARTY_NOTICES.md
  - tests/codex-runtime.sh
  - AGENTS.md
  - plugins/codex-pro/runtime/codex-call
  - skills/codex-adversarial-review/SKILL.md
  - tests/run.sh
  - .codex/skills/codex-review/SKILL.md
  - tests/codex-skills-parity.sh
  - .codex/skills/codex-rescue/SKILL.md
  - plugins/codex-pro/LICENSE
  - scripts/codex-bundle-resources.manifest
  - skills/codex-setup/SKILL.md
  - skills/codex-rescue/SKILL.md
-->

---
### Requirement: Setup reports the sign-in route

`/codex-pro:codex-setup` SHALL report which sign-in route is selected, in a line of its own after the readiness table and outside the table's count of checks needing attention. It SHALL resolve the route with the shared profile resolver, SHALL NOT read or print any API key, and SHALL NOT run `api_key_helper`. When the route is `api-key` it SHALL say that this version has no API-key transport and that producers stop with `auth_unsupported` without falling back. When the profile cannot be parsed it SHALL say that the route cannot be determined and repeat the resolver's message. When the resolver could not run, it SHALL say that `python3` is missing or cannot run, and not that the profile is wrong. When an API key is exported in the environment and the route is `chatgpt`, it SHALL say that the exported key does not select the route.

#### Scenario: Default route

- **WHEN** no profile sets `auth`
- **THEN** the report SHALL say the ChatGPT sign-in is in use and the API key route is not selected

#### Scenario: Exported key without a selection

- **WHEN** `OPENAI_API_KEY` is set and no profile sets `auth`
- **THEN** the report SHALL say the exported key does not select the API-key route
- **AND** the key's value SHALL NOT appear in the report

#### Scenario: Python cannot run the resolver

- **WHEN** the resolver leaves no `profile_invalid` message, because `python3` is missing or cannot run
- **THEN** the report SHALL say that the route cannot be determined because `python3` is missing or cannot run, with the message that was printed

<!-- @trace
source: idd-18-19-35-profile-resolver-and-sign-in-route
updated: 2026-12-16
code:
  - plugins/codex-pro/references/resolve_profile.py
  - plugins/codex-pro/references/profile-contract.md
  - plugins/codex-pro/skills/codex-config/SKILL.md
  - plugins/codex-pro/skills/codex-setup/SKILL.md
  - tests/config.sh
-->

<!-- @trace
source: idd-82-review-leftovers
updated: 2026-12-30
code:
  - .codex/skills/codex-setup/SKILL.md
  - .codex/skills/codex-status/SKILL.md
  - .codex/skills/codex-visual-xval/SKILL.md
  - .codex/skills/codex-visual-xval/scripts/xval.py
  - CHANGELOG.md
  - plugins/codex-pro/skills/codex-setup/SKILL.md
  - plugins/codex-pro/skills/codex-status/SKILL.md
  - plugins/codex-pro/skills/codex-visual-xval/SKILL.md
  - plugins/codex-pro/skills/codex-visual-xval/scripts/xval.py
  - skills/codex-setup/SKILL.md
  - skills/codex-status/SKILL.md
  - skills/codex-visual-xval/SKILL.md
  - skills/codex-visual-xval/scripts/xval.py
  - tests/lib/inline_python.py
  - tests/setup.sh
  - tests/static.sh
  - tests/status.sh
  - tests/verified.sh
  - tests/visual-xval.sh
-->

---
### Requirement: OAuth check reports the file mode alone

For a readable `~/.codex/auth.json` the OAuth check of the setup skill, in the Claude Code plugin and in the generated Codex bundles alike, SHALL print one line, `readable mode=<octal permission bits>`, and nothing else, with BSD `stat` and with GNU `stat`.

#### Scenario: The mode is reported alone

- **WHEN** the check's block runs with a readable token file
- **THEN** its whole output is `readable mode=` followed by the permission bits of the file

##### Example: GNU and BSD stat

| Permission bits of the token file | Whole output |
| --------------------------------- | ------------ |
| 600 | `readable mode=600` |
| 644 | `readable mode=644` |


<!-- @trace
source: idd-60-github-actions-suite
updated: 2026-12-25
code:
  - .codex/skills/codex-setup/SKILL.md
  - .github/workflows/tests.yml
  - CHANGELOG.md
  - CLAUDE.md
  - plugins/codex-pro/skills/codex-setup/SKILL.md
  - skills/codex-setup/SKILL.md
  - tests/codex-plugin.sh
  - tests/codex-runtime.sh
  - tests/lib/assert.sh
  - tests/run-dispatcher.sh
  - tests/run.sh
  - tests/setup.sh
  - tests/static.sh
  - tests/verified.sh
  - tests/visual-xval.sh
-->
