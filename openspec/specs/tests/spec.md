# tests Specification

## Purpose

The tests capability provides automated verification of codex-pro's structural correctness and skill behaviour. It defines three layers: Layer 1 (static) checks manifest schemas, SKILL.md frontmatter, shell syntax, the batch template's byte-identical sha256, and namespace consistency; Layer 2 (behavioral) reproduces skill scenarios in isolated environments using fake `HOME`, stripped `PATH`, and mktemp fake plugin roots; Layer 3 (manual) is a markdown checklist for UI verification that the automated layers cannot reach. The runner is pure Bash with two shared libraries (`lib/assert.sh`, `lib/isolate.sh`) and no external framework dependency. Hardcoded invariants — most notably the batch template sha256 reference value — encode design discipline as enforceable assertions so future drift is detected on the next `bash tests/run.sh`.

## Requirements

### Requirement: Shipped inline Python is isolated

The static layer SHALL use `tests/lib/inline_python.py` for every `SKILL.md` and `references/*.md` under `plugins/codex-pro/`. Calls that read Python code from standard input or the command line SHALL specify both `-I` and `-B` before the program.

#### Scenario: Missing or misplaced interpreter flags

- **WHEN** a reference invokes inline Python without the flags, or a new skill passes them after the stdin marker
- **THEN** the static check fails and identifies the path, line and command of each offending call

---
### Requirement: Test runner entry point

The plugin SHALL provide an executable Bash test runner at `tests/run.sh` that, when executed from the codex-pro repository root, runs all automated layers (static and behavioral) sequentially and reports an aggregate pass/fail summary. The runner MUST exit with code 0 when every assertion passes and a non-zero code when any assertion fails. The runner MUST NOT require external dependencies beyond `bash`, `python3`, and standard POSIX utilities.

#### Scenario: Runner reports pass on a clean repository

- **WHEN** a developer executes `bash tests/run.sh` from the codex-pro repository root in a clean state (no test-induced modifications)
- **THEN** the runner runs `tests/static.sh`, `tests/setup.sh`, and `tests/batch.sh` in sequence
- **AND** the runner prints a final summary including the count of passed and failed assertions
- **AND** the runner exits with code 0

#### Scenario: Runner reports fail when an assertion breaks

- **WHEN** a developer executes `bash tests/run.sh` and at least one assertion in any layer fails (for example, the batch template sha256 has drifted)
- **THEN** the runner prints the failing assertion message identifying the layer and the broken invariant
- **AND** the runner exits with a non-zero code

#### Scenario: Single layer can be executed independently

- **WHEN** a developer executes `bash tests/static.sh` or `bash tests/setup.sh` or `bash tests/batch.sh` directly
- **THEN** the script runs only its own assertions
- **AND** the script reports its own pass/fail summary and exit code

#### Scenario: Some layers are named on the command line

- **WHEN** a developer executes `bash tests/run.sh` with one or more layer names
- **THEN** the runner runs only those layers, in the order given, and its summary and exit code cover only them
- **AND** a name that is not a layer makes the runner exit with code 2 before any layer runs


<!-- @trace
source: idd-60-github-actions-suite
updated: 2026-12-25
code:
  - .codex/skills/codex-setup/SKILL.md
  - .github/workflows/tests.yml
  - CHANGELOG.md
  - CLAUDE.md
  - plugins/codex-pro/skills/codex-setup/SKILL.md
  - skills/codex-setup/SKILL.md
  - tests/codex-plugin.sh
  - tests/codex-runtime.sh
  - tests/lib/assert.sh
  - tests/run-dispatcher.sh
  - tests/run.sh
  - tests/setup.sh
  - tests/static.sh
  - tests/verified.sh
  - tests/visual-xval.sh
-->

---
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

<!-- @trace
source: idd-11-batch-values-as-data
updated: 2026-12-16
code:
  - plugins/codex-pro/skills/codex-batch/references/script-template.sh
  - plugins/codex-pro/skills/codex-batch/SKILL.md
  - tests/batch.sh
  - tests/static.sh
-->


---
### Requirement: Behavioral layer reproduces skill scenarios in isolated environments

The behavioral layer (`tests/setup.sh` and `tests/batch.sh`) SHALL reproduce the spec scenarios defined for setup and batch skills using isolated environments via shared helpers in `tests/lib/isolate.sh`. The behavioral layer MUST NOT mutate the developer's real `~/.codex/`, MUST NOT modify any file under `plugins/codex-pro/`, and MUST clean up any temporary directories it creates.

#### Scenario: Setup behaviour in missing-OAuth environment

- **WHEN** `tests/setup.sh` runs the OAuth token check inside `with_empty_home` (which sets `HOME=/nonexistent`)
- **THEN** the assertion confirms the check reports `missing` status
- **AND** the developer's real `~/.codex/` directory listing remains unchanged before and after the test

#### Scenario: Setup behaviour with corrupted plugin manifest

- **WHEN** `tests/setup.sh` runs the manifest self-check inside `with_fake_plugin_root` and writes a syntactically invalid JSON into the fake manifest
- **THEN** the assertion confirms the check reports a parse error containing the line and column of the failure
- **AND** the temporary directory created by the helper is removed after the test

#### Scenario: Batch SKILL records Design constraint exception

- **WHEN** `tests/batch.sh` inspects `plugins/codex-pro/skills/codex-batch/SKILL.md`
- **THEN** the body contains at least one occurrence of `exception` and at least one occurrence of `constraint`
- **AND** the body explicitly mentions Design constraint #1 by name

#### Scenario: Batch template preserves parallel orchestration markers

- **WHEN** `tests/batch.sh` greps the bundled `script-template.sh`
- **THEN** the template contains a `codex exec` invocation with a `--full-auto` flag (either as literal `codex exec --full-auto` or via `"$CODEX" exec ... --full-auto`)
- **AND** the template contains the shell parallel markers `&` (background process) and `wait` (synchronisation)

---
### Requirement: Manual e2e checklist provides UI verification steps

The plugin SHALL ship a manual e2e checklist at `tests/e2e-checklist.md` containing at least six checkbox items covering installation, setup all-green, setup missing-OAuth, batch trigger, batch parameter prompting, and post-skill read-only verification. The checklist MUST use markdown checkbox syntax (`- [ ]`) so a developer can tick items as they verify them. The checklist is NOT executed by the automated runner.

#### Scenario: Checklist documents both happy and unhappy paths

- **WHEN** a developer opens `tests/e2e-checklist.md`
- **THEN** the file contains at least six lines starting with `- [ ]`
- **AND** the checklist covers (in any order): plugin install via marketplace, setup skill triggers and reports ready when environment is clean, setup skill reports missing OAuth when token absent, batch skill triggers and prompts for required parameters, post-test `~/.codex/` is unchanged, and `tests/run.sh` was executed before any of the above

---
### Requirement: Native plugin static contract test

