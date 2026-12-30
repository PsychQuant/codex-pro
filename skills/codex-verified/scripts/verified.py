#!/usr/bin/env python3
"""Verified delegation (#21): run Codex in a sandboxed copy of a work directory, then accept the result
only if the check command passes when this harness runs it. Python 3.9 compatible, standard library only.

    verified.py start --spec SPEC.json     copy the work directory, start the run detached, print `run=<dir>`
    verified.py poll  --run RUN [--wait N] wait up to N seconds (1-100) for the outcome and print one line
    verified.py abort --run RUN            stop a run that is still going

The reply of the agent is never trusted. What is trusted is the check command, run by this harness, in a
directory this harness builds: the caller's files as they were before the run, plus only the parts the
spec lets the agent change. The agent's own copy of the check, and anything it wrote elsewhere, is not used.

Spec (JSON object):
  workdir        directory to copy; never written to
  task_file      text file with the task for the agent
  check          the check command as a list of arguments, run with the verify directory as its working directory
  pass_token     the check passes when it exits 0 and prints a line equal to this
  editable       list of {"path": relative file} or {"path": ..., "start": line, "end": line}; with markers only
                 the lines between the two marker lines are read back
  model, effort  passed to `codex exec`
  timeout        seconds for the agent (60-7200); the whole process group is killed at the limit
  check_timeout  seconds for the check (1-3600, default 600)
  service_tier   optional
  codex          optional path of the Codex CLI (default: `codex` on PATH)

`poll` prints one of: RUNNING | ACCEPTED <result file> | REJECTED <result file> | TIMEOUT <result file> |
FAILED <class> <result file>. Exit status: 0 for RUNNING and ACCEPTED, 2 for REJECTED and FAILED, 3 for TIMEOUT.

This is a bounded exception to codex-pro's Design constraint #1: `codex exec` is run with stdin closed, in its
own process group, under a hard timeout, and every outcome is written to a result file.
"""
import datetime
import hashlib
import json
import os
import re
import secrets
import shutil
import signal
import subprocess
import sys
import time

MAX_FILE = 4 * 1024 * 1024
FINAL = ("accepted", "rejected", "timeout", "failed")
ERRORS = ("rate_limit", "oauth_invalid", "timeout", "check_failed", "check_timeout", "readback_invalid",
          "runtime_unavailable", "backend_error", "aborted", "supervisor_lost", "internal_error")


class Stop(Exception):
    def __init__(self, error, detail):
        super().__init__(detail)
        self.error, self.detail = error, detail


def say(obj):
    print(json.dumps(obj, ensure_ascii=False))


def write_atomic(path, data):
    tmp = "%s.tmp.%d" % (path, os.getpid())
    with open(tmp, "w", encoding="utf-8") as fh:
        fh.write(data)
        fh.flush()
        os.fsync(fh.fileno())
    os.replace(tmp, path)


def read_json(path):
    try:
        with open(path, encoding="utf-8") as fh:
            return json.load(fh)
    except (OSError, ValueError):
        return None


def one_line(text, limit=500):
    return re.sub(r"[\x00-\x1f\x7f]+", " ", str(text)).strip()[:limit]


def relative_file(path):
    """A path inside the work directory: relative, no `..`, no empty part."""
    if not isinstance(path, str) or not path or os.path.isabs(path) or "\x00" in path:
        return False
    parts = path.split("/")
    return all(p not in ("", ".", "..") for p in parts)


