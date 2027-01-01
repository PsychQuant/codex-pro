#!/usr/bin/env python3
"""Tests of the usage report (#72): plugins/codex-pro/skills/codex-usage/scripts/usage.swift.

Every number, time and identifier here is invented. Run through tests/usage.sh, which compiles the script once and
passes the program in USAGE_BIN. Nothing here calls Codex or reads the real journal.
"""
import csv
import io
import json
import os
import stat
import subprocess
import tempfile
import time
import unittest
from datetime import datetime, timedelta, timezone
from pathlib import Path

BIN = os.environ["USAGE_BIN"]
T0 = datetime(2001, 2, 3, 4, 0, 0, tzinfo=timezone.utc)
MONTH = "2001-02"


def at(seconds):
    return (T0 + timedelta(seconds=seconds)).isoformat(timespec="milliseconds").replace("+00:00", "Z")


def epoch(seconds):
    return int((T0 + timedelta(seconds=seconds)).timestamp())


USAGE = {"input_tokens": 90, "input_tokens_details": {"cached_tokens": 50}, "output_tokens": 10,
         "output_tokens_details": {"reasoning_tokens": 6}, "total_tokens": 100}


class Report(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.journal = Path(self.tmp.name) / "journal"
        self.journal.mkdir(mode=0o700)

    def write(self, attempt, kind, when, name=None, month=MONTH, **fields):
        folder = self.journal / month
        folder.mkdir(exist_ok=True)
        row = dict(schema=1, attempt_id=attempt, kind=kind, at=at(when), **fields)
        (folder / f"{attempt}.{name or kind}.json").write_text(json.dumps(row))

    def request(self, attempt, start=0, end=2, usage=USAGE, status="completed", rid=None, terminal=None, **tags):
        """One request as codex-call records it. end=None: no end record. status of the terminal follows `terminal`."""
        tags = {"requested_model": "m-1", "effort": "low", "requested_tier": "none", "account": "acc", **tags}
        self.write(attempt, "start", start, **tags)
        if end is None:
            return
        if terminal is not False:
            extra = {} if usage is None else {"usage": usage}
            self.write(attempt, "terminal", end, status=terminal or status, response_id=rid or "r-" + attempt,
                       model="m-1-real", **extra)
        self.write(attempt, "end", end, status=status, elapsed_ms=(end - start) * 1000, http_status=200)

    def limit(self, when, used, kind="header", limit="codex", minutes=300, reset=9000, account="acc", name=None):
        row = {"rate_limits": {"limit_id": limit, "primary": {"used_percent": used, "window_minutes": minutes,
                                                              "resets_at": epoch(reset)}}}
        if limit is None:
            del row["rate_limits"]["limit_id"]
        self.write(name or f"q{when}", kind, when, name=f"{kind}-{when}", poll_id=f"p{when}-{name}", account=account, **row)

    def run_bin(self, *args, ok=True, tz="UTC", journal=True):
        where = ["--journal", str(self.journal)] if journal else []
        p = subprocess.run([BIN, *where, *args], capture_output=True, text=True,
                           env={**os.environ, "TZ": tz, "HOME": self.tmp.name})
        self.assertEqual(p.returncode == 0, ok, p.stderr)
        self.err = p.stderr
        return p.stdout

    def rows(self, *args, **kw):
        return json.loads(self.run_bin("--format", "json", *args, **kw))


class Requests(Report):
    # spectra-scenario: usage / A request is one row with what the server reported / A completed request
    def test_completed(self):
        self.request("a", task="t1", seat="s1", issue="7", round="2", project="p")
        (r,) = self.rows()
        self.assertEqual([r[k] for k in ("input_tokens", "cached_input_tokens", "net_new_input_tokens", "output_tokens",
                                         "reasoning_output_tokens", "total_tokens")], [90, 50, 40, 10, 6, 100])
        self.assertEqual((r["coverage"], r["status"], r["elapsed_ms"], r["model"], r["requested_model"]),
                         ("complete", "completed", 2000, "m-1-real", "m-1"))
        self.assertEqual((r["task"], r["seat"], r["issue"], r["round"], r["project"]), ("t1", "s1", "7", "2", "p"))

    # spectra-scenario: usage / A missing count is unknown and never zero / Failed, cut off and still open requests
    def test_unknown_is_not_zero(self):
        self.request("limited", status="rate_limited", terminal=False)
        self.request("slow", status="timeout", terminal=False)
        self.request("cut", status="incomplete", usage={"input_tokens": 90})
        self.request("none", usage=None)
        self.request("open", end=None)
        rows = {r["attempt_id"]: r for r in self.rows()}
        for a, status in (("limited", "rate_limited"), ("slow", "timeout"), ("none", "completed"), ("open", "open")):
            self.assertEqual((rows[a]["status"], rows[a]["coverage"], rows[a]["total_tokens"]), (status, "unknown", None))
        self.assertEqual((rows["cut"]["coverage"], rows["cut"]["input_tokens"], rows["cut"]["total_tokens"],
                          rows["cut"]["net_new_input_tokens"]), ("partial", 90, None, None))
        (g,) = self.rows("--group", "account")
        self.assertEqual((g["requests"], g["unknown"], g["total_tokens"]), (5, 5, None))

    # spectra-scenario: usage / A field the recorder does not know keeps a row from being complete / A renamed field
    def test_unrecognized(self):
        self.request("a", usage={**USAGE, "unrecognized": {"audio_tokens": 3}})
        (r,) = self.rows()
        self.assertEqual((r["coverage"], r["total_tokens"], r["unrecognized"]), ("partial", 100, {"audio_tokens": 3}))

    # spectra-scenario: usage / Every attempt counts once / Two retries and a replayed response
    def test_retry_and_replay(self):
        self.request("a", status="transport_error", terminal=False, task="t")
        self.request("b", start=3, end=5, task="t")
        self.request("c", start=6, end=8, rid="same", task="t")
        self.request("d", start=9, end=11, rid="same")          # the response of c once more
        rows = self.rows()
        self.assertEqual([r["attempt_id"] for r in rows], ["a", "b", "c"])
        self.assertEqual([r["copies"] for r in rows], [1, 1, 2])
        self.assertIn("| copies |", self.run_bin())
        self.assertNotIn("copies", self.run_bin("--until", "2001-02-03", "--status", "transport_error"))
        (g,) = self.rows("--group", "task")
        self.assertEqual((g["task"], g["requests"], g["unknown"], g["total_tokens"]), ("t", 3, 1, 200))

    def test_replay_fills_in_labels_but_not_conflicting_counts(self):
        self.request("a", start=0, end=2, rid="same")
        self.request("b", start=1, end=3, rid="same", seat="s9", usage={**USAGE, "output_tokens": 11, "total_tokens": 101})
        (r,) = self.rows()
        self.assertEqual((r["attempt_id"], r["seat"], r["coverage"], r["total_tokens"]), ("a", "s9", "conflict", None))

    # spectra-scenario: usage / The speed of a request is told in one word / A fast request
    def test_speed(self):
        self.request("a", requested_tier="fast", wire_tier="priority")
        self.write("a", "terminal", 2, status="completed", response_id="r", usage=USAGE, effective_tier="priority")
        self.request("b", requested_tier="fast", wire_tier="priority", status="timeout", terminal=False)
        self.request("c")
        rows = {r["attempt_id"]: (r["speed"], r["speed_source"]) for r in self.rows()}
        self.assertEqual(rows, {"a": ("fast", "effective"), "b": ("fast", "requested"), "c": ("none", "requested")})
        self.assertEqual(len(self.rows("--speed", "fast")), 2)

    # spectra-scenario: usage / Requests can be selected, grouped and sorted / Six seats of one task
    def test_filters_groups_sort(self):
        for n in range(6):
            self.request(f"s{n}", start=n, end=10 - n, task="review", seat=f"seat{n}", effort="high" if n else "low")
        self.assertEqual([r["seat"] for r in self.rows("--sort=-elapsed_ms")], [f"seat{n}" for n in range(6)])
        self.assertEqual(len(self.rows("--effort", "high", "--task", "review")), 5)
        (g,) = self.rows("--group", "day,task")
        self.assertEqual((g["day"], g["requests"], g["total_tokens"], g["elapsed_ms"]), ("2001-02-03", 6, 600, 30000))
        self.assertEqual(self.rows("--task", "nothing"), [])
        for bad in (["--group", "secret"], ["--sort", "secret"], ["--status"], ["--since", "yesterday"], ["--nope"], ["--view", "x"]):
            self.run_bin(*bad, ok=False)
            self.assertTrue(self.err.startswith("usage: "), self.err)

    # spectra-scenario: usage / Days and times are those of the reader / Midnight in Taipei
    def test_local_day(self):
        self.request("a", start=12 * 3600, end=12 * 3600 + 1)          # 16:00 UTC = 00:00 the next day in Taipei
        self.assertEqual(self.rows("--group", "day")[0]["day"], "2001-02-03")
        (g,) = self.rows("--group", "day", tz="Asia/Taipei")
        self.assertEqual(g["day"], "2001-02-04")
        (r,) = self.rows(tz="Asia/Taipei")
        self.assertEqual(r["start"], "2001-02-04T00:00:00+08:00")
        self.assertEqual(len(self.rows("--since", "2001-02-04", tz="Asia/Taipei")), 1)
        self.assertEqual(len(self.rows("--since", "2001-02-04")), 0)
        self.assertEqual(len(self.rows("--until", "2001-02-03")), 1)

    # spectra-scenario: usage / What cannot be read is named and does not stop the report / A damaged file among good ones
    def test_damaged_files(self):
        self.request("a")
        (self.journal / MONTH / "x.start.json").write_text("{cut")
        (self.journal / MONTH / "y.start.json").write_text(json.dumps({"schema": 99, "kind": "start", "attempt_id": "y", "at": at(0)}))
        (self.journal / MONTH / ".left.tmp").write_text("{")
        os.symlink("/etc/hosts", self.journal / MONTH / "z.start.json")
        self.assertEqual(len(self.rows()), 1)
        for name in ("x.start.json", "y.start.json", "z.start.json"):
            self.assertIn(name, self.err)
        self.assertNotIn(".left.tmp", self.err)

    # spectra-scenario: usage / No journal is told apart from an empty result / First use and a mistyped folder
    def test_missing_journal(self):
        self.assertEqual(json.loads(self.run_bin("--format", "json", journal=False)), [])
        self.assertIn("nothing recorded yet", self.err)
        self.run_bin("--journal", self.tmp.name + "/typo", journal=False, ok=False)
        self.assertIn("no such folder", self.err)

    # spectra-scenario: usage / A report file is private and replaces nothing / A CSV file
    def test_output_file(self):
        self.request("a", task='comma,"quote"')
        out = Path(self.tmp.name) / "r.csv"
        self.run_bin("--format", "csv", "--output", str(out))
        self.assertEqual(stat.S_IMODE(out.stat().st_mode), 0o600)
        (r,) = csv.DictReader(io.StringIO(out.read_text()))
        self.assertEqual((r["task"], r["total_tokens"]), ('comma,"quote"', "100"))
        before = out.read_text()
        self.run_bin("--format", "csv", "--output", str(out), ok=False)
        self.assertEqual(out.read_text(), before)

    def test_table_is_safe_markdown(self):
        self.request("a", task="a|b\n<c>")
        out = self.run_bin()
        self.assertIn("a\\|b \\<c\\>", out)
        self.assertEqual(len([line for line in out.splitlines() if line.startswith("|")]), 3)


class Limits(Report):
    def states(self, *args):
        return [(r["state"], r["change"]) for r in self.rows("--view", "limits", *args)]

    # spectra-scenario: usage / A limit changes only between two comparable readings / A window that comes back
    def test_window_comes_back(self):
        for when, used, reset in ((0, 41, 9000), (300, 3, 9900), (600, 41, 9000), (900, 3, 9950), (1200, 5, 9950)):
            self.limit(when, used, reset=reset)
        self.assertEqual(self.states(), [("first", None), ("new window", None), ("new window", None), ("new window", None),
                                         ("observed", 2)])

    def test_falling_or_past_reset_is_not_a_change(self):
        for when, used in ((0, 40), (10, 30), (20, 31)):
            self.limit(when, used, reset=15 if when == 20 else 9000)
        self.assertEqual(self.states(), [("first", None), ("fell", None), ("past its reset", None)])

    # spectra-scenario: usage / A limit changes only between two comparable readings / Two answers at one moment
    def test_conflict(self):
        self.limit(0, 1)
        self.limit(10, 2, name="x")
        self.limit(10, 80, name="y", kind="stream")
        self.limit(20, 81)
        self.limit(30, 82)
        self.assertEqual(self.states(), [("first", None), ("conflict", None), ("conflict", None), ("first", None), ("observed", 1)])

    def test_series_are_separate(self):
        self.limit(0, 10)
        self.limit(1, 50, minutes=10080)
        self.limit(2, 60, limit="other")
        self.limit(3, 70, account="b")
        self.limit(4, 90, limit=None)
        self.limit(5, 12)
        self.assertEqual(self.states(), [("first", None)] * 4 + [("unnamed", None), ("observed", 2)])
        self.assertEqual(len(self.rows("--view", "limits", "--limit", "other")), 1)

    # spectra-scenario: usage / A change of a limit is never given to one request / Two requests in one interval
    def test_overlap(self):
        self.limit(0, 10)
        self.request("a", start=5, end=20)
        self.request("b", start=8, end=12)
        self.request("open", start=9, end=None)
        self.request("later", start=40, end=50)
        self.request("else", start=6, end=7, account="b")
        self.limit(30, 19)
        rows = self.rows("--view", "limits")
        self.assertEqual((rows[1]["change"], rows[1]["requests_in_interval"], rows[1]["open_requests"]), (9, 2, 1))
        self.assertNotIn("change", self.rows()[0])

    def test_change_survives_a_date_filter(self):
        self.limit(0, 10)
        self.limit(86400 - 4 * 3600 + 5, 14, reset=999999)
        self.limit(86400, 15, reset=999999)
        rows = self.rows("--view", "limits", "--since", "2001-02-04")
        self.assertEqual([(r["state"], r["change"]) for r in rows], [("new window", None), ("observed", 1)])

    def test_many(self):
        for n in range(1500):
            self.write(f"m{n}", "start", n, account="acc", requested_model="m")
            self.write(f"m{n}", "end", n + 3, status="completed", elapsed_ms=3000)
            self.limit(n, n / 100, name=f"m{n}")
        began = time.monotonic()
        self.assertEqual(len(self.rows("--view", "limits")), 1500)
        self.assertLess(time.monotonic() - began, 10)


class Events(Report):
    def events(self, *lines):
        path = Path(self.tmp.name) / "events.jsonl"
        path.write_text("".join(json.dumps(x) + "\n" for x in lines))
        return ["--events", str(path)]

    def note(self, when, last, total, thread="th", **extra):
        return {"at": at(when), "method": "thread/tokenUsage/updated",
                "params": {"threadId": thread, "turnId": "u", "tokenUsage": {"last": {"totalTokens": last}, "total": {"totalTokens": total}}}, **extra}

    # spectra-scenario: usage / A running total is a difference and not a request / A recount between two responses
    def test_recount(self):
        args = self.events(self.note(1, 700, 700), self.note(2, 30, 700), self.note(3, 710, 1410), self.note(4, 5, 90))
        rows = self.rows("--view", "threads", *args)
        self.assertEqual([(r["state"], r["increase"]) for r in rows], [("first", None), ("observed", 0), ("observed", 710), ("fell", None)])
        self.assertEqual(self.rows(*args), [])

    # spectra-scenario: usage / A running total is a difference and not a request / A forked session
    def test_rollout_of_a_fork(self):
        def count(when, total):
            return {"timestamp": at(when), "type": "event_msg", "payload": {"type": "token_count", "info": {"total_token_usage": {"total_tokens": total}},
                    "rate_limits": {"limit_id": "codex", "primary": {"used_percent": 60, "window_minutes": 300, "resets_at": epoch(9000)}}}}
        args = self.events({"timestamp": at(0), "type": "session_meta", "payload": {"id": "fork"}},
                           {"timestamp": at(0), "type": "session_meta", "payload": {"id": "parent"}}, count(1, 150), count(2, 550),
                           {"timestamp": at(3), "type": "response_item", "payload": {"type": "message", "text": "PRIVATE"}})
        rows = self.rows("--view", "threads", *args)
        self.assertEqual([(r["thread"], r["increase"]) for r in rows], [("fork", None), ("fork", 400)])
        # a session file repeats the last limits it knew: shown, never compared
        self.assertEqual([(r["state"], r["change"]) for r in self.rows("--view", "limits", *args)], [("repeated", None)] * 2)

    def test_active_read_joins_the_series(self):
        self.limit(0, 20)
        bucket = {"limitId": "codex", "primary": {"windowDurationMins": 300, "resetsAt": epoch(9000), "usedPercent": 23}}
        args = self.events({"at": at(60), "account": "acc", "method": "account/rateLimits/read",
                            "result": {"rateLimits": bucket, "rateLimitsByLimitId": {"codex": bucket}}})
        rows = self.rows("--view", "limits", *args)
        self.assertEqual([(r["source"], r["change"]) for r in rows], [("header", None), ("read", 3)])

    def test_bad_line(self):
        path = Path(self.tmp.name) / "events.jsonl"
        path.write_text(json.dumps(self.note(1, 1, 1)) + "\n{cut\n")
        self.assertEqual(len(self.rows("--view", "threads", "--events", str(path))), 1)
        self.assertIn("events.jsonl:2", self.err)
        self.run_bin("--events", str(path) + ".no", ok=False)


if __name__ == "__main__":
    unittest.main()