The automated suite SHALL include `tests/codex-plugin.sh` in `tests/run.sh`. The test SHALL validate the native manifest with repository-local assertions, validate the self-hosted marketplace entry, compare all three published versions, verify all referenced package paths remain inside the plugin root and exist, verify that the Claude source plugin contributes no root `bin/codex-call` or `bin/codex-pro-call`, verify that the isolated Claude package carries the complete MIT license and vendored-runtime notice, and run the repository-local schema check `tests/lib/codex_plugin_schema.py` as a release gate. The schema check SHALL implement the field rules of the upstream `openai/skills` file `skills/.system/plugin-creator/references/plugin-json-spec.md` pinned at commit `e940b8a86138adf03972802b990a1dfc57fcbf09`, and SHALL record that repository, path, commit and the file's sha256 in its source. The schema check SHALL exit 0 when both manifests conform; 1 when any rule is violated, printing each violated field (a field name that is not a plain identifier printed JSON-escaped), including a manifest that is valid JSON but not an object; 2 when a manifest is missing, unreadable, or is not strict UTF-8 JSON (NaN, Infinity, a repeated key, or nesting deeper than the parser allows); 3 on an unexpected internal error; and 64 on a usage error. The test SHALL NOT consult the Codex plugin-creator validator, and SHALL fail rather than skip when the schema check file is missing or exits non-zero. The release gate SHALL add exactly one failure to the test's failure count when the check fails or is missing, and the test SHALL show that in-process. The test SHALL check that the case table in this requirement lists exactly the cases it runs. The case table SHALL be read strictly: a row without outer pipes, a table split by a blank line, and a header or separator that does not have three cells SHALL each fail the check. The test SHALL check that the gate-accounting table in this requirement lists exactly the checkers it gives to the gate, SHALL show that the gate checks the repository root it is given by running the real check on a broken copy, SHALL generate one wrong-type case for every field of the check's field tables, and SHALL fail when a published manifest holds `[TODO` placeholder text. An empty repository-root argument is a usage error (exit 64).

#### Scenario: Complete native package passes static validation

- **WHEN** `tests/codex-plugin.sh` runs against the complete native package
- **THEN** manifest schema, marketplace source, version consistency, skill count, resource paths, and the pinned schema check all pass

#### Scenario: Missing or escaping path fails validation

- **WHEN** a manifest or inventory path is missing, absolute, or resolves outside the plugin root
- **THEN** the test exits non-zero and names the invalid field or resource path

#### Scenario: Pinned schema rejects a non-conforming manifest

- **WHEN** the schema check runs on a copy of the repository whose manifest breaks a rule of the pinned upstream spec, is missing, or is not strict JSON
- **THEN** the check exits 1 for a rule violation and 2 for a missing, unreadable or non-JSON manifest, and its output names the violated field or the manifest
- **AND** a row of the case table with expected exit 0 is a valid input at the edge of a rule, and the check SHALL exit 0 and print nothing for it

#### Scenario: Schema gate failure is counted

- **WHEN** the release gate step runs with a missing checker, a checker that exits 1, or a checker that exits 0
- **THEN** it adds exactly one failure, one failure, or one pass to the test's counts, respectively

##### Example: pinned schema accepts the repository manifests

- **GIVEN** the repository's own `.codex-plugin/plugin.json` and `.agents/plugins/marketplace.json`
- **WHEN** `python3 -I tests/lib/codex_plugin_schema.py <repo-root>` runs
- **THEN** it exits 0

##### Example: pinned schema rejects a broken manifest

| Case in `tests/codex-plugin.sh` | Expected exit | Output names |
| ------------------------------- | ------------- | ------------ |
| `name-missing` | 1 | `plugin.json name:` |
| `name-not-kebab` | 1 | `plugin.json name:` |
| `name-trailing-newline` | 1 | `plugin.json name:` |
| `version-number` | 1 | `plugin.json version:` |
| `version-trailing-newline` | 1 | `plugin.json version:` |
| `version-non-ascii-digit` | 1 | `plugin.json version:` |
| `version-prerelease-leading-zero` | 1 | `plugin.json version:` |
| `keywords-string` | 1 | `plugin.json keywords:` |
| `undocumented-field` | 1 | `plugin.json skill:` |
| `skills-not-relative` | 1 | `plugin.json skills:` |
| `skills-dotdot` | 1 | `plugin.json skills:` |
| `default-prompt-four` | 1 | `plugin.json interface.defaultPrompt:` |
| `default-prompt-too-long` | 1 | `plugin.json interface.defaultPrompt:` |
| `screenshot-outside-assets` | 1 | `plugin.json interface.screenshots[0]:` |
| `screenshot-dotdot` | 1 | `plugin.json interface.screenshots[0]:` |
| `policy-installation-invalid` | 1 | `plugins[0].policy.installation:` |
| `policy-authentication-invalid` | 1 | `plugins[0].policy.authentication:` |
| `source-not-local` | 1 | `plugins[0].source.source:` |
| `source-path-not-relative` | 1 | `plugins[0].source.path:` |
| `source-path-dotdot` | 1 | `plugins[0].source.path:` |
| `category-missing` | 1 | `plugins[0].category:` |
| `source-path-missing` | 1 | `plugins[0].source.path:` |
| `version-core-leading-zero` | 1 | `plugin.json version:` |
| `version-build-invalid` | 1 | `plugin.json version:` |
| `name-uppercase` | 1 | `plugin.json name:` |
| `products-not-strings` | 1 | `plugins[0].policy.products:` |
| `default-prompt-at-limit` | 0 | `` |
| `version-prerelease-build-valid` | 0 | `` |
| `name-null` | 1 | `plugin.json name: must be string` |
| `source-source-missing` | 1 | `plugins[0].source.source: required` |
| `policy-installation-missing` | 1 | `plugins[0].policy.installation: required` |
| `policy-authentication-missing` | 1 | `plugins[0].policy.authentication: required` |
| `author-not-object` | 1 | `plugin.json author: must be object` |
| `interface-not-object` | 1 | `plugin.json interface: must be object` |
| `plugins-not-array` | 1 | `marketplace.json plugins: must be array` |
| `source-not-object` | 1 | `plugins[0].source: must be object` |
| `policy-not-object` | 1 | `plugins[0].policy: must be object` |
| `version-long-integer` | 1 | `plugin.json version: must be string` |
| `key-with-newline` | 1 | `plugin.json "x\nfake":` |
| `key-lone-surrogate` | 1 | `plugin.json "\ud800":` |
| `market-not-object` | 1 | `marketplace.json: must be a JSON object` |
| `plugin-not-object` | 1 | `plugin.json: must be a JSON object` |
| `author-undocumented` | 1 | `plugin.json author.twitter:` |
| `interface-undocumented` | 1 | `plugin.json interface.tagline:` |
| `market-undocumented` | 1 | `marketplace.json owner:` |
| `market-interface-undocumented` | 1 | `marketplace.json interface.tagline:` |
| `entry-undocumented` | 1 | `plugins[0].displayName:` |
| `source-undocumented` | 1 | `plugins[0].source.ref:` |
| `policy-undocumented` | 1 | `plugins[0].policy.visibility:` |
| `screenshot-not-png` | 1 | `plugin.json interface.screenshots[0]:` |
| `screenshot-no-file-name` | 1 | `plugin.json interface.screenshots[0]:` |
| `hooks-not-relative` | 1 | `plugin.json hooks:` |
| `mcp-servers-not-relative` | 1 | `plugin.json mcpServers:` |
| `apps-not-relative` | 1 | `plugin.json apps:` |
| `composer-icon-not-relative` | 1 | `plugin.json interface.composerIcon:` |
| `logo-not-relative` | 1 | `plugin.json interface.logo:` |
| `keywords-element-number` | 1 | `plugin.json keywords:` |
| `market-name-missing` | 1 | `marketplace.json name:` |
| `market-plugins-missing` | 1 | `marketplace.json plugins:` |
| `entry-not-object` | 1 | `marketplace.json plugins[0]: must be an object` |
| `entry-name-missing` | 1 | `plugins[0].name: required` |
| `entry-source-missing` | 1 | `plugins[0].source: required` |
| `entry-policy-missing` | 1 | `plugins[0].policy: required` |
| `plugin-duplicate-key` | 2 | `plugin.json: not JSON` |
| `plugin-deep-nesting` | 2 | `plugin.json: not JSON` |
| `plugin-infinity` | 2 | `plugin.json: not JSON` |
| `plugin-not-utf8` | 2 | `plugin.json: not JSON` |
| `plugin-unreadable` | 2 | `plugin.json: not JSON` |
| `plugin-not-json` | 2 | `plugin.json: not JSON` |
| `plugin-nan` | 2 | `plugin.json: not JSON` |
| `plugin-missing` | 2 | `plugin.json: missing` |
| `market-not-json` | 2 | `marketplace.json: not JSON` |

