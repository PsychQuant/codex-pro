## ADDED Requirements

### Requirement: Continuous integration runs the automated layers

The repository SHALL have a GitHub Actions workflow at `.github/workflows/tests.yml` that runs `bash tests/run.sh` for every pull request and for every push to `main`, once on a standard GitHub-hosted Linux runner and once on a standard GitHub-hosted macOS runner. A failure on one system SHALL NOT cancel the run on the other. On macOS the workflow SHALL also run `bash tests/codex-runtime.sh --smoke`, also when the suite before it failed. The workflow SHALL give its token no permission beyond reading the repository contents, SHALL use no secret, SHALL NOT use the `pull_request_target` event, and SHALL NOT run `tests/e2e.sh` or any other command that calls Codex. `tests/static.sh` SHALL compare the file, without its comments and blank lines, with the text that has these properties, so that any other change to it fails too.

#### Scenario: A pull request gets both results

- **WHEN** a commit is pushed to a pull request
- **THEN** the workflow runs the suite on Linux and on macOS and reports one result for each

#### Scenario: A weakened workflow fails the static layer

- **WHEN** the workflow file loses one of the required properties, or gains a line that takes one away
- **THEN** `tests/static.sh` fails and prints the lines that differ

##### Example: properties of the workflow

| Change to a copy of the workflow | The check names |
| -------------------------------- | --------------- |
| the `macos-latest` entry is removed | `macos-latest` |
| the `ubuntu-latest` entry is removed | `ubuntu-latest` |
| `pull_request:` becomes `pull_request_target:` | `pull_request` |
| `contents: read` becomes `contents: write` | `contents: read` |
| a step reads `secrets.TOKEN` | `secrets` |
| a step runs `bash tests/e2e.sh` | `tests/e2e.sh` |
| the step that runs `bash tests/run.sh` is removed | `tests/run.sh` |
| the smoke test step is removed | `--smoke` |
| the step that runs the suite gets a condition | `if: runner.os == 'Linux'` |
| the job may fail without a red result | `continue-on-error` |
| an event gets a filter on paths | `paths` |
| the file is missing | `missing` |
