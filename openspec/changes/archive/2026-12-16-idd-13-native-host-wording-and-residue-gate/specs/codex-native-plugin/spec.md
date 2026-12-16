## ADDED Requirements

### Requirement: Native skills carry no Claude Code host wording

The source skills under `plugins/codex-pro/skills/` SHALL keep their Claude Code wording. `scripts/generate-codex-skills.sh` SHALL convert every phrase that holds only in Claude Code when it writes a native skill: Claude Code tool names and options, `allowed-tools` entries that name Claude Code tools, the way the host states the skill directory, the host's limits on one shell call, skill names written without their full prefix, and sentences that name Claude as the host. Each phrase-specific conversion SHALL state how many matches it expects and SHALL stop the generation when the count differs. After the conversions the generator SHALL scan every native skill for a closed list of Claude-only tokens and SHALL stop with a message that names the token class, the line, and where to add a rule. A line MAY name Claude Code only when it holds a phrase from the generator's explicit list of compatibility and history statements. In `codex-visual-xval`, `Claude` as the name of the protocol's first side (file names, result fields, verdicts) is not host wording.

#### Scenario: A new Claude-only phrase stops the generation

- **WHEN** a source skill gains a line that names a Claude Code tool, the host, or a skill without its full prefix, and no rule converts it
- **THEN** the generator SHALL exit non-zero and write no bundle
- **AND** the message SHALL name the kind of residue and the generator section where the rule belongs

#### Scenario: The committed native skills are clean

- **WHEN** the generator runs on the repository's source skills
- **THEN** no native `SKILL.md` SHALL contain `Claude Code`, `run_in_background`, `AskUserQuestion`, `Agent tool`, `Read tool`, or a `:codex-` name fragment, outside the allowed compatibility lines
