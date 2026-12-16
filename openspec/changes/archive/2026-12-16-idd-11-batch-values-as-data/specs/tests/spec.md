## MODIFIED Requirements

### Requirement: Static layer enforces structural invariants

The static layer at `tests/static.sh` SHALL verify the structural correctness of codex-pro artifacts without executing any skill behaviour. It MUST parse `.claude-plugin/marketplace.json` and `plugins/codex-pro/.claude-plugin/plugin.json` with `python3 -c "import json; json.load(open(...))"`, MUST parse the YAML frontmatter of every `SKILL.md` under `plugins/codex-pro/skills/`, MUST run `bash -n` on every `*.sh` file under `tests/` and under `plugins/codex-pro/skills/codex-batch/references/`, MUST verify byte-identical preservation of `script-template.sh` against a hardcoded sha256, and MUST verify namespace consistency across CLAUDE.md, README.md, and main spec files.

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