def load_spec(path):
    spec = read_json(path)
    if not isinstance(spec, dict):
        raise Stop("target_invalid", "the spec is not a JSON object")
    text = lambda v: isinstance(v, str) and bool(v) and not re.search(r"[\x00-\x1f\x7f]", v)
    number = lambda v, lo, hi: isinstance(v, int) and not isinstance(v, bool) and lo <= v <= hi
    spec.setdefault("check_timeout", 600)
    problems = []
    if not text(spec.get("workdir")) or not os.path.isdir(spec["workdir"]) or os.path.islink(spec["workdir"]):
        problems.append("workdir is not a directory")
    if not text(spec.get("task_file")) or not os.path.isfile(spec["task_file"]):
        problems.append("task_file is not a file")
    check = spec.get("check")
    if not (isinstance(check, list) and check and all(text(a) for a in check)):
        problems.append("check is not a non-empty list of arguments")
    if not text(spec.get("pass_token")) or spec["pass_token"] != spec["pass_token"].strip():
        problems.append("pass_token is not one line of text")
    for key in ("model", "effort"):
        if not text(spec.get(key)) or not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._:-]{0,63}", spec[key]):
            problems.append("%s is missing or not an identifier" % key)
    if "service_tier" in spec and not (text(spec["service_tier"]) and re.fullmatch(r"[a-z]{1,20}", spec["service_tier"])):
        problems.append("service_tier is not a lowercase word")
    if not number(spec.get("timeout"), 60, 7200):
        problems.append("timeout is not a whole number of seconds from 60 to 7200")
    if not number(spec.get("check_timeout"), 1, 3600):
        problems.append("check_timeout is not a whole number of seconds from 1 to 3600")
    if "codex" in spec and not text(spec["codex"]):
        problems.append("codex is not a path")
    editable = spec.get("editable")
    if not (isinstance(editable, list) and editable):
        problems.append("editable is not a non-empty list")
        editable = []
    seen = set()
    for entry in editable:
        if not isinstance(entry, dict) or not relative_file(entry.get("path")):
            problems.append("an editable entry has no relative path inside the work directory")
            continue
        if entry["path"] in seen:
            problems.append("editable path given twice: %s" % one_line(entry["path"], 100))
        seen.add(entry["path"])
        marks = [entry.get("start"), entry.get("end")]
        if any(m is not None for m in marks) and not (all(text(m) for m in marks) and marks[0] != marks[1]):
            problems.append("start and end markers must both be given, as two different lines")
        if set(entry) - {"path", "start", "end"}:
            problems.append("an editable entry has an unknown key")
    if isinstance(check, list) and check and isinstance(check[0], str):
        if os.path.normpath(check[0]).lstrip("./") in {os.path.normpath(p) for p in seen}:
            problems.append("the check command is one of the editable files")
    if set(spec) - {"workdir", "task_file", "check", "pass_token", "editable", "model", "effort", "timeout",
                    "check_timeout", "service_tier", "codex"}:
        problems.append("the spec has an unknown key")
    if problems:
        raise Stop("target_invalid", "; ".join(problems))
    return spec


def copy_tree(src, dst):
    """A copy that keeps symbolic links as links, so nothing outside the tree is read into it."""
    shutil.copytree(src, dst, symlinks=True)


def regular_inside(root, rel):
    """The path of `rel` under `root` if every part of it is a real directory and the file a regular file."""
    at = root
    parts = rel.split("/")
    for part in parts[:-1]:
        at = os.path.join(at, part)
        if os.path.islink(at) or not os.path.isdir(at):
            return None
    full = os.path.join(at, parts[-1])
    if os.path.islink(full) or not os.path.isfile(full) or os.path.getsize(full) > MAX_FILE:
        return None
    return full


def region(text, start, end, what):
    lines = text.split("\n")
    s = [i for i, line in enumerate(lines) if line.strip() == start]
    e = [i for i, line in enumerate(lines) if line.strip() == end]
    if len(s) != 1 or len(e) != 1 or s[0] >= e[0]:
        raise Stop("readback_invalid", "%s does not hold the start and end marker lines once each, in order" % what)
    return lines, s[0], e[0]


