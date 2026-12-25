## MODIFIED Requirements

### Requirement: Full bundle parity test

`tests/codex-skills-parity.sh` SHALL regenerate a complete temporary bundle and recursively compare it with `.codex/` generated resources and repository-root generated resources. The test SHALL verify the explicit skill set and resource set in both directions, all skill-relative Markdown link targets, byte-identical shared references and runtime payloads, generator idempotency, stale generated resource cleanup, and preservation of unrelated files.

The resource-manifest contract test SHALL reject source or publish entries that name only a managed subtree or expected skill directory instead of a child file. Complete-bundle staging SHALL be checked against the expected inventory by enumerating actual regular files, so an inventory entry cannot stand for a directory with undeclared descendants.

The generator safety matrix SHALL also reject a source skill directory or `SKILL.md` symbolic link before generated output is written, reject an expected complete-bundle `SKILL.md` ownership symlink before reading its marker, and prove that newline-bearing orphan names cannot create a deletion target outside the output root.

Recursive comparison SHALL enumerate actual files below every generator-owned expected skill directory rather than relying only on the ownership inventory. The generator safety matrix SHALL include an expected skill child symlink and `SKILL.md` symlink under `--output`, and SHALL verify that default mode does not change either committed bundle when validation of either destination fails.

#### Scenario: Existing broken-link class is detected

- **WHEN** a generated shared reference or `codex-batch/references/script-template.sh` is absent
- **THEN** bundle parity fails even when every `SKILL.md` file matches a fresh transformation

#### Scenario: Both committed bundles are current

- **WHEN** all generated content matches a fresh complete bundle
- **THEN** parity reports no drift for either `.codex/` or the repository-root plugin payload

#### Scenario: Unowned file survives regeneration

- **WHEN** an unrelated file exists outside the generated ownership inventory and the generator runs
- **THEN** the unrelated file remains byte-identical while stale inventory-owned paths are removed

#### Scenario: Extra file in an owned skill directory is detected

- **WHEN** an additional file exists below an expected generated skill directory but is absent from the manifests
- **THEN** recursive parity fails and names that extra owned path

##### Example: one extra file fails the parity test

- **GIVEN** a copy of the repository with an extra file `unexpected-owned.txt` in one skill directory below `skills/`
- **WHEN** `tests/codex-skills-parity.sh` runs in the copy
- **THEN** it exits non-zero and its output names the path of that file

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

##### Example: N2 names the skills of its own commit

- **GIVEN** the directories below `plugins/codex-pro/skills/` that hold a `SKILL.md`
- **WHEN** the test reads the names in the step of N2 that lists the skills
- **THEN** the names equal the directories, with none missing and none added
