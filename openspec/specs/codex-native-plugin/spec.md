# codex-native-plugin Specification

## Purpose

TBD - created by archiving change 'add-native-codex-plugin'. Update Purpose after archive.

## Requirements

### Requirement: Native Codex plugin manifest

The repository SHALL provide `.codex-plugin/plugin.json` as a valid skills-only Codex plugin manifest. The manifest SHALL declare `name` as `codex-pro`, a strict SemVer `version` equal to the version the other two published manifests declare, `skills` as `./skills/`, a non-empty description, `author.name`, and install-surface `interface` metadata containing display name, short description, long description, developer name, category, capabilities, website URL, and one to three starter prompts. The manifest MUST NOT declare apps, MCP servers, hooks, or asset paths without corresponding package files.

#### Scenario: Pinned schema check accepts the manifest

- **WHEN** the repository-local schema check `tests/lib/codex_plugin_schema.py`, pinned to the upstream plugin-json-spec commit, runs on the repository root
- **THEN** it exits 0 with no field, type, allowed-value, or path violations

##### Example: pinned schema check accepts the native manifest

- **GIVEN** the repository's own `.codex-plugin/plugin.json` and `.agents/plugins/marketplace.json`
- **WHEN** `python3 -I tests/lib/codex_plugin_schema.py <repo-root>` runs
- **THEN** it exits 0 and prints nothing

#### Scenario: Skills path targets the native bundle

- **WHEN** Codex resolves the manifest `skills` field relative to the repository root
- **THEN** it resolves to the generated root `skills/` directory containing exactly the names in `scripts/codex-skills.manifest`


<!-- @trace
source: idd-24-fix1
updated: 2026-11-21
code:
  - .codex-plugin/plugin.json
  - tests/codex-plugin.sh
  - tests/lib/codex_plugin_schema.py
-->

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
### Requirement: Self-hosted repository marketplace

The repository SHALL provide `.agents/plugins/marketplace.json` with top-level marketplace name `codex-pro` and one plugin entry named `codex-pro`. The entry SHALL use local source path `./`, installation policy `AVAILABLE`, authentication policy `ON_INSTALL`, and category `Developer Tools`, so a Git marketplace snapshot uses its own repository root as the plugin payload.

#### Scenario: Git marketplace exposes the root plugin

- **WHEN** Codex adds `PsychQuant/codex-pro` as a marketplace at ref `main`
- **THEN** the marketplace lists `codex-pro` and its source resolves inside that same snapshot to a directory containing `.codex-plugin/plugin.json`

#### Scenario: Local marketplace exposes uncommitted development state

- **WHEN** Codex adds the local repository root as a marketplace
- **THEN** the same entry resolves to the current repository root without a copied staging plugin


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
### Requirement: Complete generated Codex bundles

`plugins/codex-pro/` SHALL remain the only hand-maintained source for Codex skill content and runtime resources. Running `scripts/generate-codex-skills.sh` without arguments SHALL update two complete bundle roots: `.codex/` and the repository root. Each bundle SHALL contain generated `skills/`, `references/`, `bin/`, and a sorted `.codex-bundle-files` ownership inventory. Every shipped skill directory, one for each name in `scripts/codex-skills.manifest`, and every manifest-listed skill-local resource, shared reference, wrapper, and runtime snapshot SHALL be byte-identical between both bundle roots, except generated SKILL.md content that is deterministically transformed from the Claude source and is itself identical across the two Codex bundles.

Every resource-manifest source and publish entry MUST name a file below its allowed subtree. A `skills/` entry MUST use `skills/<expected-skill>/<child-file>`; `references/`, `runtime/`, and `bin/` entries MUST contain at least one child component. Before writing the ownership inventory or applying a staged bundle, the generator SHALL independently enumerate staged regular files and require that exact set to equal the expected inventory.

Every expected source skill directory and its `SKILL.md` MUST be a regular in-bundle directory/file pair, not a symbolic link, and MUST resolve inside `plugins/codex-pro/`. Source containment SHALL be validated before creating or mutating any destination.

#### Scenario: Fresh full-bundle regeneration matches committed outputs

- **WHEN** the generator produces a bundle in a new temporary directory using `--bundle-root`
- **THEN** recursive comparison against both committed bundles reports no missing, extra, stale, or different generated files

##### Example: both bundles hold every shipped skill