##### Example: missing schema check fails the contract test

- **GIVEN** a schema check path that does not exist
- **WHEN** the contract test's schema step runs with that path
- **THEN** it reports a failure naming the missing check file and does not report a skip

##### Example: the gate's failure is counted

| Checker given to `run_schema_gate` | Failures added | Passes added |
| ---------------------------------- | -------------- | ------------ |
| missing | 1 | 0 |
| exits 1 | 1 | 0 |
| exits 0 | 0 | 1 |

##### Example: the case table matches the test

- **GIVEN** the `SCHEMA_CASES` list in `tests/codex-plugin.sh` and the table of the Example "pinned schema rejects a broken manifest"
- **WHEN** `tests/codex-plugin.sh` runs
- **THEN** the two list the same cases, in the same order, with the same exit codes and output names

<!-- @trace
source: add-native-codex-plugin
updated: 2026-08-10
code:
  - THIRD_PARTY_NOTICES.md
  - tests/codex-plugin.sh
  - scripts/generate-codex-skills.sh
  - tests/rescue.sh
  - plugins/codex-pro/runtime/codex-pro-call
  - skills/codex-review/SKILL.md
  - .codex/skills/codex-setup/SKILL.md
  - .codex/skills/codex-adversarial-review/SKILL.md
  - tests/adversarial-review.sh
  - tests/review.sh
  - tests/setup.sh
  - tests/run-dispatcher.sh
  - plugins/codex-pro/THIRD_PARTY_NOTICES.md
  - tests/codex-runtime.sh
  - AGENTS.md
  - plugins/codex-pro/runtime/codex-call
  - skills/codex-adversarial-review/SKILL.md
  - tests/run.sh
  - .codex/skills/codex-review/SKILL.md
  - tests/codex-skills-parity.sh
  - .codex/skills/codex-rescue/SKILL.md
  - plugins/codex-pro/LICENSE
  - scripts/codex-bundle-resources.manifest
  - skills/codex-setup/SKILL.md
  - skills/codex-rescue/SKILL.md
-->

<!-- @trace
source: idd-24-pinned-plugin-schema
updated: 2026-11-21
code:
  - tests/codex-plugin.sh
  - tests/lib/codex_plugin_schema.py
-->

<!-- @trace
source: idd-24-fix2
updated: 2026-11-22
code:
  - tests/codex-plugin.sh
  - tests/lib/codex_plugin_schema.py
-->

<!-- @trace
source: idd-24-fix3
updated: 2026-11-22
code:
  - tests/codex-plugin.sh
  - tests/lib/codex_plugin_schema.py
-->

<!-- @trace
source: idd-24-fix4
updated: 2026-11-22
code:
  - tests/codex-plugin.sh
  - tests/lib/codex_plugin_schema.py
-->

<!-- @trace
source: idd-24-fix5
updated: 2026-11-22
code:
  - tests/codex-plugin.sh
  - tests/lib/codex_plugin_schema.py
-->

<!-- @trace
source: idd-42-schema-check-lows
updated: 2026-12-16
code:
  - tests/codex-plugin.sh
  - tests/lib/codex_plugin_schema.py
-->

---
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


<!-- @trace
source: add-native-codex-plugin
updated: 2026-08-10
code:
  - THIRD_PARTY_NOTICES.md
  - tests/codex-plugin.sh
  - scripts/generate-codex-skills.sh
  - tests/rescue.sh
  - plugins/codex-pro/runtime/codex-pro-call
  - skills/codex-review/SKILL.md
  - .codex/skills/codex-setup/SKILL.md
  - .codex/skills/codex-adversarial-review/SKILL.md
  - tests/adversarial-review.sh
  - tests/review.sh
  - tests/setup.sh
  - tests/run-dispatcher.sh
  - plugins/codex-pro/THIRD_PARTY_NOTICES.md
  - tests/codex-runtime.sh
  - AGENTS.md
  - plugins/codex-pro/runtime/codex-call
  - skills/codex-adversarial-review/SKILL.md
  - tests/run.sh
  - .codex/skills/codex-review/SKILL.md
  - tests/codex-skills-parity.sh
  - .codex/skills/codex-rescue/SKILL.md
  - plugins/codex-pro/LICENSE
  - scripts/codex-bundle-resources.manifest
  - skills/codex-setup/SKILL.md
  - skills/codex-rescue/SKILL.md
-->


