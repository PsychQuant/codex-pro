#!/usr/bin/env python3
"""Stand-in for `claude -p` in the test of on-your-mac.sh: start the server of .mcp.json, say initialize, end it."""
import json, os, subprocess, sys
if "--version" in sys.argv: print("stand-in"); sys.exit()
server = json.load(open(".mcp.json"))["mcpServers"]["measure"]
p = subprocess.Popen([server["command"]], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True, env={**os.environ, **server["env"]})
p.stdin.write('{"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {}}\n'); p.stdin.flush(); p.stdout.readline()
p.kill(); p.wait(); print(open("hello.txt").read().strip())
