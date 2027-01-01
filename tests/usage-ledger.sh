#!/usr/bin/env bash
# Ledger fixtures use temporary SQLite databases and local Git worktrees only.
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
source "$here/lib/assert.sh"

if python3 -B "$here/test_usage_ledger.py" -v; then
  pass "offline usage ledger regressions"
else
  fail "offline usage ledger regressions"
fi
report_summary "usage-ledger"