- **GIVEN** the names in `scripts/codex-skills.manifest`
- **WHEN** `tests/codex-skills-parity.sh` lists the directories below `skills/` in `.codex/` and in the repository root
- **THEN** each of the two lists equals the names

#### Scenario: Batch template and shared references are present

- **WHEN** generated skill-relative Markdown links are resolved from each SKILL.md
- **THEN** `codex-batch/references/script-template.sh`, `references/defaults.json`, and `references/profile-contract.md` exist at their referenced locations in both bundles

#### Scenario: Cleanup remains bounded to generated ownership

- **WHEN** a former generated resource is removed from the explicit resource manifest and the generator runs again
- **THEN** the stale path recorded in the prior ownership inventory is removed while unrelated files elsewhere in the bundle root remain unchanged

#### Scenario: Owned skill directories contain no untracked residue

- **WHEN** recursive parity enumerates every file below each expected generated skill directory
- **THEN** an extra file not named by the current skill and resource manifests causes parity to fail, while files outside generator-owned expected skill directories remain governed by the bounded ownership inventory

#### Scenario: Resource publish path cannot name a skill directory

- **WHEN** a resource mapping publishes to `skills/<expected-skill>` without a child file path
- **THEN** generation exits non-zero before writing an ownership inventory or applying any bundle content

#### Scenario: Source skill symlink escape is rejected

- **WHEN** an expected source `SKILL.md` is a symbolic link to content outside `plugins/codex-pro/`
- **THEN** generation exits non-zero before writing any generated output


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
### Requirement: Backward-compatible generator interfaces

The generator SHALL support `--bundle-root <path>` for one complete bundle and SHALL preserve `--output <skills-dir>` as a skill-only compatibility interface. The generator MUST reject an empty destination, `/`, the current user's home directory, and any destination that cannot be resolved safely before deleting or replacing generated content. Skill manifest entries MUST be unique safe single path components. The skill-only interface MUST reject an expected skill directory, its `SKILL.md`, or an existing parent chain that is a symbolic link or resolves outside the validated output root before any mutation. Orphan enumeration MUST preserve filename boundaries, validate every removal candidate as a direct child, and reject line-break-bearing directory names before deleting any orphan. Complete-bundle ownership validation MUST reject an expected `SKILL.md` symbolic link before reading its generated marker.

In default mode, the generator SHALL stage and validate both committed bundle destinations, including prior inventories and existing generated skill ownership, before mutating either destination. This pre-apply validation requirement does not claim crash-safe atomicity across two bundle roots.

#### Scenario: Legacy skill-only caller remains valid

- **WHEN** an existing test invokes the generator with `--output <temporary-skills-directory>`
- **THEN** the generator writes one transformed skill directory for every name in `scripts/codex-skills.manifest` without changing either committed bundle

##### Example: skill-only output holds every shipped skill

- **GIVEN** an empty temporary directory
- **WHEN** the generator runs with `--output` and that directory
- **THEN** the directory holds one `SKILL.md` for every name in the manifest and no `.codex-bundle-files`

#### Scenario: Dangerous bundle destination is rejected

- **WHEN** `--bundle-root` receives `/`, the current user's home directory, or an empty value
- **THEN** the generator exits non-zero before any cleanup and names the rejected destination class

#### Scenario: Skill-only child symlink escape is rejected

- **WHEN** `--output` targets a safe temporary directory whose expected skill child or `SKILL.md` is a symbolic link to a path outside that directory
- **THEN** the generator exits non-zero before changing either the link target or any generated file

#### Scenario: Orphan filename cannot escape cleanup framing

- **WHEN** a direct-child orphan directory contains a newline that could be split into a caller-relative path
- **THEN** the generator exits non-zero before deletion and preserves every path outside the validated output root

#### Scenario: Complete-bundle ownership marker cannot be external

- **WHEN** an expected generated skill's `SKILL.md` is a symbolic link to an external file containing the generated marker
- **THEN** complete-bundle validation exits non-zero without trusting or modifying the external file

#### Scenario: Default destinations are validated as a set

- **WHEN** either committed bundle has an unsafe prior inventory, child symlink, or non-generated expected skill directory
- **THEN** the generator exits non-zero without changing the other committed bundle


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
### Requirement: Pinned runtime provenance

