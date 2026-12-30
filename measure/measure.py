# measure.py <codex-call>: compile times and worker survival for #16. Prints Markdown.
import json, os, pathlib, platform, shutil, signal, subprocess, sys, tempfile, time
source = pathlib.Path(sys.argv[1]).read_text(encoding="utf-8")
here = pathlib.Path(__file__).resolve().parent
work = pathlib.Path(tempfile.mkdtemp())
MARK = "// MARK: - Main\n"
assert source.count("\n" + MARK) == 1, "runtime_layout_changed"
head = source[: source.index("\n" + MARK) + 1]
assert head.startswith("#!")
(work / "CodexCall.swift").write_text(head.split("\n", 1)[1], encoding="utf-8")
shutil.copy(here / "main.swift", work / "main.swift")
run = lambda *a, **k: subprocess.run(a, capture_output=True, text=True, **k)
clt = "/Library/Developer/CommandLineTools"
env = dict(os.environ)
if os.path.isdir(clt):
    env["DEVELOPER_DIR"] = clt
swiftc = "/usr/bin/swiftc"
failed = []

def build(label, cache, *flags):
    out = work / ("server" + "".join(f.replace("-", "_") for f in flags))
    start = time.monotonic()
    done = run(swiftc, *flags, "-module-cache-path", str(cache), "-o", str(out),
               str(work / "CodexCall.swift"), str(work / "main.swift"), env=env, cwd=work)
    seconds = time.monotonic() - start
    if done.returncode:
        failed.append(label)
        print(f"\n```\n{done.stderr[-4000:]}\n```\n")
    print(f"| {label} | {seconds:.1f} | {'ok' if done.returncode == 0 else 'FAILED'} |", flush=True)
    return out, done

print("### Compile time\n\n| Build | Seconds | Result |\n| --- | --- | --- |", flush=True)
cache = work / "cache-0"
binary, first = build("first use of the compiler in this job, empty module cache", cache)
build("again, same cache", cache)
for n in (1, 2, 3):
    build(f"empty module cache, run {n}", work / f"cache-{n}")
build("optimised (-O), empty module cache", work / "cache-O", "-O")
build("optimised (-O), same cache", work / "cache-O", "-O")
print(f"\nmacOS {platform.mac_ver()[0]} {platform.machine()}, {os.cpu_count()} CPUs, DEVELOPER_DIR={env.get('DEVELOPER_DIR', '(default)')}")
print(run(swiftc, "--version", env=env).stdout.strip().split("\n")[0])
print(run("/usr/bin/xcode-select", "-p").stdout.strip())
warnings = first.stderr.count("warning:")
print(f"warnings in the first build: {warnings}")
if failed:
    sys.exit("a build failed: " + ", ".join(failed))

class Server:
    def __init__(self):
        self.start = time.monotonic()
        self.p = subprocess.Popen([str(binary)], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True, start_new_session=True)
    def ask(self, method, params=None):
        self.p.stdin.write(json.dumps({"jsonrpc": "2.0", "id": 1, "method": method, "params": params or {}}) + "\n"); self.p.stdin.flush()
        return json.loads(self.p.stdout.readline())["result"]

def alive(pid):
    try: os.kill(pid, 0); return True
    except ProcessLookupError: return False

print("\n### Worker after the server is gone\n\n| The server ends by | Own session | Still running 5 s later | Counter went on |\n| --- | --- | --- | --- |")
bad = []
for how in ("SIGKILL to the server", "SIGKILL to its process group", "SIGINT, SIGTERM, SIGKILL as Claude Code does", "stdin closed"):
    server = Server(); hello = server.ask("initialize"); ready = time.monotonic() - server.start
    beat = work / f"beat-{len(how)}"
    pid = int(server.ask("tools/call", {"name": "start", "arguments": {"beat": str(beat)}})["content"][0]["text"])
    time.sleep(1.5)
    if how.startswith("SIGKILL to the"): os.kill(server.p.pid, signal.SIGKILL)
    elif how.startswith("SIGKILL"): os.killpg(server.p.pid, signal.SIGKILL)
    elif how.startswith("SIGINT"):
        for s, wait in ((signal.SIGINT, .1), (signal.SIGTERM, .4), (signal.SIGKILL, 0)):
            try: os.killpg(server.p.pid, s)
            except ProcessLookupError: pass
            time.sleep(wait)
    else: server.p.stdin.close()
    server.p.wait(timeout=10)
    before = beat.read_text().split(); time.sleep(5); after = beat.read_text().split()
    ok = (before[0] == before[1] == str(pid), alive(pid), int(after[3]) > int(before[3]))
    print("| " + " | ".join([how] + ["yes" if x else "NO" for x in ok]) + " |", flush=True)
    if not all(ok): bad.append(how)
    if alive(pid): os.kill(pid, signal.SIGKILL)
print(f"\nstart of the finished program to its answer to `initialize`: {ready * 1000:.0f} ms")
if bad:
    sys.exit("the worker did not survive: " + "; ".join(bad))