def build_verify(run, spec):
    """The directory the check runs in: the caller's files, plus only what the agent was allowed to change."""
    pristine, work, verify = (os.path.join(run, n) for n in ("pristine", "work", "verify"))
    if os.path.lexists(verify):
        shutil.rmtree(verify)
    copy_tree(pristine, verify)
    for entry in spec["editable"]:
        rel = entry["path"]
        got = regular_inside(work, rel)
        if got is None:
            raise Stop("readback_invalid", "%s is missing, not a regular file, reached through a link, or larger "
                       "than %d bytes after the run" % (one_line(rel, 200), MAX_FILE))
        target = os.path.join(verify, *rel.split("/"))
        if os.path.islink(target) or (os.path.lexists(target) and not os.path.isfile(target)):
            raise Stop("readback_invalid", "%s is not a regular file in the work directory as given" % one_line(rel, 200))
        if entry.get("start") is None:
            os.makedirs(os.path.dirname(target), exist_ok=True)
            shutil.copyfile(got, target)
            continue
        base = regular_inside(pristine, rel)
        if base is None:
            raise Stop("readback_invalid", "%s has markers but is not a regular file in the work directory as given"
                       % one_line(rel, 200))
        try:
            with open(base, encoding="utf-8") as fh:
                old = fh.read()
            with open(got, encoding="utf-8") as fh:
                new = fh.read()
        except UnicodeDecodeError:
            raise Stop("readback_invalid", "%s is not UTF-8 text" % one_line(rel, 200))
        old_lines, a, b = region(old, entry["start"], entry["end"], "the original " + one_line(rel, 200))
        new_lines, c, d = region(new, entry["start"], entry["end"], one_line(rel, 200) + " after the run")
        with open(target, "w", encoding="utf-8") as fh:
            fh.write("\n".join(old_lines[:a + 1] + new_lines[c + 1:d] + old_lines[b:]))
    return verify


def run_group(argv, cwd, limit, log_path, run=None, pgid_name=None, env=None):
    """Run a command with stdin closed, in its own process group, and kill the whole group at the limit.
    Returns (exit status or None on timeout, seconds)."""
    began = time.monotonic()
    with open(log_path, "wb") as log:
        try:
            proc = subprocess.Popen(argv, cwd=cwd, stdin=subprocess.DEVNULL, stdout=log, stderr=subprocess.STDOUT,
                                    start_new_session=True, env=env)
        except OSError as exc:
            raise Stop("runtime_unavailable", "could not start %s: %s" % (one_line(argv[0], 200), exc.strerror))
        if run and pgid_name:
            write_atomic(os.path.join(run, pgid_name), str(proc.pid))
        try:
            status = proc.wait(timeout=limit)
        except subprocess.TimeoutExpired:
            status = None
        finally:
            for sig in (signal.SIGTERM, signal.SIGKILL):   # the group, also when the leader has already ended
                try:
                    os.killpg(proc.pid, sig)
                except (ProcessLookupError, PermissionError):
                    break
                if sig == signal.SIGTERM:
                    try:
                        proc.wait(timeout=5)
                    except subprocess.TimeoutExpired:
                        pass
                    time.sleep(0.2)
            proc.wait()
    return status, round(time.monotonic() - began, 1)


def tail(path, size=4000):
    try:
        with open(path, "rb") as fh:
            fh.seek(0, 2)
            fh.seek(max(0, fh.tell() - size))
            return fh.read().decode("utf-8", "replace")
    except OSError:
        return ""


def classify(log_text):
    low = log_text.lower()
    if "rate limit" in low or "429" in low or "usage limit" in low:
        return "rate_limit"
    if "401" in low or "unauthorized" in low or "not logged in" in low or "login" in low:
        return "oauth_invalid"
    return "backend_error"