<!-- @trace
source: add-visual-xval
updated: 2026-10-12
code:
  - .codex/skills/codex-visual-xval/references/claim-schema.md
  - .codex/skills/codex-visual-xval/scripts/zoom_round.py
  - skills/codex-visual-xval/scripts/adjudicate.py
  - plugins/codex-pro/skills/codex-result/SKILL.md
  - plugins/codex-pro/.claude-plugin/plugin.json
  - .codex/skills/codex-visual-xval/scripts/adjudicate.py
  - .codex/skills/codex-status/SKILL.md
  - tests/codex-skills-parity.sh
  - THIRD_PARTY_NOTICES.md
  - .agents/skills/spectra-ask/SKILL.md
  - bin/codex-pro-call
  - plugins/codex-pro/skills/codex-visual-xval/scripts/adjudicate.py
  - skills/codex-visual-xval/references/claim-schema.md
  - skills/codex-visual-xval/scripts/xval.py
  - skills/codex-visual-xval/scripts/sam_env.sh
  - .agents/skills/spectra-commit/SKILL.md
  - .codex/.codex-bundle-files
  - plugins/codex-pro/runtime/codex-call
  - .codex/skills/codex-visual-xval/scripts/codex_errors.py
  - plugins/codex-pro/skills/codex-visual-xval/scripts/sam_track.py
  - skills/codex-setup/SKILL.md
  - scripts/codex-skills.manifest
  - plugins/codex-pro/skills/codex-visual-xval/scripts/zoom_round.py
  - .codex/bin/codex-pro-call
  - .codex/skills/codex-visual-xval/scripts/media.py
  - skills/codex-visual-xval/scripts/seal.py
  - skills/codex-visual-xval/references/vocab-format.md
  - bin/codex-call
  - .codex/skills/codex-visual-xval/scripts/sam_track.py
  - plugins/codex-pro/skills/codex-visual-xval/SKILL.md
  - plugins/codex-pro/skills/codex-visual-xval/scripts/xval.py
  - .agents/skills/spectra-analyze/SKILL.md
  - .agents/skills/spectra-discuss/SKILL.md
  - plugins/codex-pro/skills/codex-visual-xval/scripts/seal.py
  - .codex/skills/codex-visual-xval/scripts/result_file.py
  - CHANGELOG.md
  - skills/codex-status/SKILL.md
  - tests/result.sh
  - tests/e2e-checklist.md
  - .codex-bundle-files
  - plugins/codex-pro/skills/codex-visual-xval/references/vocab-format.md
  - .agents/skills/spectra-ingest/SKILL.md
  - .agents/skills/spectra-review/SKILL.md
  - tests/lib/assert.sh
  - AGENTS.md
  - skills/codex-visual-xval/scripts/codex_errors.py
  - skills/codex-visual-xval/scripts/sam_track.py
  - tests/run.sh
  - .codex/skills/codex-visual-xval/scripts/xval.py
  - .codex/skills/codex-visual-xval/scripts/sam_env.sh
  - skills/codex-visual-xval/SKILL.md
  - tests/codex-plugin.sh
  - .codex/skills/codex-visual-xval/scripts/seal.py
  - plugins/codex-pro/references/codex-call-provenance.json
  - .codex/skills/codex-visual-xval/SKILL.md
  - plugins/codex-pro/skills/codex-visual-xval/scripts/result_file.py
  - .agents/skills/spectra-drift/SKILL.md
  - .codex/bin/codex-call
  - skills/codex-visual-xval/scripts/media.py
  - .codex/skills/codex-visual-xval/scripts/run_files.py
  - scripts/codex-bundle-resources.manifest
  - skills/codex-visual-xval/scripts/zoom_round.py
  - plugins/codex-pro/skills/codex-visual-xval/scripts/media.py
  - .agents/skills/spectra-verify/SKILL.md
  - .codex-plugin/plugin.json
  - plugins/codex-pro/THIRD_PARTY_NOTICES.md
  - .agents/skills/spectra-archive/SKILL.md
  - .codex/skills/codex-visual-xval/references/vocab-format.md
  - .codex/skills/codex-result/SKILL.md
  - plugins/codex-pro/runtime/codex-pro-call
  - .codex/skills/codex-visual-xval/scripts/compare_claims.py
  - skills/codex-visual-xval/scripts/run_files.py
  - tests/visual-xval.sh
  - .codex/references/codex-call-provenance.json
  - CLAUDE.md
  - skills/codex-visual-xval/scripts/compare_claims.py
  - plugins/codex-pro/skills/codex-visual-xval/scripts/run_files.py
  - .agents/skills/spectra-debug/SKILL.md
  - references/codex-call-provenance.json
  - .agents/skills/spectra-audit/SKILL.md
  - scripts/generate-codex-skills.sh
  - plugins/codex-pro/skills/codex-visual-xval/scripts/sam_env.sh
  - plugins/codex-pro/skills/codex-visual-xval/references/claim-schema.md
  - plugins/codex-pro/skills/codex-visual-xval/scripts/compare_claims.py
  - tests/status.sh
  - tests/codex-runtime.sh
  - skills/codex-result/SKILL.md
  - README.md
  - .claude-plugin/marketplace.json
  - .agents/skills/spectra-apply/SKILL.md
  - .codex/skills/codex-setup/SKILL.md
  - plugins/codex-pro/skills/codex-status/SKILL.md
  - skills/codex-visual-xval/scripts/result_file.py
  - .agents/skills/spectra-propose/SKILL.md
  - plugins/codex-pro/skills/codex-visual-xval/scripts/codex_errors.py
-->

<!-- @trace
source: idd-12-stable-ref-and-rollback
updated: 2026-12-25
code:
  - AGENTS.md
  - CHANGELOG.md
  - CLAUDE.md
  - README.md
  - tests/codex-plugin.sh
  - tests/codex-skills-parity.sh
  - tests/e2e-checklist.md
-->

---
### Requirement: Runtime provenance and resolver matrix tests

The automated suite SHALL verify the pinned runtime fingerprint against the provenance JSON and wrapper behavior without OAuth or network access. Tests SHALL cover native bundle resolution, repo-local bundle resolution, paths containing spaces, unsupported platform, missing Swift, missing runtime, non-regular wrapper path, non-executable runtime, hash mismatch, broken native marker symlink, native fail-closed behavior, legacy PATH fallback, argument preservation, and exit-status preservation. Platform-dependent tests SHALL use controlled command stubs except for the macOS release smoke.

Producer contract tests SHALL verify that review, adversarial-review, rescue, and visual-xval do not directly exit on resolver failure, map native preflight states to `runtime_unavailable` or `package_corruption`, skip runtime invocation, retain their required structured result-file shape and no-retry rule, and explicitly write the sanitized preflight detail into the result body. The gate SHALL structurally extract the unique Step 4.3 invocation block and require the `"$CODEX_CALL"` call to be inside the `CODEX_RUNTIME_ERROR` guard; an in-memory mutation that moves the call after `fi` MUST be rejected. The Step 5 assertion SHALL pin the detail label, CR/LF/TAB and control-character sanitization, 500-character bound, frontmatter exclusion, and native no-retry statement rather than checking only for a variable token.

#### Scenario: Resolver matrix passes offline

- **WHEN** the resolver tests run with isolated fixture bundles and stubbed platform commands
- **THEN** every success and failure case produces the specified resolution source or machine-readable error without reading OAuth or accessing the network

