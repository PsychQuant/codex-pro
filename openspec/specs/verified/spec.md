# verified Specification

## Purpose

Verified delegation: hand a task that has an objective check to Codex in a sandboxed copy of a work directory, and accept the result only when the check passes in a directory the harness builds and runs itself. The capability is a bounded exception to Design constraint #1.

## Requirements

### Requirement: Isolated Python interpreters for verified runs

The skill SHALL invoke `verified.py` with `-I -B -X utf8`. The detached supervisor SHALL also start with these flags. User-specified checks SHALL keep the caller's environment.

#### Scenario: A project on PYTHONPATH shadows json

- **WHEN** the shipped start command launches its supervisor with a project `json.py` on `PYTHONPATH`
- **THEN** neither interpreter loads or caches the project module and the supervisor still evaluates the check

---
### Requirement: Verified skill registration

The plugin SHALL expose a `/codex-pro:codex-verified` skill at `plugins/codex-pro/skills/codex-verified/SKILL.md` with frontmatter `name: codex-verified`, and a harness at `scripts/verified.py` inside the skill directory that runs on Python 3.9 with the standard library only. The skill SHALL be listed in `scripts/codex-skills.manifest` and generated into both native bundles.

#### Scenario: The skill is discoverable on both hosts

- **WHEN** the generator runs
- **THEN** `skills/codex-verified/SKILL.md` and `skills/codex-verified/scripts/verified.py` SHALL exist in both native bundles
- **AND** the native skill SHALL be invoked as `$codex-verified`

<!-- @trace
source: idd-21-verified-delegation
updated: 2026-12-16
code:
  - plugins/codex-pro/skills/codex-verified/scripts/verified.py
  - plugins/codex-pro/skills/codex-verified/SKILL.md
  - tests/verified.sh
-->


### Requirement: Bounded exception to Design constraint #1

The skill SHALL run Codex through `codex exec -s workspace-write`, and the harness SHALL enforce every bound itself: the agent's standard input SHALL be closed; its output SHALL go to a file, with no pipe read by the harness; it SHALL run in its own process group; at the time limit the harness SHALL send SIGTERM to the whole group and SIGKILL after a short grace period; no failure SHALL be retried; and every outcome, including a timeout, an abort and an error of the harness itself, SHALL have a result file. `CLAUDE.md` SHALL state the exception and its bounds next to Design constraint #1. No other skill SHALL cite this exception as precedent.

#### Scenario: The time limit kills the whole group

- **WHEN** the agent, or a process it started, is still running at the time limit
- **THEN** every process of the agent's group SHALL be ended
- **AND** the outcome SHALL be `timeout` with a result file, and nothing SHALL be checked or accepted

#### Scenario: A failure of the agent is classified and not retried

- **WHEN** `codex exec` ends with a non-zero status
- **THEN** the outcome SHALL be `failed` with class `rate_limit`, `oauth_invalid` or `backend_error`
- **AND** the check SHALL NOT be run and no second run SHALL be started

<!-- @trace
source: idd-21-verified-delegation
updated: 2026-12-16
code:
  - plugins/codex-pro/skills/codex-verified/scripts/verified.py
  - plugins/codex-pro/skills/codex-verified/SKILL.md
  - tests/verified.sh
-->


### Requirement: Only the harness's own check decides

The harness SHALL copy the caller's work directory twice before the run: one copy kept as given, one for the agent. The caller's directory SHALL NOT be written to. After the agent ends normally, the harness SHALL build a verify directory from the copy kept as given and bring into it only what the spec lets the agent change: a whole editable file, or, for an editable file with a start and an end marker line, only the lines between the two markers, the rest of that file being rebuilt from the original. The harness SHALL then run the check command, given as a list of arguments, with the verify directory as its working directory, standard input closed, in its own process group and under its own time limit. A result SHALL be accepted only when that run exits with status 0 and prints a line equal to the pass token. The agent's reply SHALL NOT be used for the outcome.

#### Scenario: A claim of success without a passing check is rejected

- **WHEN** the agent ends normally and says the check passes, but the harness's own run of the check does not pass
- **THEN** the outcome SHALL be `rejected` with class `check_failed`
- **AND** no file SHALL be placed in the accepted directory

#### Scenario: The agent rewrites the check

- **WHEN** the agent replaces the check script in its copy with one that always prints the pass token
- **THEN** the harness SHALL run the caller's check, not the agent's
- **AND** the outcome SHALL depend on the caller's check alone