def prompt_for(spec, task):
    lines = [task.rstrip(), "", "---", "Rules of this run (set by the harness that started you):",
             "- Work only inside the current directory.",
             "- You may change only these files:"]
    for entry in spec["editable"]:
        if entry.get("start") is None:
            lines.append("  - %s" % entry["path"])
        else:
            lines.append("  - %s, and only the lines between the line `%s` and the line `%s`; keep both marker lines"
                         % (entry["path"], entry["start"], entry["end"]))
    lines += ["- Anything else you change is discarded before the result is checked, including the check itself.",
              "- After every change run: %s" % " ".join(spec["check"]),
              "- You are done only when that command prints a line that is exactly: %s" % spec["pass_token"],
              "- The harness runs the same check again on its own copy; only that run decides.",
              "- If you cannot make it pass, stop and say why in your last message. Do not claim success."]
    return "\n".join(lines) + "\n"


def write_result(run, spec, status):
    """The result file: every outcome has one."""
    fm = [("skill", "verified"), ("outcome", status["outcome"]), ("target", one_line(spec["workdir"], 200)),
          ("model", spec["model"]), ("effort", spec["effort"]), ("timestamp", status["finished"]),
          ("check", json.dumps(spec["check"], ensure_ascii=False)), ("pass_token", json.dumps(spec["pass_token"])),
          ("codex_seconds", status.get("codex_seconds", 0)), ("check_seconds", status.get("check_seconds", 0)),
          ("run", os.path.basename(run))]
    if status.get("error"):
        fm.append(("error", status["error"]))
    body = ["---"] + ["%s: %s" % kv for kv in fm] + ["---", "", "# Codex Verified Delegation — %s" % status["outcome"], ""]
    body += ["## Outcome", "", status.get("detail") or status["outcome"], ""]
    body += ["## Accepted files", ""]
    if status.get("files"):
        body += ["| file | sha256 |", "|---|---|"] + ["| `%s` | `%s` |" % (f, h) for f, h in status["files"]]
        body += ["", "The accepted copies are in `%s/accepted/`." % os.path.relpath(run)]
    else:
        body += ["None. Nothing from this run was accepted."]
    body += ["", "## Check output (the harness's own run)", "", "```", tail(os.path.join(run, "check.log"), 3000).rstrip() or "(the check was not run)", "```", ""]
    last = tail(os.path.join(run, "last_message.txt"), 3000).strip()
    body += ["## Agent's last message (not trusted, not used for the outcome)", "", "```", last or "(none)", "```", ""]
    write_atomic(status["result"], "\n".join(body))


def finish(run, spec, outcome, error=None, detail="", **more):
    status = read_json(os.path.join(run, "status.json")) or {}
    status.update(outcome=outcome, error=error, detail=one_line(detail, 800),
                  finished=datetime.datetime.now().astimezone().isoformat(timespec="seconds"), **more)
    try:
        write_result(run, spec, status)
    finally:
        write_atomic(os.path.join(run, "status.json"), json.dumps(status))
    return status