#### Scenario: Native package cannot hide corruption with PATH

- **WHEN** a fixture has a native marker, no bundled wrapper, and a PATH stub named `codex-call`
- **THEN** the test confirms the PATH stub was not invoked

#### Scenario: Every producer records native preflight failure

- **WHEN** each generated producer contract is evaluated for one controlled native preflight failure
- **THEN** the runtime is not invoked and the expected review, adversarial-review, rescue, or visual-xval result contract includes the mapped error and detail


<!-- @trace
source: add-visual-xval
updated: 2026-10-12
code:
  - .codex/skills/codex-visual-xval/references/claim-schema.md
  - .codex/skills/codex-visual-xval/scripts/zoom_round.py
  - skills/codex-visual-xval/scripts/adjudicate.py
  - plugins/codex-pro/skills/codex-result/SKILL.md
  - plugins/codex-pro/.claude-plugin/plugin.json
  - .codex/skills/codex-visual-xval/scripts/adjudicate.py
  - .codex/skills/codex-status/SKILL.md
  - tests/codex-skills-parity.sh
  - THIRD_PARTY_NOTICES.md
  - .agents/skills/spectra-ask/SKILL.md
  - bin/codex-pro-call
  - plugins/codex-pro/skills/codex-visual-xval/scripts/adjudicate.py
  - skills/codex-visual-xval/references/claim-schema.md
  - skills/codex-visual-xval/scripts/xval.py
  - skills/codex-visual-xval/scripts/sam_env.sh
  - .agents/skills/spectra-commit/SKILL.md
  - .codex/.codex-bundle-files
  - plugins/codex-pro/runtime/codex-call
  - .codex/skills/codex-visual-xval/scripts/codex_errors.py
  - plugins/codex-pro/skills/codex-visual-xval/scripts/sam_track.py
  - skills/codex-setup/SKILL.md
  - scripts/codex-skills.manifest
  - plugins/codex-pro/skills/codex-visual-xval/scripts/zoom_round.py
  - .codex/bin/codex-pro-call
  - .codex/skills/codex-visual-xval/scripts/media.py
  - skills/codex-visual-xval/scripts/seal.py
  - skills/codex-visual-xval/references/vocab-format.md
  - bin/codex-call
  - .codex/skills/codex-visual-xval/scripts/sam_track.py
  - plugins/codex-pro/skills/codex-visual-xval/SKILL.md
  - plugins/codex-pro/skills/codex-visual-xval/scripts/xval.py
  - .agents/skills/spectra-analyze/SKILL.md
  - .agents/skills/spectra-discuss/SKILL.md
  - plugins/codex-pro/skills/codex-visual-xval/scripts/seal.py
  - .codex/skills/codex-visual-xval/scripts/result_file.py
  - CHANGELOG.md
  - skills/codex-status/SKILL.md
  - tests/result.sh
  - tests/e2e-checklist.md
  - .codex-bundle-files
  - plugins/codex-pro/skills/codex-visual-xval/references/vocab-format.md
  - .agents/skills/spectra-ingest/SKILL.md
  - .agents/skills/spectra-review/SKILL.md
  - tests/lib/assert.sh
  - AGENTS.md
  - skills/codex-visual-xval/scripts/codex_errors.py
  - skills/codex-visual-xval/scripts/sam_track.py
  - tests/run.sh
  - .codex/skills/codex-visual-xval/scripts/xval.py
  - .codex/skills/codex-visual-xval/scripts/sam_env.sh
  - skills/codex-visual-xval/SKILL.md
  - tests/codex-plugin.sh
  - .codex/skills/codex-visual-xval/scripts/seal.py
  - plugins/codex-pro/references/codex-call-provenance.json
  - .codex/skills/codex-visual-xval/SKILL.md
  - plugins/codex-pro/skills/codex-visual-xval/scripts/result_file.py
  - .agents/skills/spectra-drift/SKILL.md
  - .codex/bin/codex-call
  - skills/codex-visual-xval/scripts/media.py
  - .codex/skills/codex-visual-xval/scripts/run_files.py
  - scripts/codex-bundle-resources.manifest
  - skills/codex-visual-xval/scripts/zoom_round.py
  - plugins/codex-pro/skills/codex-visual-xval/scripts/media.py
  - .agents/skills/spectra-verify/SKILL.md
  - .codex-plugin/plugin.json
  - plugins/codex-pro/THIRD_PARTY_NOTICES.md
  - .agents/skills/spectra-archive/SKILL.md
  - .codex/skills/codex-visual-xval/references/vocab-format.md
  - .codex/skills/codex-result/SKILL.md
  - plugins/codex-pro/runtime/codex-pro-call
  - .codex/skills/codex-visual-xval/scripts/compare_claims.py
  - skills/codex-visual-xval/scripts/run_files.py
  - tests/visual-xval.sh
  - .codex/references/codex-call-provenance.json
  - CLAUDE.md
  - skills/codex-visual-xval/scripts/compare_claims.py
  - plugins/codex-pro/skills/codex-visual-xval/scripts/run_files.py
  - .agents/skills/spectra-debug/SKILL.md
  - references/codex-call-provenance.json
  - .agents/skills/spectra-audit/SKILL.md
  - scripts/generate-codex-skills.sh
  - plugins/codex-pro/skills/codex-visual-xval/scripts/sam_env.sh
  - plugins/codex-pro/skills/codex-visual-xval/references/claim-schema.md
  - plugins/codex-pro/skills/codex-visual-xval/scripts/compare_claims.py
  - tests/status.sh
  - tests/codex-runtime.sh
  - skills/codex-result/SKILL.md
  - README.md
  - .claude-plugin/marketplace.json
  - .agents/skills/spectra-apply/SKILL.md
  - .codex/skills/codex-setup/SKILL.md
  - plugins/codex-pro/skills/codex-status/SKILL.md
  - skills/codex-visual-xval/scripts/result_file.py
  - .agents/skills/spectra-propose/SKILL.md
  - plugins/codex-pro/skills/codex-visual-xval/scripts/codex_errors.py
-->

---
### Requirement: Test dispatcher honors layer process status

`tests/run.sh` SHALL preserve each layer process exit status and SHALL require both a zero process status and a parsed summary with zero failures before counting a summarized layer as passing. A non-zero layer without a summary and a non-zero layer that prints a zero-failure summary MUST both count as failed layers and MUST make the aggregate command exit non-zero. The regression SHALL run through an isolated fixture layer directory so it does not execute the normal suite recursively.

#### Scenario: Fatal layer without summary fails aggregate gate

- **WHEN** a fixture layer prints a fatal diagnostic, emits no summary, and exits non-zero
- **THEN** the dispatcher records a failed layer with the original exit status and exits non-zero

#### Scenario: Non-zero layer cannot hide behind a passing summary