The hand-maintained source bundle SHALL include a byte-for-byte snapshot of `PsychQuant/parallel-ai-agents` `codex-call` from the immutable commit recorded in `references/codex-call-provenance.json`; that commit SHALL be one whose `codex-call` accepts the `--image` and `--json-schema` options and the background-mode options `--detach`, `--poll` and `--abort`. The source snapshot and wrapper SHALL be stored outside the Claude plugin root `bin/` directory, and the resource manifest SHALL map them into each generated native bundle as `bin/codex-call` and `bin/codex-pro-call`. The Claude plugin package MUST NOT contribute either executable to the automatic Bash PATH and SHALL retain external PATH resolution for its unmodified Claude skills. Because Claude marketplace installation copies only `plugins/codex-pro/`, that package root SHALL include a complete MIT `LICENSE` and a third-party notice identifying the vendored snapshot and immutable commit; it MUST NOT depend on repository-root notice files for license compliance. Provenance data SHALL record repository, source path, commit, Git blob, raw URL, size, mode, SHA-256, MIT license, and known upstream issue identifiers. The provenance JSON SHALL be the single authoritative source for these values: the wrapper's expected SHA-256, the provenance tests, and the third-party notices SHALL be checked against it, and specifications SHALL NOT restate the fingerprint values. Updating the snapshot MUST use an immutable commit and MUST update provenance and verification tests in the same change.

#### Scenario: Vendored bytes match the pinned source fingerprint

- **WHEN** the runtime provenance test hashes and stats the source and both generated snapshots
- **THEN** all three files are executable and match the size and SHA-256 recorded in the provenance JSON

#### Scenario: Mutable upstream reference is not used

- **WHEN** the provenance JSON and synchronization documentation are inspected
- **THEN** the download URL contains the full pinned commit and no update instruction fetches mutable `main`

#### Scenario: Native runtime source does not shadow Claude PATH

- **WHEN** the Claude plugin payload rooted at `plugins/codex-pro/` is inspected or loaded with its automatic `bin/` PATH behavior
- **THEN** it contains no root `bin/codex-call` or `bin/codex-pro-call`, while a generated native bundle contains both mapped executables

#### Scenario: Claude subpackage carries the upstream license notice

- **WHEN** only `plugins/codex-pro/` is copied into a Claude marketplace cache
- **THEN** that isolated package still contains the complete MIT text and a notice identifying `runtime/codex-call` and its immutable upstream commit

#### Scenario: Wrapper digest agrees with provenance

- **WHEN** the expected SHA-256 embedded in `codex-pro-call` is compared with the provenance JSON
- **THEN** the two values are identical, and a mismatch fails the static test suite

#### Scenario: Vendored runtime accepts images

- **WHEN** the help output of the vendored `codex-call` snapshot is inspected
- **THEN** it lists the `--image` option

#### Scenario: Vendored runtime accepts a reply schema and background mode

- **WHEN** the help text of every copy of the vendored `codex-call` snapshot is inspected
- **THEN** it lists `--json-schema FILE`, `--detach`, `--poll` and `--abort`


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
source: idd-29-revendor-codex-call-2-25-1
updated: 2026-12-16
code:
  - plugins/codex-pro/runtime/codex-call
  - plugins/codex-pro/runtime/codex-pro-call
  - plugins/codex-pro/references/codex-call-provenance.json
  - tests/codex-runtime.sh
-->

---
### Requirement: Runtime wrapper preflight and execution

Each complete bundle SHALL contain `bin/codex-pro-call` and `bin/codex-call`. The wrapper SHALL derive its own bundle path from `$0`; verify Darwin, an executable Swift compiler, executable runtime mode, and the pinned runtime SHA-256; and then execute the snapshot with the original argument vector. `--check` SHALL perform only these local checks, SHALL NOT execute the snapshot, SHALL NOT read or modify OAuth data, and SHALL NOT access the network. The wrapper SHALL preserve the snapshot exit status and MUST NOT retry.

#### Scenario: Read-only wrapper check succeeds

- **WHEN** `bin/codex-pro-call --check` runs on macOS with Swift and the pinned executable snapshot
- **THEN** it exits 0 and prints one line containing `ok`, the absolute runtime path, recorded SHA-256, and Swift version

#### Scenario: Wrapper failures are machine-readable

- **WHEN** a preflight condition fails
- **THEN** the wrapper exits non-zero and prints one line beginning with the matching error class

##### Example: Preflight error classes

| Condition | Expected prefix |
| --- | --- |
| host is not Darwin | `error=unsupported_platform` |
| Swift cannot execute | `error=swift_missing` |
| runtime file is absent | `error=runtime_missing` |
| runtime is not executable | `error=runtime_not_executable` |
| SHA-256 differs | `error=hash_mismatch` |

