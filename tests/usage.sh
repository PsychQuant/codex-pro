#!/usr/bin/env bash
# tests/usage.sh — Layer 2 behavioral test for /codex-pro:codex-usage (#72).
# Compiles the report once and runs tests/usage.py against the program. Offline: no Codex, no sign-in, and a journal
# of invented records in a temporary folder. Needs the Swift of macOS, as codex-call does; elsewhere it says so.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
. "$HERE/lib/isolate.sh" 2>/dev/null || true
SCRIPT="$HERE/../plugins/codex-pro/skills/codex-usage/scripts/usage.swift"
if [ "$(uname -s)" != Darwin ]; then
  echo "SKIP: codex-usage is for macOS; the macOS job runs this layer"
  echo "summary: 0 pass / 0 fail / 0 total"
  exit 0
fi
work="$(mktemp -d)"; trap 'rm -rf "$work"' EXIT
cp "$SCRIPT" "$work/main.swift"
if ! /usr/bin/swiftc -swift-version 5 -o "$work/usage" "$work/main.swift" 2>"$work/err"; then
  cat "$work/err"; echo "summary: 0 pass / 1 fail / 1 total"; exit 1
fi
if [ -s "$work/err" ]; then   # /usr/bin/swift prints a warning with every report, where SKILL.md looks for files that were not read
  cat "$work/err"; echo "the script compiles with a warning"; echo "summary: 0 pass / 1 fail / 1 total"; exit 1
fi
USAGE_BIN="$work/usage" python3 -B "$HERE/usage.py" >"$work/out" 2>&1; rc=$?
cat "$work/out"
total="$(sed -n 's/^Ran \([0-9]*\) test.*/\1/p' "$work/out")"; total="${total:-0}"
bad="$(sed -n 's/^FAILED (\(.*\))/\1/p' "$work/out" | grep -oE '[0-9]+' | paste -sd+ - | sed 's/^$/0/' | bc)"; bad="${bad:-0}"
[ "$rc" -eq 0 ] || [ "$bad" -gt 0 ] || bad=1
[ "$bad" -le "$total" ] || bad="$total"   # a test with several failing parts counts once
[ "$total" -gt 0 ] || { bad=1; total=1; }
grep -q "skipped=" "$work/out" && { bad=1; echo "a skipped test is not a pass"; }
echo "summary: $((total - bad)) pass / $bad fail / $total total"
[ "$bad" -eq 0 ]