- **WHEN** a fixture layer prints a syntactically valid zero-failure summary and then exits non-zero
- **THEN** the dispatcher records the layer as failed and exits non-zero


<!-- @trace
source: add-native-codex-plugin
updated: 2026-08-10
code:
  - THIRD_PARTY_NOTICES.md
  - tests/codex-plugin.sh
  - scripts/generate-codex-skills.sh
  - tests/rescue.sh
  - plugins/codex-pro/runtime/codex-pro-call
  - skills/codex-review/SKILL.md
  - .codex/skills/codex-setup/SKILL.md
  - .codex/skills/codex-adversarial-review/SKILL.md
  - tests/adversarial-review.sh
  - tests/review.sh
  - tests/setup.sh
  - tests/run-dispatcher.sh
  - plugins/codex-pro/THIRD_PARTY_NOTICES.md
  - tests/codex-runtime.sh
  - AGENTS.md
  - plugins/codex-pro/runtime/codex-call
  - skills/codex-adversarial-review/SKILL.md
  - tests/run.sh
  - .codex/skills/codex-review/SKILL.md
  - tests/codex-skills-parity.sh
  - .codex/skills/codex-rescue/SKILL.md
  - plugins/codex-pro/LICENSE
  - scripts/codex-bundle-resources.manifest
  - skills/codex-setup/SKILL.md
  - skills/codex-rescue/SKILL.md
-->

---
### Requirement: macOS offline runtime smoke cannot silently skip

On macOS, the release gate SHALL execute `swift --version`, the generated wrapper `--check`, and the vendored snapshot `--selftest-error-extract '{"error":{"message":"offline self-test"}}'`. The snapshot hook SHALL receive that deterministic JSON argument and SHALL output `offline self-test` without network access. The gate MUST fail when any command fails and MUST fail when all runtime checks are skipped. On non-macOS CI, the same script SHALL report the platform limitation distinctly from a passing macOS runtime smoke.

#### Scenario: macOS runtime smoke passes

- **WHEN** the release gate runs on macOS with Xcode Command Line Tools and the pinned snapshot
- **THEN** Swift and wrapper integrity pass, and the snapshot offline self-test outputs `offline self-test`

#### Scenario: Empty smoke execution is rejected

- **WHEN** the test harness records zero executed runtime checks
- **THEN** the gate exits non-zero instead of reporting success


<!-- @trace
source: add-native-codex-plugin
updated: 2026-08-10
code:
  - THIRD_PARTY_NOTICES.md
  - tests/codex-plugin.sh
  - scripts/generate-codex-skills.sh
  - tests/rescue.sh
  - plugins/codex-pro/runtime/codex-pro-call
  - skills/codex-review/SKILL.md
  - .codex/skills/codex-setup/SKILL.md
  - .codex/skills/codex-adversarial-review/SKILL.md
  - tests/adversarial-review.sh
  - tests/review.sh
  - tests/setup.sh
  - tests/run-dispatcher.sh
  - plugins/codex-pro/THIRD_PARTY_NOTICES.md
  - tests/codex-runtime.sh
  - AGENTS.md
  - plugins/codex-pro/runtime/codex-call
  - skills/codex-adversarial-review/SKILL.md
  - tests/run.sh
  - .codex/skills/codex-review/SKILL.md
  - tests/codex-skills-parity.sh
  - .codex/skills/codex-rescue/SKILL.md
  - plugins/codex-pro/LICENSE
  - scripts/codex-bundle-resources.manifest
  - skills/codex-setup/SKILL.md
  - skills/codex-rescue/SKILL.md
-->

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

##### Example: N2 names the skills of its own commit

- **GIVEN** the directories below `plugins/codex-pro/skills/` that hold a `SKILL.md`
- **WHEN** the test reads the names in the step of N2 that lists the skills
- **THEN** the names equal the directories, with none missing and none added


<!-- @trace
source: add-native-codex-plugin
updated: 2026-08-10
code:
  - THIRD_PARTY_NOTICES.md
  - tests/codex-plugin.sh
  - scripts/generate-codex-skills.sh
  - tests/rescue.sh
  - plugins/codex-pro/runtime/codex-pro-call
  - skills/codex-review/SKILL.md
  - .codex/skills/codex-setup/SKILL.md
  - .codex/skills/codex-adversarial-review/SKILL.md
  - tests/adversarial-review.sh
  - tests/review.sh
  - tests/setup.sh
  - tests/run-dispatcher.sh
  - plugins/codex-pro/THIRD_PARTY_NOTICES.md
  - tests/codex-runtime.sh
  - AGENTS.md
  - plugins/codex-pro/runtime/codex-call
  - skills/codex-adversarial-review/SKILL.md
  - tests/run.sh
  - .codex/skills/codex-review/SKILL.md
  - tests/codex-skills-parity.sh
  - .codex/skills/codex-rescue/SKILL.md
  - plugins/codex-pro/LICENSE
  - scripts/codex-bundle-resources.manifest
  - skills/codex-setup/SKILL.md
  - skills/codex-rescue/SKILL.md
-->

