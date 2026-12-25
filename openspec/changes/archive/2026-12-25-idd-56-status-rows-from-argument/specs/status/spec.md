## MODIFIED Requirements

### Requirement: Status output is a markdown table of result file frontmatter summary

The skill SHALL scan `.codex-pro/*.md` (when the directory exists), parse YAML frontmatter from each file, and emit a markdown table to stdout with the columns (in order): `filename`, `skill type`, `target / task`, `outcome summary`, `timestamp`, `error`. Heterogeneous frontmatter SHALL be reconciled per the design D2 mapping: `skill type` derived from filename prefix; `target / task` from frontmatter `target` (review / adversarial-review / visual-xval) or `task_description` truncated to 50 characters (rescue); `outcome summary` from `findings_count` (review) or `outcome` enum value (rescue) or the literal `4/4 sections` (adversarial-review) or the frontmatter `agreement_rate` rendered as a percentage followed by ` agreement` (visual-xval); `timestamp` from the filename ISO8601 portion truncated to date + HH:MM; `error` from frontmatter `error` field if present, else empty. Missing fields SHALL render as `—` (em dash) rather than crash or omit the row. The program that prints the rows SHALL take the list of files from the scan and SHALL print exactly one row for each file in it. `tests/status.sh` SHALL run the scan, the filter and that program as they stand in the shipped `SKILL.md`, not a copy of them. The program SHALL print a value read from a file so that it cannot change the table: `|` is escaped and control characters are replaced by a space. The scan SHALL follow a `.codex-pro` that is itself a symbolic link, and SHALL list only regular files directly in it whose name ends in `.md` and does not start with a dot; a directory with none of them is empty. Run without the list of the scan, as in a separate Bash call, the program SHALL stop with an error and SHALL NOT print a table without rows.

#### Scenario: Populated .codex-pro/ produces a markdown table

- **WHEN** a user invokes `/codex-pro:codex-status` with a non-empty `.codex-pro/` containing one review, one rescue, and one adversarial-review result file
- **THEN** stdout MUST contain a markdown table with the six column headers in order
- **AND** the table MUST contain exactly three rows
- **AND** each row's `skill type` column MUST match the filename prefix

##### Example: heterogeneous frontmatter rendering

| filename | skill type | target / task | outcome summary | timestamp | error |
| --- | --- | --- | --- | --- | --- |
| review-20260601T120000Z.md | review | diff | 5 findings | 2026-06-01 12:00 | — |
| rescue-20260601T123000Z.md | rescue | 修復 .codex/auth.json TCC 問題 | completed | 2026-06-01 12:30 | — |
| adversarial-review-20260601T130000Z.md | adversarial-review | diff | 4/4 sections | 2026-06-01 13:00 | — |

#### Scenario: Malformed frontmatter in single file does not abort

- **WHEN** one `.codex-pro/*.md` file has invalid YAML frontmatter while other files are valid
- **THEN** the row for the malformed file SHALL display the literal string `(unparseable frontmatter)` in the `outcome summary` column
- **AND** the skill SHALL continue processing remaining files
- **AND** the skill SHALL exit 0

#### Scenario: Visual cross-validation row shows its agreement rate

- **WHEN** `.codex-pro/` contains `visual-xval-20261007T120000Z.md` whose frontmatter has `agreement_rate: 0.917`
- **THEN** that row's `skill type` column MUST be `visual-xval`
- **AND** its `outcome summary` column MUST be `91.7% agreement`

