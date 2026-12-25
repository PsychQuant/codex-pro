## MODIFIED Requirements

### Requirement: Status skill registration and argument parsing

The plugin SHALL expose a `/codex-pro:codex-status` skill registered at `plugins/codex-pro/skills/codex-status/SKILL.md` with a YAML frontmatter declaring `name: codex-status`, a descriptive `description` block whose trigger keywords are codex-qualified — `list codex result files` / `codex review history` / `過去 codex 結果列表` — and MUST NOT list the bare standalone term `狀態` as a trigger keyword. The `allowed-tools` list MUST contain at least `Bash` (which runs the one block of `SKILL.md`) and `Read`. The skill SHALL accept an optional `--skill <name>` flag where `<name>` is one of the producer result-file prefixes `review`, `rescue`, `adversarial-review`, `visual-xval`, `verified` (bare producer identifiers — result-file naming is intentionally decoupled from the `codex-`-prefixed invocation name and is unchanged by this rename). The value SHALL be passed in the first line of the block, `SKILL_FILTER=''`, which stays empty when the flag is not given. Any other flag or positional argument SHALL be rejected with a usage hint.

#### Scenario: Skill is registered and discoverable

- **WHEN** the plugin is installed
- **THEN** `plugins/codex-pro/skills/codex-status/SKILL.md` MUST exist with valid YAML frontmatter
- **AND** the frontmatter `name` field MUST equal `codex-status`
- **AND** the frontmatter `allowed-tools` MUST contain both `Bash` and `Read`

#### Scenario: --skill filter parses a valid producer name

- **WHEN** a user invokes `/codex-pro:codex-status --skill review`
- **THEN** the skill SHALL filter the listing to only `review-*.md` filenames
- **AND** the skill SHALL accept `--skill rescue`, `--skill adversarial-review`, `--skill visual-xval`, and `--skill verified` identically

#### Scenario: Invalid --skill value is rejected

- **WHEN** a user invokes `/codex-pro:codex-status --skill bogus`
- **THEN** the skill SHALL emit a usage hint on stderr that lists the five accepted values
- **AND** the skill SHALL exit 2

#### Scenario: A filter without a match is informational

- **WHEN** `.codex-pro/` holds result files, and none of the producer that `--skill` names
- **THEN** the skill SHALL print one line that names the filter, and no table
- **AND** the skill SHALL exit 0

##### Example: no file of one producer

- **GIVEN** `.codex-pro/` holds only `review-20260601T120000Z.md`
- **WHEN** the block runs with `SKILL_FILTER='verified'`
- **THEN** it prints `No verified result files in .codex-pro/. Run /codex-pro:codex-verified to produce one.`

### Requirement: Status output is a markdown table of result file frontmatter summary

`SKILL.md` SHALL hold exactly one bash block, and that block alone SHALL print the whole answer: it scans `.codex-pro/`, applies the `--skill` filter, parses the frontmatter and prints the table or the note. No value passes from one Bash call to another. The block SHALL run its program with `python3 -I -B -X utf8`, so that no module is loaded from the user's directory, no bytecode is written, and files and output are UTF-8 in any locale. `tests/status.sh` SHALL run that block as it stands in the shipped `SKILL.md`, not a copy of it.

A result file is a regular file directly in `.codex-pro/` whose name ends in `.md` and does not start with a dot; a symbolic link, a directory or a FIFO is not one. `.codex-pro` itself MAY be a symbolic link to a directory. The block SHALL parse YAML frontmatter from each result file, and emit a markdown table to stdout with the columns (in order): `filename`, `skill type`, `target / task`, `outcome summary`, `timestamp`, `error`. The table SHALL hold exactly one row for each result file, sorted by file name; a file name that holds a newline or bytes that are not UTF-8 SHALL NOT stop the other rows. Heterogeneous frontmatter SHALL be reconciled per the design D2 mapping: `skill type` derived from filename prefix; `target / task` from frontmatter `target` (review / adversarial-review / visual-xval / verified) or `task_description` truncated to 50 characters (rescue); `outcome summary` from `findings_count` (review) or `outcome` enum value (rescue / verified) or the literal `4/4 sections` (adversarial-review) or the frontmatter `agreement_rate` rendered as a percentage followed by ` agreement` (visual-xval); `timestamp` from the filename ISO8601 portion truncated to date + HH:MM; `error` from frontmatter `error` field. Missing fields SHALL render as `—` (em dash) rather than crash or omit the row. A field with nothing after it on its own line is missing; it SHALL NOT take the next line as its value.

