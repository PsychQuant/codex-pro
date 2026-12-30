# config Specification

## Purpose

TBD - created by archiving change 'config-profile-mechanism'. Update Purpose after archive.

## Requirements

### Requirement: Profile consumers isolate the resolver

Calls to the bundled `resolve_profile.py` in skills and reference examples SHALL start Python with `-I -B -X utf8`.

#### Scenario: A project on PYTHONPATH defines a standard module

- **WHEN** a valid profile is resolved from a project on `PYTHONPATH` containing its own `json.py`
- **THEN** the result matches the clean project and no project module is loaded or cached

---
### Requirement: Config skill registration with zero-argument display

The plugin SHALL expose a `/codex-pro:codex-config` skill registered at `plugins/codex-pro/skills/codex-config/SKILL.md` with a YAML frontmatter declaring `name: codex-config`, a descriptive `description` block whose trigger keywords are codex-qualified — `codex profile` / `codex config` / `show resolved profile` / `which model` — and MUST NOT list the bare standalone terms `設定`, `配置`, `settings`, or `config` as trigger keywords (these generic terms caused the collision with the system `/config` command that this change resolves). The `allowed-tools` list MUST contain at least `Bash` (for filesystem scan + python3 parse) and `Read` (for profile YAML inspection). The skill SHALL accept zero arguments. Any argument SHALL be silently ignored (the script still proceeds to display the profile — argument has no effect on output).

#### Scenario: Skill is registered and discoverable

- **WHEN** the plugin is installed
- **THEN** `plugins/codex-pro/skills/codex-config/SKILL.md` MUST exist with valid YAML frontmatter
- **AND** the frontmatter `name` field MUST equal `codex-config`
- **AND** the frontmatter `allowed-tools` MUST contain both `Bash` and `Read`
- **AND** the frontmatter `description` MUST contain the substring `profile`
- **AND** the frontmatter `description` MUST NOT contain the bare standalone trigger terms `設定` or `配置`

#### Scenario: Zero-argument invocation displays resolved profile

- **WHEN** a user invokes `/codex-pro:codex-config` with no arguments
- **THEN** the skill SHALL emit a 6-row markdown table to stdout with columns `field`, `resolved value`, `source`
- **AND** the skill SHALL emit two informational lines: `Global profile: ~/.codex-pro/profile.yaml (exists / does not exist)` and a `Project profile:` line that names the file that was found, relative to the working directory, or says that none exists and up to which directory it looked
- **AND** the skill SHALL exit 0

#### Scenario: Argument is silently ignored

- **WHEN** a user invokes `/codex-pro:codex-config something extra` or `/codex-pro:codex-config --flag`
- **THEN** the skill SHALL proceed to display the resolved profile as if invoked with no argument
- **AND** the skill SHALL exit 0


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

---
### Requirement: Config invocation is read-only consumer with no Codex interaction

The skill SHALL NOT invoke `codex-call` and SHALL NOT spawn the `codex` CLI. The skill SHALL NOT write, modify, or delete any file. The skill SHALL NOT create `~/.codex-pro/` or `<project>/.codex-pro/` directories. The skill body in `SKILL.md` MUST NOT contain the literal strings `codex-call` or `codex exec`. This places `config` in the codex-pro read-only consumer category alongside `setup` / `status` / `result` / `cancel`, in deliberate contrast to mutating producer skills (`review` / `rescue` / `adversarial-review`) and the `batch` exception.

#### Scenario: SKILL.md does not invoke codex-call or codex exec

- **WHEN** the static layer inspects `plugins/codex-pro/skills/codex-config/SKILL.md`
- **THEN** the body MUST NOT contain the literal string `codex-call`
- **AND** the body MUST NOT contain the literal string `codex exec`

#### Scenario: Skill does not mutate any file or directory

- **WHEN** the skill runs end-to-end against any profile state (both missing / only global / only project / mixed)
- **THEN** no file SHALL be created, modified, or deleted
- **AND** no directory SHALL be created (specifically NOT `~/.codex-pro/` or `<project>/.codex-pro/`)


<!-- @trace
source: config-profile-mechanism
updated: 2026-06-07
code:
  - plugins/codex-pro/.claude-plugin/plugin.json
  - tests/config.sh
  - plugins/codex-pro/skills/codex-review/SKILL.md
  - tests/e2e-checklist.md
  - tests/review.sh
  - CLAUDE.md
  - plugins/codex-pro/skills/codex-rescue/SKILL.md
  - plugins/codex-pro/skills/codex-adversarial-review/SKILL.md
  - README.md
  - tests/e2e.sh
  - tests/run.sh
  - tests/adversarial-review.sh
  - plugins/codex-pro/skills/codex-config/SKILL.md
  - tests/lib/e2e-fixtures.sh
  - tests/rescue.sh
