## MODIFIED Requirements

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
