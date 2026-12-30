## MODIFIED Requirements

### Requirement: Static layer enforces structural invariants

The static layer at `tests/static.sh` SHALL verify the structural correctness of codex-pro artifacts without executing any skill behaviour. It MUST parse `.claude-plugin/marketplace.json` and `plugins/codex-pro/.claude-plugin/plugin.json` with `python3 -c "import json; json.load(open(...))"`, MUST parse the YAML frontmatter of every `SKILL.md` under `plugins/codex-pro/skills/`, MUST run `bash -n` on every `*.sh` file under `tests/`, on the bundle generator below `scripts/`, on `plugins/codex-pro/runtime/codex-pro-call` and on every `*.sh` file below a skill's `scripts/` or `references/` directory in `plugins/codex-pro/skills/`, MUST verify byte-identical preservation of `script-template.sh` against a hardcoded sha256, and MUST verify namespace consistency across CLAUDE.md, README.md, and main spec files.

#### Scenario: Manifest JSON parses and name alignment holds

- **WHEN** the static layer runs
- **THEN** both `.claude-plugin/marketplace.json` and `plugins/codex-pro/.claude-plugin/plugin.json` parse as valid JSON
- **AND** `marketplace.json` declares `name == "codex-pro"`
- **AND** `marketplace.json` `plugins[0].name == "codex-pro"`
- **AND** `plugin.json` declares `name == "codex-pro"`

#### Scenario: SKILL.md frontmatter parses

- **WHEN** the static layer runs
- **THEN** each `SKILL.md` under `plugins/codex-pro/skills/` has a valid YAML frontmatter
- **AND** the `name` field equals the immediate parent directory basename (e.g., `skills/codex-setup/SKILL.md` has `name: codex-setup`)
- **AND** the `allowed-tools` field contains `Bash`

#### Scenario: Batch template pinned by hash

- **WHEN** the static layer runs
- **THEN** `shasum -a 256` on `plugins/codex-pro/skills/codex-batch/references/script-template.sh` produces the hardcoded reference hash
- **AND** `tests/batch.sh` holds the same hash, so a change to the template has to be made in three places on purpose

##### Example: reference hash