-->

---
### Requirement: Config profile resolution algorithm — two-layer with project priority

The effective profile SHALL be resolved from two files: (1) `~/.codex-pro/profile.yaml` as the global layer; (2) as the project layer, the nearest `.codex-pro/profile.yaml` found by walking up from the invocation working directory to the repository root, the first directory that holds `.git`, inclusive. Outside a repository the project layer SHALL be looked for in the working directory only. A project file that is the same file as the global one SHALL count as the global layer only. Field-level merging applies: a field present in the project layer SHALL override the same field in the global layer; a field present only in the global layer SHALL apply; a field absent from both layers SHALL fall back to the defaults in `references/defaults.json` (`model: gpt-5.6-sol`, `effort: xhigh`, `max_time: 600`, `auth: chatgpt`) and to empty for `focus_default` and `api_key_helper`. Resolution SHALL be lazy per invocation, with no caching between runs. A missing file SHALL be treated as an empty layer and SHALL NOT raise an error.

Parsing SHALL be strict. A line SHALL be blank, a comment whose first character is `#`, or `key: value` with the key in column 0, one space after the colon and no surrounding whitespace in the value. A quoted value, a comment after a value, an unknown key, a key set twice in one file, a value outside its field's shape, indentation, and any other YAML syntax SHALL stop the resolution with one line `error=profile_invalid layer=<global|project> file=<file> [line=<n>] reason=<reason>` and a non-zero exit. A bad line SHALL NOT be skipped, repaired, or replaced by a default, and no table SHALL be printed. Per-role overrides in `profile.yaml` are not supported.

#### Scenario: Both layers missing — all defaults

- **WHEN** the skill runs in an environment where no profile file exists in either layer
- **THEN** the resolved profile SHALL contain all defaults
- **AND** all rows in the output table SHALL show source `(default)`

#### Scenario: Only global layer — global wins for set fields

- **WHEN** the skill runs with `~/.codex-pro/profile.yaml` containing `model: gpt-5.0` and no project file
- **THEN** the resolved profile SHALL set `model` to `gpt-5.0` with source `global`
- **AND** the other fields SHALL show source `(default)`

#### Scenario: Project layer overrides global for set fields

- **WHEN** the global profile sets `model: gpt-5.0` and `max_time: 900` and the project profile sets `max_time: 1200`
- **THEN** the resolved profile SHALL set `model` to `gpt-5.0` with source `global`
- **AND** SHALL set `max_time` to `1200` with source `project`

#### Scenario: The project profile is found from a subdirectory

- **WHEN** a repository holds `.codex-pro/profile.yaml` at its root and the skill runs two directories below the root
- **THEN** the fields that file sets SHALL be resolved with source `project`
- **AND** the `Project profile:` line SHALL print `../../.codex-pro/profile.yaml (exists)`

#### Scenario: Outside a repository a parent's profile is not taken

- **WHEN** the working directory is in no repository and only its parent directory holds `.codex-pro/profile.yaml`
- **THEN** the project layer SHALL be empty

#### Scenario: A malformed line stops the resolution

- **WHEN** a profile file holds a quoted value, a comment after a value, an unknown key, a repeated key, or a value outside its field's shape
- **THEN** the resolver SHALL exit non-zero with `error=profile_invalid` naming the layer, the file and the line
- **AND** SHALL NOT print the table, and SHALL NOT fall back to the other layer or to a default for that file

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

---
### Requirement: Config schema is exactly 6 fields

The profile schema SHALL contain exactly 6 fields with the shapes and defaults specified below. The `/codex-pro:codex-config` output table SHALL contain exactly 6 rows, one per schema field, in the listed order.

| Field | Shape | Default | Used by |
| --- | --- | --- | --- |
| `model` | model identifier (letters, digits, `. _ : -`, at most 64) | `gpt-5.6-sol` | review / rescue / adversarial-review / visual-xval |
| `effort` | lowercase word | `xhigh` | review / rescue / adversarial-review / visual-xval |
| `max_time` | positive integer (seconds) | `600` | review / rescue / adversarial-review / visual-xval |
| `focus_default` | one line, at most 200 characters, may be empty | empty | adversarial-review only |
| `auth` | `chatgpt` or `api-key`; global layer only | `chatgpt` | the four producers |
| `api_key_helper` | one line, at most 500 characters, may be empty; global layer only | empty | reserved for the API-key transport; no skill runs it |

