## MODIFIED Requirements

### Requirement: Shipped inline Python is isolated

The static layer SHALL use `tests/lib/inline_python.py` for every `SKILL.md` and `references/*.md` under `plugins/codex-pro/`. Every call that reads Python code from standard input or the command line, or that starts a script by its path, SHALL specify both `-I` and `-B` before the program. A call that only asks Python for its version or its help is exempt.

#### Scenario: Missing or misplaced interpreter flags

- **WHEN** a reference invokes inline Python without the flags, or a new skill passes them after the stdin marker
- **THEN** the static check fails and identifies the path, line and command of each offending call

#### Scenario: A script started by its path

- **WHEN** a skill starts a bundled script by its path without the flags
- **THEN** the static check fails and identifies the path, line and command, because Python would also look for modules in `PYTHONPATH`
