# batch Specification

## Purpose

The batch capability enables parallel content generation across multiple chunks of a large reference document using the Codex CLI. It exposes the `/codex-pro:codex-batch` skill, which collects user parameters (reference file, chunk list, prompt template, output directory, model, reasoning effort), generates a shell script derived from a bundled template, and orchestrates fan-out parallel `codex exec --full-auto` invocations. The skill is an explicit exception to the plugin's default "no subprocess spawn" constraint: batch's shell-level job control (background processes plus `wait`) is the idiomatic solution for parallel job orchestration, and other skills must not cite this exception as precedent.

## Requirements

### Requirement: Batch skill registration and parameter collection

The plugin SHALL expose a `/codex-pro:codex-batch` skill triggered by Claude Code's skill invocation mechanism. The skill MUST be declared in `plugins/codex-pro/skills/codex-batch/SKILL.md` with a YAML frontmatter containing `name: codex-batch`, a `description` block describing its batch generation purpose, an `argument-hint`, and an `allowed-tools` list including `Bash` (required for spawning `codex exec`). Upon invocation the skill SHALL collect the following parameters from the user (skipping any already supplied through the slash argument): reference file path, chunk specification, prompt template, output directory, model identifier (default `gpt-5.6-sol`), and reasoning effort (default `xhigh`).

#### Scenario: Skill is discoverable after plugin install

- **WHEN** a developer has installed the `codex-pro` plugin via the `codex-pro` marketplace (or loaded it via `--plugin-dir`)
- **AND** invokes `/codex-pro:codex-batch` in Claude Code
- **THEN** Claude triggers the `codex-batch` skill from `plugins/codex-pro/skills/codex-batch/SKILL.md`
- **AND** the skill is listed under the plugin namespace in `/help` output

#### Scenario: Skill prompts for required parameters

- **WHEN** the user invokes `/codex-pro:codex-batch` without supplying full parameters in the slash argument
- **THEN** the skill SHALL request each missing required parameter individually before proceeding (reference file, chunk specification, prompt template, output directory)
- **AND** the skill SHALL apply default values `gpt-5.6-sol` for model and `xhigh` for reasoning effort when the user omits them


<!-- @trace
source: bump-default-model-gpt56sol
updated: 2026-07-11
code:
  - plugins/codex-pro/skills/codex-rescue/SKILL.md
  - tests/adversarial-review.sh
  - plugins/codex-pro/skills/codex-batch/references/script-template.sh
  - CLAUDE.md
  - plugins/codex-pro/skills/codex-batch/SKILL.md
  - plugins/codex-pro/skills/codex-config/SKILL.md
  - tests/static.sh
  - plugins/codex-pro/skills/codex-review/SKILL.md
  - tests/status.sh
  - tests/config.sh
  - tests/batch.sh
  - README.md
  - plugins/codex-pro/skills/codex-adversarial-review/SKILL.md
-->

---
### Requirement: Batch script generation uses bundled template

The skill SHALL generate the executable shell script for parallel batch execution by deriving it from `plugins/codex-pro/skills/codex-batch/references/script-template.sh`, and SHALL write the user's prompt template to a separate file `prompt-template.txt` next to the generated script. That template file MUST be present alongside the skill. The template is maintained in this repository (it is no longer byte-identical to the upstream `codex-batch` plugin template); its sha256 is pinned in the tests so that a change to it is deliberate.

The template and every script generated from it SHALL treat user-supplied values as data and never as shell source:

- The template MUST NOT contain `eval`, MUST NOT contain a heredoc, and MUST NOT place a placeholder inside double quotes. Each placeholder is filled inside single quotes, with a single quote in the value written as `'\''`.
- The prompt MUST be read from `prompt-template.txt` at run time. Only the literal tokens `${ch}` and `${chunk_name}` SHALL be replaced, by plain string replacement; every other byte of the prompt SHALL reach `codex exec` unchanged.
- In the output filename pattern only the literal token `${ch}` SHALL be replaced. The resulting name MUST be a plain file name (not empty, not `.` or `..`, no `/`) and MUST NOT be an existing symbolic link; otherwise the script SHALL stop with an error before any chunk starts.
- A chunk id MUST consist of letters, digits, dot, underscore and hyphen only (and not be `.` or `..`); the script SHALL check every id, including ids given on the command line, before any chunk starts.

#### Scenario: Template file accompanies skill

- **WHEN** the plugin is installed
- **THEN** `plugins/codex-pro/skills/codex-batch/references/script-template.sh` MUST exist and be readable

#### Scenario: Generated script matches template structure

- **WHEN** the skill generates a batch script for a given parameter set
- **THEN** the script content MUST be derived from `references/script-template.sh` (with user-supplied parameters substituted into the template's placeholders)
- **AND** the script MUST contain a `codex exec --full-auto` invocation

#### Scenario: Shell syntax in a value is not run

- **WHEN** a script is generated with a prompt, an output pattern, a chunk name, a model and a reference path that each contain a command substitution
- **AND** the script runs
- **THEN** none of the command substitutions is executed
- **AND** the prompt that `codex exec` receives equals `prompt-template.txt` with `${ch}` and `${chunk_name}` replaced, byte for byte, including `$x$`, backslashes and backticks

#### Scenario: Output stays inside the output directory

- **WHEN** the output pattern contains a `/`, or a chunk id given on the command line contains a character outside letters, digits, dot, underscore and hyphen
- **THEN** the script exits non-zero before starting any chunk and writes no output file

<!-- @trace
source: idd-11-batch-values-as-data
updated: 2026-12-16
code:
  - plugins/codex-pro/skills/codex-batch/references/script-template.sh
  - plugins/codex-pro/skills/codex-batch/SKILL.md
  - tests/batch.sh
  - tests/static.sh
-->


---
### Requirement: Parallel job orchestration via subprocess

The skill SHALL orchestrate per-chunk parallel `codex exec --full-auto` invocations using shell-level subprocess control (background processes and synchronisation primitives such as `wait`). This subprocess-based orchestration is an explicit exception to the codex-pro design constraint that disallows subprocess spawning for Codex (the design constraint targets single-shot calls; batch fan-out is a different class of problem). Other skills in the `codex-pro` plugin MUST NOT take this exception as precedent.

#### Scenario: Per-chunk codex exec runs in parallel

- **WHEN** the generated script is executed with N chunks
- **THEN** up to N `codex exec --full-auto` subprocesses MAY run concurrently (subject to user-configurable concurrency limits in the template)
- **AND** the script MUST report progress (per-chunk start, completion, or failure) so the user sees ongoing status without waiting silently

#### Scenario: Per-chunk output isolation

- **WHEN** the generated script completes execution
- **THEN** each chunk's Codex output MUST be written to a separate file inside the user-specified output directory
- **AND** a chunk failure MUST NOT corrupt or partially write any other chunk's output file