#### Scenario: Arguments and exit status pass through

- **WHEN** preflight succeeds and the wrapper receives runtime arguments
- **THEN** the snapshot receives the same ordered arguments exactly once and the wrapper exits with the snapshot exit status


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
### Requirement: Skill-relative runtime resolution

The generated Codex setup, review, adversarial-review, rescue, and visual-xval skills SHALL set `SKILL_DIR` from the active SKILL.md absolute location supplied by Codex, derive `BUNDLE_ROOT` as two parent directories above it, and prefer `BUNDLE_ROOT/bin/codex-pro-call`. They MUST NOT infer the skill location from the current working directory, scan Codex cache directories, read `CODEX_HOME`, or require `PLUGIN_ROOT`, `CODEX_PLUGIN_ROOT`, `CODEX_SKILL_ROOT`, or `CLAUDE_PLUGIN_ROOT`.

If the bundle contains `.codex-plugin/plugin.json` or `.codex-bundle-files` but its wrapper is missing, not a regular file, or non-executable, the generated skill SHALL fail closed as package corruption. A directory or special file MUST NOT pass as a wrapper merely because its path satisfies `test -x`. A broken symbolic link at either native marker path SHALL still count as native package state and MUST NOT reopen PATH fallback. A final `command -v codex-call` fallback SHALL be permitted only when neither native marker path exists, preserving an explicitly identified legacy project mirror.

The hand-maintained Claude Code skills (setup, review, adversarial-review, rescue) SHALL resolve the same pinned runtime the same way from their own skill directory, with `BUNDLE_ROOT/runtime/codex-pro-call` as the wrapper and `.claude-plugin/plugin.json` as the package marker, so that neither package requires `codex-call` on PATH or the `parallel-ai-agents` plugin. The generator SHALL derive the native resolver from that source by rewriting only the host sentence, the runtime directory and the package markers, and SHALL fail when a Claude package token remains in a generated producer skill. The visual-xval skill SHALL hold no shell resolver in either package: its orchestrator resolves the runtime from its own installed location, as the visual-xval specification states.

The generated producer resolver MUST NOT terminate the skill before result handling. It SHALL set a stable preflight error and detail, skip runtime execution, OAuth access, and network access, and continue to the existing result-writing step. Missing, non-regular, or non-executable native wrapper/runtime and integrity mismatch SHALL map to `package_corruption`; unsupported platform, missing Swift, missing legacy PATH runtime, and other runtime availability failures SHALL map to `runtime_unavailable`. Review, adversarial-review, rescue, and visual-xval SHALL preserve their existing result shapes while permitting these two native-only frontmatter error values, and every such failure SHALL write a result file without retrying. The result body SHALL include a sanitized and bounded representation of the preflight detail; raw control characters or unbounded wrapper output MUST NOT be copied into frontmatter.

#### Scenario: Installed native producer uses bundled runtime

- **WHEN** a native installed producer skill runs with no external `codex-call` on PATH
- **THEN** it invokes the wrapper inside the same installed plugin bundle

#### Scenario: Native corruption does not fall back to PATH

- **WHEN** a native bundle marker exists, its wrapper is missing, and an unrelated `codex-call` exists on PATH
- **THEN** the skill reports package corruption and does not invoke the PATH executable

#### Scenario: Broken native marker still prevents PATH fallback

- **WHEN** a native marker path is a broken symbolic link and the bundled wrapper is missing
- **THEN** the skill reports package corruption and does not resolve or invoke a PATH executable

#### Scenario: Wrapper directory is not executable runtime

- **WHEN** the native wrapper path names a searchable directory instead of a regular executable file
- **THEN** the skill classifies the package as corrupt before attempting execution

#### Scenario: Legacy project mirror retains compatibility

- **WHEN** a legacy Codex mirror has no bundle inventory or native manifest and has `codex-call` on PATH
- **THEN** the skill uses that PATH executable and identifies the resolution as a legacy fallback

#### Scenario: Native preflight failure remains observable

- **WHEN** review, adversarial-review, rescue, or visual-xval encounters a package-corruption or runtime-unavailable preflight state
- **THEN** it does not invoke the runtime and writes its normal structured result file with `error: package_corruption` or `error: runtime_unavailable` plus a sanitized, bounded preflight detail in the result body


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
source: idd-15-claude-code-bundled-runtime
updated: 2026-12-16
code:
  - plugins/codex-pro/skills/codex-setup/SKILL.md
  - plugins/codex-pro/skills/codex-review/SKILL.md
  - scripts/generate-codex-skills.sh
  - tests/setup.sh
  - tests/codex-runtime.sh