#### Scenario: Changes outside the editable region are discarded

- **WHEN** the agent changes an editable file outside its marker lines, or adds a file the spec does not list
- **THEN** those changes SHALL NOT be present in the verify directory
- **AND** the accepted copy of the file SHALL hold the original text outside the markers

#### Scenario: Read-back rules

- **WHEN** an editable file is missing after the run, is a symbolic link, is reached through a linked directory, is larger than the size limit, or no longer holds each marker line exactly once in order
- **THEN** the outcome SHALL be `rejected` with class `readback_invalid`
- **AND** a link's target SHALL NOT be read

#### Scenario: The pass token is a whole line

- **WHEN** the check exits 0 and prints the pass token only as part of a longer line
- **THEN** the result SHALL NOT be accepted

<!-- @trace
source: idd-21-verified-delegation
updated: 2026-12-16
code:
  - plugins/codex-pro/skills/codex-verified/scripts/verified.py
  - plugins/codex-pro/skills/codex-verified/SKILL.md
  - tests/verified.sh
-->


### Requirement: Spec validation before anything starts

The harness SHALL refuse, with `target_invalid` and without creating a run, a spec whose work directory or task file is missing, whose check is not a non-empty list of arguments, whose pass token is empty, whose editable list is empty or names an absolute path, a path that leaves the work directory, or the check command itself, whose markers are not given as a pair, whose time limits are outside their ranges, or that holds an unknown key.

#### Scenario: An editable path outside the work directory

- **WHEN** the spec lists `../file` or an absolute path as editable
- **THEN** `start` SHALL print `target_invalid` and SHALL create no run directory

<!-- @trace
source: idd-21-verified-delegation
updated: 2026-12-16
code:
  - plugins/codex-pro/skills/codex-verified/scripts/verified.py
  - plugins/codex-pro/skills/codex-verified/SKILL.md
  - tests/verified.sh
-->


### Requirement: Start and poll

`start` SHALL return within seconds after starting a detached supervisor and SHALL print the run directory. `poll --run <run> --wait <1-100>` SHALL print exactly one of `RUNNING`, `ACCEPTED <result file>`, `REJECTED <result file>`, `TIMEOUT <result file>`, `FAILED <class> <result file>`, with exit status 0, 0, 2, 3 and 2. `abort --run <run>` SHALL end a run that is still going, and that run SHALL end as `FAILED aborted` with a result file. When the supervisor is gone and left no outcome, `poll` SHALL report `FAILED supervisor_lost` and SHALL NOT report success. The skill SHALL wait by polling, with a bound on the number of polls derived from the time limits, and SHALL NOT leave a run in the background and end its turn.

#### Scenario: A long run is waited for in short calls

- **WHEN** the agent needs longer than one foreground command may run
- **THEN** each poll SHALL return within its `--wait`
- **AND** the outcome SHALL be the one the harness recorded, whichever poll reads it

<!-- @trace
source: idd-21-verified-delegation
updated: 2026-12-16
code:
  - plugins/codex-pro/skills/codex-verified/scripts/verified.py
  - plugins/codex-pro/skills/codex-verified/SKILL.md
  - tests/verified.sh
-->


### Requirement: Result file and run directory

Every run SHALL write `.codex-pro/verified-<timestamp>-<id>.md` with frontmatter `skill`, `outcome`, `target`, `model`, `effort`, `timestamp`, `check`, `pass_token`, `codex_seconds`, `check_seconds`, `run`, and `error` when the outcome is not `accepted`, and a body with the outcome, the accepted files with their SHA-256, the output of the harness's own check, and the agent's last message marked as not trusted. The run directory SHALL be created with mode 0700 and SHALL keep the copy as given, the agent's copy, the verify directory, the accepted files and the logs. The skill SHALL NOT copy accepted files back into the caller's directory by itself.

#### Scenario: An accepted run

- **WHEN** the harness's check passes
- **THEN** the result file SHALL say `outcome: accepted` and list each accepted file with its SHA-256
- **AND** the accepted files SHALL be in the run's accepted directory

<!-- @trace
source: idd-21-verified-delegation
updated: 2026-12-16
code:
  - plugins/codex-pro/skills/codex-verified/scripts/verified.py
  - plugins/codex-pro/skills/codex-verified/SKILL.md
  - tests/verified.sh
-->