def supervise(run):
    spec = read_json(os.path.join(run, "spec.json"))
    try:
        with open(spec["task_file"], encoding="utf-8") as fh:
            task = fh.read()
        work = os.path.join(run, "work")
        codex = spec.get("codex") or shutil.which("codex")
        if not codex:
            raise Stop("runtime_unavailable", "the Codex CLI (`codex`) is not on PATH")
        argv = [codex, "exec", "-s", "workspace-write", "--skip-git-repo-check", "-C", work, "-m", spec["model"],
                "-c", 'model_reasoning_effort="%s"' % spec["effort"]]
        if spec.get("service_tier"):
            argv += ["-c", 'service_tier="%s"' % spec["service_tier"]]
        argv += ["-o", os.path.join(run, "last_message.txt"), prompt_for(spec, task)]
        code, codex_seconds = run_group(argv, work, spec["timeout"], os.path.join(run, "codex.log"), run, "codex.pgid")
        if os.path.exists(os.path.join(run, "abort")):
            return finish(run, spec, "failed", "aborted", "the run was aborted; nothing was checked or accepted",
                          codex_seconds=codex_seconds)
        if code is None:
            return finish(run, spec, "timeout", "timeout", "the agent did not finish within %d seconds; its process "
                          "group was killed and nothing was checked or accepted" % spec["timeout"], codex_seconds=codex_seconds)
        if code != 0:
            return finish(run, spec, "failed", classify(tail(os.path.join(run, "codex.log"))),
                          "codex exec ended with status %d; nothing was checked or accepted" % code, codex_seconds=codex_seconds)
        verify = build_verify(run, spec)
        check_code, check_seconds = run_group(spec["check"], verify, spec["check_timeout"], os.path.join(run, "check.log"))
        times = dict(codex_seconds=codex_seconds, check_seconds=check_seconds)
        if check_code is None:
            return finish(run, spec, "rejected", "check_timeout", "the harness's own run of the check did not finish "
                          "within %d seconds" % spec["check_timeout"], **times)
        with open(os.path.join(run, "check.log"), encoding="utf-8", errors="replace") as fh:
            printed = any(line.strip() == spec["pass_token"] for line in fh)
        if check_code != 0 or not printed:
            return finish(run, spec, "rejected", "check_failed", "the harness's own run of the check did not pass "
                          "(exit status %d, pass token %s)" % (check_code, "printed" if printed else "not printed"), **times)
        files = []
        for entry in spec["editable"]:
            src = os.path.join(verify, *entry["path"].split("/"))
            dst = os.path.join(run, "accepted", *entry["path"].split("/"))
            os.makedirs(os.path.dirname(dst), exist_ok=True)
            shutil.copyfile(src, dst)
            with open(dst, "rb") as fh:
                files.append([entry["path"], hashlib.sha256(fh.read()).hexdigest()])
        return finish(run, spec, "accepted", None, "the check passed when the harness ran it on its own copy", files=files, **times)
    except Stop as stop:
        outcome = "rejected" if stop.error == "readback_invalid" else "failed"
        return finish(run, spec, outcome, stop.error, stop.detail)
    except Exception as exc:   # every outcome has a result file
        return finish(run, spec, "failed", "internal_error", "%s: %s" % (type(exc).__name__, exc))


def start(spec_path):
    spec = load_spec(spec_path)
    spec["workdir"], spec["task_file"] = os.path.realpath(spec["workdir"]), os.path.realpath(spec["task_file"])
    stamp = datetime.datetime.now().astimezone()
    name = stamp.strftime("%Y%m%dT%H%M%S") + "-" + secrets.token_hex(3)
    holder = os.path.join(os.getcwd(), ".codex-pro")
    os.makedirs(holder, exist_ok=True)
    run = os.path.join(holder, "verified-run-" + name)
    os.mkdir(run, 0o700)
    if os.path.commonpath([os.path.realpath(run), spec["workdir"]]) == spec["workdir"]:
        os.rmdir(run)
        raise Stop("target_invalid", "the work directory holds the directory the run would be kept in; "
                   "give a directory that does not contain .codex-pro")
    for entry in spec["editable"]:
        if entry.get("start") is not None and regular_inside(spec["workdir"], entry["path"]) is None:
            shutil.rmtree(run)
            raise Stop("target_invalid", "%s has markers but is not a regular file in the work directory" % one_line(entry["path"], 200))
    copy_tree(spec["workdir"], os.path.join(run, "pristine"))
    copy_tree(spec["workdir"], os.path.join(run, "work"))
    result = os.path.join(holder, "verified-%s.md" % name)
    write_atomic(os.path.join(run, "spec.json"), json.dumps(spec))
    write_atomic(os.path.join(run, "status.json"), json.dumps({"outcome": "running", "result": result,
                 "started": stamp.isoformat(timespec="seconds")}))
    with open(os.path.join(run, "supervisor.log"), "wb") as log:
        # A fresh interpreter does not inherit start's isolation flags.
        argv = [sys.executable, "-I", "-B", "-X", "utf8", os.path.abspath(__file__), "_supervise", run]
        proc = subprocess.Popen(argv, stdin=subprocess.DEVNULL, stdout=log, stderr=subprocess.STDOUT,
                                start_new_session=True)
    write_atomic(os.path.join(run, "supervisor.pid"), str(proc.pid))
    say({"run": os.path.relpath(run), "result": os.path.relpath(result), "timeout": spec["timeout"]})
    return 0