-->

---
### Requirement: Platform-scoped producer capability

The plugin SHALL remain installable on supported Codex surfaces, and its pure local consumer skills SHALL remain usable without the bundled producer runtime. The bundled review, adversarial-review, rescue, and visual-xval runtime SHALL be declared macOS-only with Xcode Command Line Tools Swift. On unsupported platforms, setup SHALL report producer unavailability and SHALL distinguish that result from consumer skill availability.

#### Scenario: Consumer skill remains available on a non-macOS host

- **WHEN** a non-macOS user invokes status, result, config, or cancel
- **THEN** the skill performs its existing local behavior without executing `codex-pro-call`

#### Scenario: Producer stops before OAuth or network access on a non-macOS host

- **WHEN** a non-macOS user invokes review, adversarial-review, rescue, or visual-xval
- **THEN** runtime preflight returns `error=unsupported_platform` before reading OAuth data or accessing the network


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
### Requirement: Cross-harness version consistency

The Codex manifest, Claude plugin manifest, and Claude marketplace entry SHALL all declare the same strict SemVer version. A version change MUST update all three in the same commit, and the release notes SHALL name what the version adds: for 0.9.0 that is visual cross-validation (`codex-visual-xval`), while Codex native plugin distribution stays recorded as the 0.8.0 feature.

#### Scenario: Version drift blocks the release gate

- **WHEN** any one of the three version values differs
- **THEN** the automated plugin test fails and identifies every mismatched manifest path

##### Example: three published manifests declare one version

- **GIVEN** `.codex-plugin/plugin.json`, `plugins/codex-pro/.claude-plugin/plugin.json` and the `codex-pro` entry of `.claude-plugin/marketplace.json`
- **WHEN** `tests/codex-plugin.sh` runs its version consistency assertion
- **THEN** the assertion "all three published manifest versions are identical" passes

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
source: idd-24-fix1
updated: 2026-11-21
code:
  - .codex-plugin/plugin.json
  - plugins/codex-pro/.claude-plugin/plugin.json
  - .claude-plugin/marketplace.json
  - tests/codex-plugin.sh
-->

<!-- @trace
source: idd-24-fix5
updated: 2026-11-22
code:
  - .codex-plugin/plugin.json
  - plugins/codex-pro/.claude-plugin/plugin.json
  - .claude-plugin/marketplace.json
  - tests/codex-plugin.sh
-->

---
### Requirement: Native skills carry no Claude Code host wording

The source skills under `plugins/codex-pro/skills/` SHALL keep their Claude Code wording. `scripts/generate-codex-skills.sh` SHALL convert every phrase that holds only in Claude Code when it writes a native skill: Claude Code tool names and options, `allowed-tools` entries that name Claude Code tools, the way the host states the skill directory, the host's limits on one shell call, skill names written without their full prefix, and sentences that name Claude as the host. Each phrase-specific conversion SHALL state how many matches it expects and SHALL stop the generation when the count differs. After the conversions the generator SHALL scan every native skill for a closed list of Claude-only tokens and SHALL stop with a message that names the token class, the line, and where to add a rule. A line MAY name Claude Code only when it holds a phrase from the generator's explicit list of compatibility and history statements. In `codex-visual-xval`, `Claude` as the name of the protocol's first side (file names, result fields, verdicts) is not host wording.

#### Scenario: A new Claude-only phrase stops the generation

- **WHEN** a source skill gains a line that names a Claude Code tool, the host, or a skill without its full prefix, and no rule converts it
- **THEN** the generator SHALL exit non-zero and write no bundle
- **AND** the message SHALL name the kind of residue and the generator section where the rule belongs

#### Scenario: The committed native skills are clean

- **WHEN** the generator runs on the repository's source skills
- **THEN** no native `SKILL.md` SHALL contain `Claude Code`, `run_in_background`, `AskUserQuestion`, `Agent tool`, `Read tool`, or a `:codex-` name fragment, outside the allowed compatibility lines

<!-- @trace
source: idd-13-native-host-wording-and-residue-gate
updated: 2026-12-16
code:
  - scripts/generate-codex-skills.sh
  - tests/codex-skills-parity.sh
-->

