#!/usr/bin/env python3
"""Check the CI workflow's required properties (#60; openspec/specs/tests, "Continuous integration runs the automated
layers"). Usage: ci_workflow.py <workflow file>. Prints one line per lost property. Exit 0: all hold, 1: some do not.

It reads lines, not YAML: the suite may not need a package outside the standard library. The file it checks is this
repository's own, so a form this script does not know counts as lost.
"""
import re
import sys


def problems(path):
    try:
        with open(path, encoding="utf-8") as handle:
            raw = handle.read()
    except OSError:
        return ["the workflow file is missing or cannot be read"]
    lines = [line.rstrip() for line in raw.splitlines() if not line.lstrip().startswith("#")]
    text = "\n".join(lines) + "\n"
    found = []

    def need(pattern, what):
        if not re.search(pattern, text, flags=re.M):
            found.append(what)

    def refuse(pattern, what):
        if re.search(pattern, text, flags=re.M):
            found.append(what)

    need(r"^on:\n(?:  .*\n)*?  pull_request:$", "no pull_request event")
    need(r"^on:\n(?:  .*\n)*?  push:\n    branches: \[main\]$", "no push event for main")
    refuse(r"pull_request_target", "the pull_request_target event is used")
    systems = re.search(r"^ +os: \[([^\]]*)\]$", text, flags=re.M)
    names = [name.strip() for name in systems.group(1).split(",")] if systems else []
    for name in ("ubuntu-latest", "macos-latest"):
        if name not in names:
            found.append("no run on " + name)
    for name in names:
        if name not in ("ubuntu-latest", "macos-latest"):
            found.append("a runner that is not one of the two standard ones: " + name)
    if re.findall(r"^ +runs-on: (.*)$", text, flags=re.M) != ["${{ matrix.os }}"]:
        found.append("runs-on is not the matrix's system")
    need(r"^ +fail-fast: false$", "a failure on one system cancels the other (fail-fast)")
    if re.findall(r"^( *)permissions:(.*)\n((?:\1 +.*\n)*)", text, flags=re.M) != [("", "", "  contents: read\n")]:
        found.append("the token's permissions are not exactly contents: read")
    refuse(r"\bsecrets\b", "secrets are used")
    need(r"^ +run: bash tests/run\.sh$", "no step runs bash tests/run.sh")
    need(r"^ +if: \$\{\{ !cancelled\(\) && runner\.os == 'macOS' \}\}\n +run: bash tests/codex-runtime\.sh --smoke$",
         "no macOS step runs bash tests/codex-runtime.sh --smoke")
    refuse(r"tests/e2e\.sh|codex-call|codex exec|codex login|codex-pro-call", "a step calls Codex or runs tests/e2e.sh")
    return found


if __name__ == "__main__":
    if len(sys.argv) != 2:
        print("usage: ci_workflow.py <workflow file>", file=sys.stderr)
        sys.exit(64)
    lost = problems(sys.argv[1])
    print("\n".join(lost))
    sys.exit(1 if lost else 0)