<!-- @trace
source: add-visual-xval
updated: 2026-10-12
code:
  - .codex/skills/codex-visual-xval/references/claim-schema.md
  - .codex/skills/codex-visual-xval/scripts/zoom_round.py
  - skills/codex-visual-xval/scripts/adjudicate.py
  - plugins/codex-pro/skills/codex-result/SKILL.md
  - plugins/codex-pro/.claude-plugin/plugin.json
  - .codex/skills/codex-visual-xval/scripts/adjudicate.py
  - .codex/skills/codex-status/SKILL.md
  - tests/codex-skills-parity.sh
  - THIRD_PARTY_NOTICES.md
  - .agents/skills/spectra-ask/SKILL.md
  - bin/codex-pro-call
  - plugins/codex-pro/skills/codex-visual-xval/scripts/adjudicate.py
  - skills/codex-visual-xval/references/claim-schema.md
  - skills/codex-visual-xval/scripts/xval.py
  - skills/codex-visual-xval/scripts/sam_env.sh
  - .agents/skills/spectra-commit/SKILL.md
  - .codex/.codex-bundle-files
  - plugins/codex-pro/runtime/codex-call
  - .codex/skills/codex-visual-xval/scripts/codex_errors.py
  - plugins/codex-pro/skills/codex-visual-xval/scripts/sam_track.py
  - skills/codex-setup/SKILL.md
  - scripts/codex-skills.manifest
  - plugins/codex-pro/skills/codex-visual-xval/scripts/zoom_round.py
  - .codex/bin/codex-pro-call
  - .codex/skills/codex-visual-xval/scripts/media.py
  - skills/codex-visual-xval/scripts/seal.py
  - skills/codex-visual-xval/references/vocab-format.md
  - bin/codex-call
  - .codex/skills/codex-visual-xval/scripts/sam_track.py
  - plugins/codex-pro/skills/codex-visual-xval/SKILL.md
  - plugins/codex-pro/skills/codex-visual-xval/scripts/xval.py
  - .agents/skills/spectra-analyze/SKILL.md
  - .agents/skills/spectra-discuss/SKILL.md
  - plugins/codex-pro/skills/codex-visual-xval/scripts/seal.py
  - .codex/skills/codex-visual-xval/scripts/result_file.py
  - CHANGELOG.md
  - skills/codex-status/SKILL.md
  - tests/result.sh
  - tests/e2e-checklist.md
  - .codex-bundle-files
  - plugins/codex-pro/skills/codex-visual-xval/references/vocab-format.md
  - .agents/skills/spectra-ingest/SKILL.md
  - .agents/skills/spectra-review/SKILL.md
  - tests/lib/assert.sh
  - AGENTS.md
  - skills/codex-visual-xval/scripts/codex_errors.py
  - skills/codex-visual-xval/scripts/sam_track.py
  - tests/run.sh
  - .codex/skills/codex-visual-xval/scripts/xval.py
  - .codex/skills/codex-visual-xval/scripts/sam_env.sh
  - skills/codex-visual-xval/SKILL.md
  - tests/codex-plugin.sh
  - .codex/skills/codex-visual-xval/scripts/seal.py
  - plugins/codex-pro/references/codex-call-provenance.json
  - .codex/skills/codex-visual-xval/SKILL.md
  - plugins/codex-pro/skills/codex-visual-xval/scripts/result_file.py
  - .agents/skills/spectra-drift/SKILL.md
  - .codex/bin/codex-call
  - skills/codex-visual-xval/scripts/media.py
  - .codex/skills/codex-visual-xval/scripts/run_files.py
  - scripts/codex-bundle-resources.manifest
  - skills/codex-visual-xval/scripts/zoom_round.py
  - plugins/codex-pro/skills/codex-visual-xval/scripts/media.py
  - .agents/skills/spectra-verify/SKILL.md
  - .codex-plugin/plugin.json
  - plugins/codex-pro/THIRD_PARTY_NOTICES.md
  - .agents/skills/spectra-archive/SKILL.md
  - .codex/skills/codex-visual-xval/references/vocab-format.md
  - .codex/skills/codex-result/SKILL.md
  - plugins/codex-pro/runtime/codex-pro-call
  - .codex/skills/codex-visual-xval/scripts/compare_claims.py
  - skills/codex-visual-xval/scripts/run_files.py
  - tests/visual-xval.sh
  - .codex/references/codex-call-provenance.json
  - CLAUDE.md
  - skills/codex-visual-xval/scripts/compare_claims.py
  - plugins/codex-pro/skills/codex-visual-xval/scripts/run_files.py
  - .agents/skills/spectra-debug/SKILL.md
  - references/codex-call-provenance.json
  - .agents/skills/spectra-audit/SKILL.md
  - scripts/generate-codex-skills.sh
  - plugins/codex-pro/skills/codex-visual-xval/scripts/sam_env.sh
  - plugins/codex-pro/skills/codex-visual-xval/references/claim-schema.md
  - plugins/codex-pro/skills/codex-visual-xval/scripts/compare_claims.py
  - tests/status.sh
  - tests/codex-runtime.sh
  - skills/codex-result/SKILL.md
  - README.md
  - .claude-plugin/marketplace.json
  - .agents/skills/spectra-apply/SKILL.md
  - .codex/skills/codex-setup/SKILL.md
  - plugins/codex-pro/skills/codex-status/SKILL.md
  - skills/codex-visual-xval/scripts/result_file.py
  - .agents/skills/spectra-propose/SKILL.md
  - plugins/codex-pro/skills/codex-visual-xval/scripts/codex_errors.py
-->

<!-- @trace
source: idd-12-stable-ref-and-rollback
updated: 2026-12-25
code:
  - AGENTS.md
  - CHANGELOG.md
  - CLAUDE.md
  - README.md
  - tests/codex-plugin.sh
  - tests/codex-skills-parity.sh
  - tests/e2e-checklist.md
-->

---
### Requirement: Continuous integration runs the automated layers

The repository SHALL have a GitHub Actions workflow at `.github/workflows/tests.yml` for every pull request and for every push to `main`. It SHALL run `bash tests/run.sh` on a standard GitHub-hosted Linux runner. On a standard GitHub-hosted macOS runner it SHALL run what only a Mac can show: the layers `static` (its `bash -n` with the system's bash), `codex-plugin` (its checker with the system's Python), `setup`, `codex-runtime`, `batch`, `review`, `rescue`, `adversarial-review`, `status`, `result`, `config` and `verified` with the `bash` and the `python3` of the system, the layer `visual-xval` with a `python3` that is new enough for it (3.10), and `bash tests/codex-runtime.sh --smoke`; each of the three also when one before it failed. A failure on one system SHALL NOT cancel the run on the other. The workflow SHALL give its token no permission beyond reading the repository contents, SHALL use no secret, SHALL NOT use the `pull_request_target` event, and SHALL NOT run `tests/e2e.sh` or any other command that calls Codex. `tests/static.sh` SHALL compare the file, without its comments and blank lines, with the text that has these properties, so that any other change to it fails too.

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


<!-- @trace
source: idd-60-github-actions-suite
updated: 2026-12-25
code:
  - .codex/skills/codex-setup/SKILL.md
  - .github/workflows/tests.yml
  - CHANGELOG.md
  - CLAUDE.md
  - plugins/codex-pro/skills/codex-setup/SKILL.md
  - skills/codex-setup/SKILL.md
  - tests/codex-plugin.sh
  - tests/codex-runtime.sh
  - tests/lib/assert.sh
  - tests/run-dispatcher.sh
  - tests/run.sh
  - tests/setup.sh
  - tests/static.sh
  - tests/verified.sh
  - tests/visual-xval.sh
-->

---
### Requirement: Test checks do not pipe into a quiet grep

A check in a shell script under `tests/` SHALL NOT pipe text into a `grep` that has a quiet flag. It SHALL hand the text to `grep` as a here-string (`grep -q PATTERN <<<"$text"`). Under `pipefail` a quiet `grep` ends at its first match, the writer that is still writing gets SIGPIPE, and the pipeline fails although the text matches: a positive check fails without a reason, and a check for absence passes although the forbidden text is there. When a check reads the output of a command that is meant to succeed, a failure of the command SHALL fail that check or another check of the same file, for example with `if out=$(command) && grep -q PATTERN <<<"$out"`. `pipefail` SHALL stay on.

`tests/static.sh` SHALL scan every `*.sh` file under `tests/` and SHALL name the file and the line of every pipe into a quiet `grep`, one report for each pipe. The scan is a guard, not a shell parser: it SHALL report every row of the table below that is marked "caught", and SHALL report no row that is marked "not caught". For a form that is not in the table there is no promise in either direction.