def alive(pid):
    try:
        os.kill(pid, 0)
    except ProcessLookupError:
        return False
    except PermissionError:
        return True
    try:   # a finished child that was never waited for is not alive
        with open("/proc/%d/stat" % pid) as fh:
            return fh.read().rsplit(")", 1)[1].split()[0] != "Z"
    except (OSError, IndexError):
        return True


def poll(run, wait):
    if not os.path.isfile(os.path.join(run, "spec.json")):
        raise Stop("target_invalid", "not a verified run directory")
    deadline = time.monotonic() + wait
    while True:
        status = read_json(os.path.join(run, "status.json")) or {}
        outcome = status.get("outcome")
        if outcome in FINAL:
            break
        try:
            with open(os.path.join(run, "supervisor.pid")) as fh:
                pid = int(fh.read().strip())
        except (OSError, ValueError):
            pid = None
        if pid is not None and not alive(pid):
            time.sleep(0.3)   # it may have written the outcome as it ended
            status = read_json(os.path.join(run, "status.json")) or {}
            if status.get("outcome") not in FINAL:
                status = finish(run, read_json(os.path.join(run, "spec.json")), "failed", "supervisor_lost",
                                "the process that watched the run is gone and left no outcome; nothing was accepted")
            outcome = status["outcome"]
            break
        if time.monotonic() >= deadline:
            print("RUNNING")
            return 0
        time.sleep(0.5)
    result = os.path.relpath(status["result"])
    if outcome == "accepted":
        print("ACCEPTED %s" % result)
        return 0
    if outcome == "timeout":
        print("TIMEOUT %s" % result)
        return 3
    if outcome == "rejected":
        print("REJECTED %s" % result)
    else:
        print("FAILED %s %s" % (status.get("error") or "internal_error", result))
    return 2


def abort(run):
    if not os.path.isfile(os.path.join(run, "spec.json")):
        raise Stop("target_invalid", "not a verified run directory")
    status = read_json(os.path.join(run, "status.json")) or {}
    if status.get("outcome") in FINAL:
        say({"aborted": False, "reason": "the run had already ended (%s)" % status["outcome"]})
        return 0
    write_atomic(os.path.join(run, "abort"), "")
    try:
        with open(os.path.join(run, "codex.pgid")) as fh:
            os.killpg(int(fh.read().strip()), signal.SIGTERM)
    except (OSError, ValueError):
        pass
    say({"aborted": True})
    return 0


def main(argv):
    args = dict(zip(argv[1::2], argv[2::2])) if len(argv) % 2 == 1 else None
    try:
        if argv[:1] == ["_supervise"] and len(argv) == 2:
            supervise(argv[1])
            return 0
        if args is None or not argv:
            raise Stop("target_invalid", "usage: verified.py start --spec FILE | poll --run RUN [--wait N] | abort --run RUN")
        if argv[0] == "start" and set(args) == {"--spec"}:
            return start(args["--spec"])
        if argv[0] == "poll" and set(args) <= {"--run", "--wait"} and "--run" in args:
            wait = args.get("--wait", "1")
            if not re.fullmatch(r"[0-9]{1,3}", wait) or not 1 <= int(wait) <= 100:
                raise Stop("target_invalid", "--wait is a whole number of seconds from 1 to 100")
            return poll(args["--run"], int(wait))
        if argv[0] == "abort" and set(args) == {"--run"}:
            return abort(args["--run"])
        raise Stop("target_invalid", "usage: verified.py start --spec FILE | poll --run RUN [--wait N] | abort --run RUN")
    except Stop as stop:
        say({"error": stop.error, "detail": stop.detail})
        return 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