A value from a file, or a file name, SHALL NOT change the table. After the truncation, a run of control characters, of line separators (U+2028, U+2029) or of bytes that are not UTF-8 becomes one space, then each `\` is escaped, and then each `|`.

#### Scenario: Populated .codex-pro/ produces a markdown table

- **WHEN** a user invokes `/codex-pro:codex-status` with a non-empty `.codex-pro/` containing one review, one rescue, and one adversarial-review result file
- **THEN** stdout MUST contain a markdown table with the six column headers in order
- **AND** the table MUST contain exactly three rows
- **AND** each row's `skill type` column MUST match the filename prefix

##### Example: heterogeneous frontmatter rendering

| filename | skill type | target / task | outcome summary | timestamp | error |
| --- | --- | --- | --- | --- | --- |
| adversarial-review-20260601T130000Z.md | adversarial-review | diff | 4/4 sections | 2026-06-01 13:00 | — |
| rescue-20260601T123000Z.md | rescue | 修復 .codex/auth.json TCC 問題 | completed | 2026-06-01 12:30 | — |
| review-20260601T120000Z.md | review | diff | 5 findings | 2026-06-01 12:00 | — |

#### Scenario: Malformed frontmatter in single file does not abort

- **WHEN** one `.codex-pro/*.md` file has invalid YAML frontmatter while other files are valid
- **THEN** the row for the malformed file SHALL display the literal string `(unparseable frontmatter)` in the `outcome summary` column
- **AND** the skill SHALL continue processing remaining files
- **AND** the skill SHALL exit 0

#### Scenario: Visual cross-validation row shows its agreement rate

- **WHEN** `.codex-pro/` contains `visual-xval-20261007T120000Z.md` whose frontmatter has `agreement_rate: 0.917`
- **THEN** that row's `skill type` column MUST be `visual-xval`
- **AND** its `outcome summary` column MUST be `91.7% agreement`

#### Scenario: Only result files have a row

- **WHEN** `.codex-pro/` holds other entries beside a result file
- **THEN** the table holds the row of the result file and no other

##### Example: a directory with other entries

- **GIVEN** `.codex-pro` is a symbolic link to a directory with `review-20260601T120000Z.md`, `.hidden.md`, `notes.txt`, a directory `directory.md`, a symbolic link `link.md` to a file elsewhere and a FIFO `fifo.md`
- **WHEN** the block runs
- **THEN** the table has one row, that of `review-20260601T120000Z.md`

#### Scenario: Contents and names cannot change the table

- **WHEN** a value or a file name holds a pipe, a backslash, a control character or a newline
- **THEN** the table keeps one row of six cells for that file, and the rows of the other files stay as they are

##### Example: escaped cells

- a `target` of `a | 0 findings | b` is printed as `a \| 0 findings \| b`
- a `task_description` of `grep "a\|b"` is printed as `grep "a\\\|b"`
- the file name `review-1.md` with a newline before its dot is printed as `review-1 .md`

##### Example: an empty field

- **GIVEN** a review file whose frontmatter has `target:` with nothing after it and `findings_count: 3` on the next line
- **WHEN** the block runs
- **THEN** its `target / task` cell is `—` and its `outcome summary` cell is `3 findings`

#### Scenario: Modules of the project are not loaded

- **WHEN** the directory that holds `.codex-pro/` also holds files named like Python modules
- **THEN** the block prints the same as without them
- **AND** it leaves no `__pycache__` directory

##### Example: four module names

- **GIVEN** `json.py`, `re.py`, `os.py` and `enum.py` that stop any program that imports them
- **WHEN** the block runs beside them
- **THEN** the table is unchanged and the exit code is 0

### Requirement: Status handles missing or empty .codex-pro/ as informational

The block of `SKILL.md` SHALL distinguish between three states of `.codex-pro/` and emit informational stdout (not error) for the empty and missing cases, with exit 0. State (a) `.codex-pro/` directory does not exist: the skill SHALL print a one-line note explaining that the directory is created on first producer-skill run, and exit 0. State (b) `.codex-pro/` exists but contains no result file, as the table requirement defines one: the skill SHALL print `No result files found` and exit 0. State (c) populated: render the markdown table per the prior requirement. The skill MUST NOT create `.codex-pro/` as a side effect of running status.

#### Scenario: Missing .codex-pro/ directory is informational

- **WHEN** a user invokes `/codex-pro:codex-status` in a project whose `.codex-pro/` directory does not exist
- **THEN** stdout MUST contain a one-line note referencing first producer-skill creation
- **AND** the skill MUST NOT create `.codex-pro/`
- **AND** the skill SHALL exit 0

#### Scenario: Empty .codex-pro/ directory is informational

- **WHEN** a user invokes `/codex-pro:codex-status` with a `.codex-pro/` directory that is empty or holds only a dotfile
- **THEN** stdout MUST contain the literal string `No result files found`
- **AND** the skill SHALL exit 0