- **GIVEN** the hardcoded sha256 reference value `ecff509b2782686519054d37011e6f7e2f294b8d4eb6e426397693d04e047787` (recorded when the template stopped running user values as shell source, #11 and #38)
- **WHEN** the static layer reads the bundled template at its current location
- **THEN** the computed hash equals the reference value byte-for-byte

#### Scenario: Batch scripts treat values as data

- **WHEN** `tests/batch.sh` runs
- **THEN** it fills the template the way the skill is told to, runs the result against a stand-in for `codex`, and checks that a prompt with `$x$`, backslashes, backticks and command substitutions arrives unchanged, that no command substitution in any value runs, and that an output pattern with a directory part, an invalid chunk id, an output file that is a symbolic link and a missing prompt file each stop the script

#### Scenario: Namespace consistency holds across artifacts

- **WHEN** the static layer runs
- **THEN** the obsolete namespace prefix `/codex-pro-setup` does NOT appear in CLAUDE.md, README.md, or main specs
- **AND** the obsolete plugin name `codex-pro-setup` does NOT appear in `.claude-plugin/marketplace.json` or `plugins/codex-pro/.claude-plugin/plugin.json`
- **AND** the canonical namespace `/codex-pro:` appears in CLAUDE.md, README.md, and main specs

---
### Requirement: Test dispatcher honors layer process status

`tests/run.sh` SHALL preserve each layer process exit status and SHALL require both a zero process status and a parsed summary with zero failures before counting a summarized layer as passing. A non-zero layer without a summary and a non-zero layer that prints a zero-failure summary MUST both count as failed layers and MUST make the aggregate command exit non-zero. The regression SHALL run through an isolated fixture layer directory so it does not execute the normal suite recursively. A check that did not run SHALL NOT count as a pass: under bash 4 or later a layer that calls a command or helper that does not exist SHALL end with a non-zero status, and under every bash the dispatcher SHALL count a layer as failed when the output of the layer holds the message "command not found" for one of its own scripts; a layer SHALL stop with a non-zero status before its first check when no temporary directory can be made; a layer SHALL make its fixture repositories only in its own directories, also when variables of git, as in a git hook, name another repository; a helper that compares two texts SHALL fail when it does not get three arguments; a check that reads the answer of another program SHALL pass only on the whole expected answer, and a check that a process is gone SHALL fail when the process was never recorded.

#### Scenario: Fatal layer without summary fails aggregate gate

- **WHEN** a fixture layer prints a fatal diagnostic, emits no summary, and exits non-zero
- **THEN** the dispatcher records a failed layer with the original exit status and exits non-zero

#### Scenario: Non-zero layer cannot hide behind a passing summary

- **WHEN** a fixture layer prints a syntactically valid zero-failure summary and then exits non-zero
- **THEN** the dispatcher records the layer as failed and exits non-zero

#### Scenario: A helper that does not exist fails its layer

- **WHEN** a layer that uses `tests/lib/assert.sh` calls a helper that is not defined, under bash 4 or later, also in a subshell
- **THEN** the layer names it, ends with a non-zero status before its summary, and the dispatcher records it as failed

#### Scenario: A layer without a temporary directory stops

- **WHEN** `mktemp -d` fails for a layer that uses `tests/lib/assert.sh`
- **THEN** the layer says so and ends with a non-zero status, runs none of its checks, and writes no fixture into the root directory

#### Scenario: Fixtures stay out of the caller's repository

- **WHEN** a layer that uses `tests/lib/assert.sh` makes a fixture repository while `GIT_DIR` and `GIT_WORK_TREE` name another repository
- **THEN** the fixture gets its commit, and the other repository gets neither a commit nor a changed setting

---
### Requirement: Continuous integration runs the automated layers

The repository SHALL have a GitHub Actions workflow at `.github/workflows/tests.yml` for every pull request and for every push to `main`. It SHALL run `bash tests/run.sh` on a standard GitHub-hosted Linux runner. On a standard GitHub-hosted macOS runner it SHALL run what only a Mac can show: the layers `static` (its `bash -n` with the system's bash), `codex-plugin` (its checker with the system's Python), `setup`, `codex-runtime`, `batch`, `review`, `rescue`, `adversarial-review`, `status`, `result`, `config` and `verified` with the `bash` and the `python3` of the system, the layer `visual-xval` with a `python3` that is new enough for it (3.10), and `bash tests/codex-runtime.sh --smoke`; each of the three also when one before it failed. A failure on one system SHALL NOT cancel the run on the other. The workflow SHALL give its token no permission beyond reading the repository contents, SHALL use no secret, SHALL NOT use the `pull_request_target` event, and SHALL NOT run `tests/e2e.sh` or any other command that calls Codex. `tests/static.sh` SHALL compare the file, without its comments and blank lines, with the text that has these properties, so that any other change to it fails too. It SHALL refuse a character that is not printable ASCII, because YAML ends a comment at some of them, and that text SHALL hold no command that stands on more than one line, because a line that starts with `#` would then be part of the command.

#### Scenario: A pull request gets both results

- **WHEN** a commit is pushed to a pull request
- **THEN** the workflow runs every layer on Linux and the layers for macOS on macOS, and reports one result for each system

#### Scenario: A weakened workflow fails the static layer

- **WHEN** the workflow file loses one of the required properties, or gains a line that takes one away
- **THEN** `tests/static.sh` fails and prints the lines that differ

##### Example: properties of the workflow

| Change to a copy of the workflow | The check names |
| -------------------------------- | --------------- |
| the macOS job moves to Linux | `macos-latest` |
| the Linux job moves to another runner | `ubuntu-latest` |
| `pull_request:` becomes `pull_request_target:` | `pull_request` |
| `contents: read` becomes `contents: write` | `contents: read` |
| a step reads `secrets.TOKEN` | `secrets` |
| a step runs `bash tests/e2e.sh` | `tests/e2e.sh` |
| the step that runs `bash tests/run.sh` is removed | `tests/run.sh` |
| a layer is taken off the macOS job | `verified` |
| the step that runs `visual-xval` on macOS is removed | `tests/run.sh visual-xval` |
| the macOS job no longer uses the tools of the system | `PATH=/usr/bin` |
| the smoke test step is removed | `--smoke` |
| a step gets a condition | `if: github.event_name == 'push'` |
| the job may fail without a red result | `continue-on-error` |
| an event gets a filter on paths | `paths` |
| the file is missing | `missing` |

---
### Requirement: Codex installation e2e checklist

The manual e2e checklist SHALL document a disposable Codex CLI marketplace install and a Codex App install from the native package. It SHALL require a new task after installation and SHALL cover `$codex-setup`, one pure local consumer, one producer against a small fixture diff, absence of Claude plugin PATH injection, result-file verification, update or reinstall, the switch to an earlier version and back, and cleanup or rollback.

The skills belong to the installed commit. The checklist SHALL name every skill that its own commit ships, and SHALL say that a version tag is tested with the checklist of the commit that the tag points to, and with the one on `main` when the tag is older than this rule. The checklist and the install texts in `README.md` and `AGENTS.md` SHALL NOT state how many skills there are. The checklist SHALL hold a test record with the `--ref`, the resolved commit, the manifest version, and the runtime SHA-256, and with one row for each step that fills it in.

#### Scenario: Reviewer can reproduce native installation

- **WHEN** a release reviewer follows the checklist on a clean macOS Codex environment
- **THEN** the reviewer can install `codex-pro`, see every skill of the installed version in a new task, verify bundled readiness, run a consumer, and produce a structured review result without installing `parallel-ai-agents`

No executable check: the steps need a clean macOS account, a signed-in Codex CLI, and the network.

#### Scenario: Codex App visual gate remains explicit

- **WHEN** automated tests complete
- **THEN** the checklist still requires manual confirmation of plugin listing, install state, skill visibility in a new task, and uninstall or rollback behavior in the Codex App

No executable check: only a person can see the Codex App.

#### Scenario: The checklist belongs to the commit it is in

- **WHEN** `tests/codex-plugin.sh` compares the checklist with the commit it runs in
- **THEN** the step that lists the skills names exactly the shipped skills
- **AND** no install text states a number of skills
- **AND** the test record has one row for each step that fills it in
- **AND** every `--ref v<version>` in the install texts and every version tag in the checklist names the release of that commit, every `--ref` placeholder is in quotes, and `README.md` and the checklist give the steps of a switch to another version in their order

##### Example: N2 names the skills of its own commit

- **GIVEN** the directories below `plugins/codex-pro/skills/` that hold a `SKILL.md`
- **WHEN** the test reads the names in the step of N2 that lists the skills
- **THEN** the names equal the directories, with none missing and none added