A line is exempt only when it ends with the comment `# pipe-grep: allowed (<reason>)`, where the reason is not empty, its parentheses are balanced, and the outer parenthesis closes at the end of the line. A script that is a symbolic link, that is not readable as UTF-8 text, or that the scan leaves inside an open quote, substitution or here-document SHALL fail the static layer with its name, because a part of it was not looked at.

#### Scenario: A pipe into a quiet grep fails the static layer

- **WHEN** a script under `tests/` holds a pipe into a quiet `grep`
- **THEN** `tests/static.sh` fails and names the file, the line and the text of the line

##### Example: forms the scan knows

| Line of a test script | Result |
| --------------------- | ------ |
| `echo a \| grep -q b` | caught |
| `echo a \|grep -q b` | caught |
| `echo a \|& grep -q b` | caught |
| `(echo a)\|grep -q b` | caught |
| `if ! echo a \| grep -q b; then :; fi` | caught |
| `echo a \| grep -Fq b` | caught |
| `echo a \| grep -Eq b` | caught |
| `echo a \| grep -Fxq b` | caught |
| `echo a \| grep -qE b` | caught |
| `echo a \| grep -qm1 b` | caught |
| `echo a \| grep -q -- b` | caught |
| `echo a \| grep -i -q b` | caught |
| `echo a \| grep "-q" b` | caught |
| `echo a \| grep -q>/dev/null b` | caught |
| `echo a \| grep b -q` | caught |
| `echo a \| grep -e "b c" -q` | caught |
| `echo a \| grep -e "" -q` | caught |
| `echo a \| grep --quiet b` | caught |
| `echo a \| grep --silent b` | caught |
| `echo a \| grep --max-count 1 -q b` | caught |
| `echo a \| grep --color -q b` | caught |
| `echo a \| egrep -q b` | caught |
| `echo a \| fgrep -q b` | caught |
| `echo a \| /usr/bin/grep -q b` | caught |
| `echo a \| \grep -q b` | caught |
| `echo a \| LC_ALL=C grep -q b` | caught |
| `echo a \| command grep -q b` | caught |
| `echo a \| command -p grep -q b` | caught |
| `echo a \| env -i LC_ALL=C grep -q b` | caught |
| `echo a \| sudo -u root grep -q b` | caught |
| `echo a \| nice -n 5 grep -q b` | caught |
| `echo a \| time grep -q b` | caught |
| `(echo a \| grep -q b)` | caught |
| `x=$(echo a \| grep -q b)` | caught |
| `echo $# \| grep -q b` | caught |
| `echo ${x#a} \| grep -q b` | caught |
| `echo a#b \| grep -q b` | caught |
| `echo $((16#ff)) \| grep -q b` | caught |
| `echo $((1<<2)) \| grep -q b` | caught |
| `echo a \| grep -q b # pipe-grep: allowed` | caught |
| `echo a \| grep -q b # pipe-grep: allowed ()` | caught |
| `echo a \| grep -q b # pipe-grep: allowed (reason` | caught |
| `echo a \| grep -q b # pipe-grep: allowed (reason))` | caught |
| `echo a \| grep -q b # pipe-grep: allowed (reason (open)` | caught |
| `echo a \| grep -q b # pipe-grep: allowed (one) or (two)` | caught |
| `echo "# pipe-grep: allowed (reason)" \| grep -q b` | caught |
| `echo a \| grep -q b # pipe-grep: allowed (reason)` | not caught |
| `echo a \| grep -q b # pipe-grep: allowed (reason (in detail))` | not caught |
| `grep -q b <<<"$a"` | not caught |
| `grep -q b file` | not caught |
| `echo a \| grep b` | not caught |
| `echo a \| grep -c b` | not caught |
| `echo a \|\| grep -q b file` | not caught |
| `echo a \| sort; grep -q b file` | not caught |
| `echo a \| grep b; grep -q c file` | not caught |
| `echo a \| grep b && grep -q c file` | not caught |
| `case $x in egrep\|grep) grep -q b file ;; esac` | not caught |
| `echo a \| grep -e -q` | not caught |
| `echo a \| grep --regexp -q` | not caught |
| `echo a \| grep -- -q` | not caught |
| `echo a \| grep "b -q"` | not caught |
| `echo a \| command -v grep -q b` | not caught |
| `echo a \\| grep -q b` | not caught |
| `echo "a \| grep -q b"` | not caught |
| `echo 'a \| grep -q b'` | not caught |
| `echo a # \| grep -q b` | not caught |

##### Example: two pipes on one line

- **GIVEN** a script whose second line is `echo a | grep -q b && echo c | grep -q d`
- **WHEN** the scan reads it
- **THEN** it reports line 2 twice, and its exit code is 1

##### Example: a pipe over two lines

- **GIVEN** a script whose lines 2 and 3 are `echo a | \` and `grep -q b`, and whose lines 4 and 5 are `echo c |` and `grep -q d`
- **WHEN** the scan reads it
- **THEN** it reports line 2 and line 4, and its exit code is 1

##### Example: text that is not code

- **GIVEN** a script that holds `| grep -q b` in the second line of a quoted string, behind nested quotes and substitutions, and in the body of a here-document, and a pipe into a quiet `grep` after all of them
- **WHEN** the scan reads it
- **THEN** it reports the last pipe and nothing else

#### Scenario: A script that was not looked at fails the static layer

- **WHEN** the scan cannot read a script under `tests/` to its end
- **THEN** it names the script and why, and its exit code is 2

##### Example: scripts the scan refuses

| `*.sh` entry under `tests/` | The scan names |
| --------------------------- | -------------- |
| a symbolic link to a script | `not a regular file` |
| a symbolic link to a directory | `not a regular file` |
| a script with a byte that is not UTF-8 | `UnicodeDecodeError` |
| a script that ends inside a quoted string | `ends inside a quote` |
| a script that ends inside a here-document | `ends inside a here-document` |

#### Scenario: The size of a text does not change a check

- **WHEN** a check under `pipefail` matches a text that is larger than a pipe holds
- **THEN** a here-string check gives the right answer every time, for a text that must match and for a text that must not

##### Example: 256 KB behind the match

- **GIVEN** `pipefail` is on and a text has the match on its first line and 256 KB after it
- **WHEN** a positive check and a check for absence each run 20 times with a here-string
- **THEN** all 40 results are right


<!-- @trace
source: idd-31-pipefail-safe-grep
updated: 2026-12-25
code:
  - CHANGELOG.md
  - tests/adversarial-review.sh
  - tests/cancel.sh
  - tests/codex-plugin.sh
  - tests/codex-skills-parity.sh
  - tests/config.sh
  - tests/e2e.sh
  - tests/lib/e2e-claude-print.sh
  - tests/lib/pipe_grep.py
  - tests/result.sh
  - tests/review.sh
  - tests/static.sh
  - tests/verified.sh
-->
