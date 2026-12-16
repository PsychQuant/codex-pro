## MODIFIED Requirements

### Requirement: Cancel output contains the stateless-explainer plus three remediation lines

The skill SHALL print an explainer paragraph stating that each producer invocation is single-shot and stateless (one `codex-call` worker started with `--detach`, one HTTPS request, waited for with `--poll`, ended by `--max-time`), that the skill keeps no job list and no run id, and that therefore there is nothing for cancel to terminate and it signals no process. The explainer SHALL NOT say that no background worker exists. The skill SHALL follow the explainer with three numbered remediation lines: (1) in the session that started the run, ask Claude to abort it with `codex-call --abort <run id>`, stating that Ctrl-C alone stops the waiting and not the worker (and that the synchronous visual-xval call is stopped by Ctrl-C), (2) wait for the `--max-time 600` hard timeout, (3) a future codex-pro may let this skill abort a run. The skill SHALL close with the literal sentence `This message is not an error. exit 0.` The output SHALL be deterministic — identical wording on every invocation — so users can recognise it as a known displayed limitation rather than a transient failure.

#### Scenario: Explainer contains required substrings

- **WHEN** a user invokes `/codex-pro:codex-cancel`
- **THEN** stdout MUST contain the substring `stateless`
- **AND** stdout MUST contain the substring `Ctrl-C`
- **AND** stdout MUST contain the substring `--max-time 600`
- **AND** stdout MUST contain the substring `v0.3` or `future`
- **AND** stdout MUST contain the substring `not an error`

#### Scenario: Output is deterministic across invocations

- **WHEN** a user invokes `/codex-pro:codex-cancel` twice in succession
- **THEN** the two stdout outputs MUST be byte-identical
