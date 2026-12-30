#!/bin/bash
# Measurement for codex-pro issue #16 on a real Mac (tasks 2.2). About three minutes.
#
#   bash on-your-mac.sh          Claude Code in the terminal (needs `claude`; six short answers from Haiku)
#   bash on-your-mac.sh --app    Claude Code in the Claude app: you open the folders yourself
#
# It sends nothing to Codex and does not read your sign-in. It makes one folder named codex-pro-measure in your home
# folder, one in Documents and one on the Desktop, and removes the three at the end. It prints a report without your
# name or your paths; copy that back into the thread.
set -u
here=$(cd "$(dirname "$0")" && pwd)
mode=${1:-terminal}
tty=${MEASURE_TTY:-/dev/tty}
claude=${MEASURE_CLAUDE:-claude}
work=$(mktemp -d)
name=codex-pro-measure
places=("$HOME/$name" "$HOME/Documents/$name" "$HOME/Desktop/$name")
labels=("home folder" "Documents" "Desktop")
report=$work/report.md
say() { printf '%s\n' "$*" | tee -a "$report"; }
finish() {
  for p in "${places[@]}"; do
    [ -f "$p/.made-by-measure" ] || continue
    rm -f "$p/.made-by-measure" "$p/hello.txt" "$p/.mcp.json" "$p"/written-by-*.txt
    rmdir "$p" 2>/dev/null || echo "left in place, because it holds something else: $p"
  done
}
trap finish EXIT

for p in "${places[@]}"; do
  if [ -e "$p" ]; then echo "$p exists already; move it away and run this again"; exit 1; fi
done
if ! /usr/bin/xcrun --find swiftc >/dev/null 2>&1; then
  echo "The Swift compiler is missing. Install it with: xcode-select --install"; exit 1
fi
if [ "$mode" != --app ] && ! command -v "$claude" >/dev/null 2>&1; then
  echo "claude is not on your PATH. If you use Claude Code in the Claude app, run: bash on-your-mac.sh --app"; exit 1
fi

echo "1 of 2: compile the small server"
awk 'NR > 1 { if ($0 == "// MARK: - Main") exit; print }' "$here/../plugins/codex-pro/runtime/codex-call" > "$work/CodexCall.swift"
cp "$here/main.swift" "$work/main.swift"
build() {   # build <label> <module cache>
  local start end
  start=$(/usr/bin/python3 -c 'import time; print(time.time())')
  if ! /usr/bin/swiftc -module-cache-path "$2" -o "$work/server" "$work/CodexCall.swift" "$work/main.swift" 2>"$work/swift.txt"; then
    tail -n 20 "$work/swift.txt"; echo "the compilation failed"; exit 1
  fi
  end=$(/usr/bin/python3 -c 'import time; print(time.time())')
  say "$(awk -v l="$1" -v a="$start" -v b="$end" 'BEGIN { printf "| %s | %.1f s |", l, b - a }')"
}
say "### codex-pro #16, on a real Mac"
say ""
say "macOS $(sw_vers -productVersion), $(uname -m), $(sysctl -n machdep.cpu.brand_string 2>/dev/null)"
say "Claude Code: $("$claude" --version 2>/dev/null || echo 'in the app'), measured with: ${mode#--}"
say ""
say "| Compilation | Time |"
say "| --- | --- |"
build "first, empty module cache" "$work/cache"
build "second" "$work/cache"
say ""
say "| Folder | Start | Permission window | Server | Worker after the server is gone | Command run by Claude Code |"
say "| --- | --- | --- | --- | --- | --- |"

echo
echo "2 of 2: start the server from Claude Code in three folders, twice each."
echo "When macOS shows a permission window, choose Allow. After each start you are asked whether there was one."
i=0
for p in "${places[@]}"; do
  label=${labels[$i]}; i=$((i + 1))
  if ! mkdir "$p" || ! : > "$p/.made-by-measure" || ! echo hello > "$p/hello.txt"; then
    say "| $label | - | - | this terminal cannot write there | - | - |"; continue
  fi
  for start in 1 2; do
    log=$work/log-$i-$start; : > "$log"
    printf '{"mcpServers": {"measure": {"command": "%s", "args": [], "env": {"MEASURE_LOG": "%s"}}}}\n' "$work/server" "$log" > "$p/.mcp.json"
    if [ "$mode" = --app ]; then
      echo; echo "In the Claude app, open the folder \"$label/$name\" in a new local Claude Code session, allow the server"
      echo "\"measure\", send:  Run the command cat hello.txt  and then close that session."
      printf 'Press Return when that is done. '; read -r _ <"$tty"
      printf 'Did the answer show "hello"? (y/n) '; read -r shell <"$tty"
    else
      echo "- $label, start $start"
      answer=$(cd "$p" && "$claude" -p 'Run the command cat hello.txt with the Bash tool and answer with its output only.' \
        --model haiku --mcp-config .mcp.json --strict-mcp-config --allowedTools 'Bash(cat hello.txt)' </dev/null 2>&1)
      case "$answer" in *hello*) shell=yes ;; *) shell="NO: $(printf '%s' "$answer" | tail -n 1 | sed "s|$HOME|~|g" | cut -c1-80 | tr '|' '/')" ;; esac
    fi
    printf 'Did macOS show a permission window? (y/n, and for what) '; read -r window <"$tty"
    n=0; while ! grep -q '^worker' "$log" && [ $n -lt 20 ]; do sleep 1; n=$((n + 1)); done
    server=$(sed -n 's/^server //p' "$log" | head -n 1); worker=$(sed -n 's/^worker //p' "$log" | head -n 1)
    say "| $label | $start | $window | ${server:-not started} | ${worker:-no record} | $shell |"
  done
done
echo
echo "Done. Copy everything from here on into the thread:"
echo
cat "$report"
