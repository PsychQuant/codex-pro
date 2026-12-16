## MODIFIED Requirements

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