`max_findings`, `sandbox`, retry/backoff, timeout-per-skill, multi-profile, named profiles, per-role overrides, env-var overrides, model-escalation fields, and schema versioning are explicitly OUT of scope (the model-escalation field was evaluated and rejected during issue #3: `gpt-5.6-sol` is already the top available model on the codex-call path, so an escalation target does not exist).

#### Scenario: Output table has exactly 6 rows in canonical order

- **WHEN** a user invokes `/codex-pro:codex-config`
- **THEN** the output table body SHALL contain exactly 6 rows
- **AND** the rows SHALL appear in this order: `model`, `effort`, `max_time`, `focus_default`, `auth`, `api_key_helper`

##### Example: full default state

| field          | resolved value | source    |
| -------------- | -------------- | --------- |
| model          | gpt-5.6-sol    | (default) |
| effort         | xhigh          | (default) |
| max_time       | 600            | (default) |
| focus_default  |                | (default) |
| auth           | chatgpt        | (default) |
| api_key_helper |                | (default) |

#### Scenario: focus_default is read by adversarial-review only

- **WHEN** the resolved profile sets `focus_default: security` and `/codex-pro:codex-adversarial-review` is invoked WITHOUT a `--focus` argument
- **THEN** the adversarial-review skill SHALL use `security` as the focus value
- **WHEN** `/codex-pro:codex-review` or `/codex-pro:codex-rescue` is invoked under the same profile
- **THEN** the `focus_default` field SHALL NOT affect their behavior (silently unused)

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

---
### Requirement: One shared profile resolver

Every skill that resolves the profile (`codex-review`, `codex-rescue`, `codex-adversarial-review`, `codex-visual-xval`, `codex-config`) SHALL do so by running `references/resolve_profile.py` from its own bundle, and SHALL NOT carry a parser of its own. The resolver SHALL read files and print only: it SHALL NOT write a file and SHALL NOT run a command. It SHALL print each resolved value on its own line, or as one JSON object, so that no character in a value can shift another field. Producer result files SHALL stay under the working directory's `.codex-pro/`; where the profile was found does not move them.

#### Scenario: A value that holds a separator does not shift fields

- **WHEN** a profile sets `effort: high|low`
- **THEN** the resolver SHALL refuse the value with `error=profile_invalid`
- **AND** no producer SHALL send a request with the model, effort or max time taken from a shifted position

#### Scenario: A producer stops on an invalid profile

- **WHEN** a producer skill runs and the resolver exits non-zero
- **THEN** the producer SHALL send no request and SHALL write a failure result file with `error: profile_invalid`
- **AND** `codex-visual-xval` SHALL record the reason in the run's `profile.json` and stop at `ask` with `target_invalid`, naming the layer and the line without repeating the user's value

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


---
### Requirement: Sign-in route setting

Two sign-in routes SHALL be supported side by side: the ChatGPT sign-in, which is the default, and an OpenAI API key, selected only by an explicit choice. The route SHALL be resolved in this order: a producer's `--auth` flag, the `auth` field of the global profile, the default `chatgpt`. `auth` and `api_key_helper` in a project profile SHALL NOT be used, and a one-line notice SHALL say so. An API key exported in the environment SHALL NOT select the route. No skill SHALL switch routes by itself, in either direction. No skill SHALL store an API key, print one, or run `api_key_helper`. Until the bundled `codex-call` has an API-key transport, a producer whose route resolves to `api-key` SHALL stop before any request with the failure class `auth_unsupported` (`target_invalid` in `codex-visual-xval`, with the reason recorded). `codex-config` SHALL stay read-only and SHALL show the lines the user adds to the global profile to change the route. The failure classes `api_key_missing`, `api_key_invalid` and `api_billing` are reserved for the transport.

#### Scenario: A project profile cannot choose who pays

- **WHEN** the project profile sets `auth: api-key` and the global profile sets no `auth`
- **THEN** the resolved route SHALL be `chatgpt`
- **AND** the output SHALL carry a notice that the project setting was not used

#### Scenario: An exported key does not select the route

- **WHEN** `OPENAI_API_KEY` or `CODEX_API_KEY` is set in the environment and no `auth` is set
- **THEN** the resolved route SHALL be `chatgpt`
- **AND** the key's value SHALL NOT appear in any output

#### Scenario: The API-key route stops instead of falling back

- **WHEN** the route resolves to `api-key` in this version
- **THEN** the producer SHALL send no request, SHALL NOT use the ChatGPT sign-in instead, and SHALL report `auth_unsupported`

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

