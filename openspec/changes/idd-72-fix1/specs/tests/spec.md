## MODIFIED Requirements

### Requirement: Continuous integration runs the automated layers

The repository SHALL have a GitHub Actions workflow at `.github/workflows/tests.yml` for every pull request and for every push to `main`. It SHALL run `bash tests/run.sh` on a standard GitHub-hosted Linux runner. On a standard GitHub-hosted macOS runner it SHALL run what only a Mac can show: the layers `static` (its `bash -n` with the system's bash), `codex-plugin` (its checker with the system's Python), `setup`, `codex-runtime`, `batch`, `review`, `rescue`, `adversarial-review`, `status`, `usage`, `result`, `config` and `verified` with the `bash` and the `python3` of the system, the layer `visual-xval` with a `python3` that is new enough for it (3.10), and `bash tests/codex-runtime.sh --smoke`; each of the three also when one before it failed. A failure on one system SHALL NOT cancel the run on the other. The workflow SHALL give its token no permission beyond reading the repository contents, SHALL use no secret, SHALL NOT use the `pull_request_target` event, and SHALL NOT run `tests/e2e.sh` or any other command that calls Codex. `tests/static.sh` SHALL compare the file, without its comments and blank lines, with the text that has these properties, so that any other change to it fails too.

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
