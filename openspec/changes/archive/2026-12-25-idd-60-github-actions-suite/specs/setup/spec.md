## ADDED Requirements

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
