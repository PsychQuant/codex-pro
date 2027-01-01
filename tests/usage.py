#!/usr/bin/env python3
"""Tests of the usage report (#72): plugins/codex-pro/skills/codex-usage/scripts/usage.swift.

Every number, time and identifier here is invented. Run through tests/usage.sh, which compiles the script once and
passes the program in USAGE_BIN. Nothing here calls Codex or reads the real journal: the one class that runs codex-call
runs a copy of the vendored snapshot that talks to a server on 127.0.0.1 and has its home in a temporary folder.
"""
import base64
import csv
import http.server
import io
import json
import os
import re
import resource
import stat
import subprocess
import tempfile
import threading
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
                                                              "resets_at": reset if reset > 10 ** 12 else epoch(reset)}}}
        if limit is None:
            del row["rate_limits"]["limit_id"]
        self.write(name or f"q{when}", kind, when, name=f"{kind}-{when}", poll_id=f"p{when}-{name}", account=account, **row)

    def run_bin(self, *args, ok=True, tz="UTC", journal=True):
        where = ["--journal", str(self.journal)] if journal else []
        p = subprocess.run([BIN, *where, *args], capture_output=True, text=True,
                           env={**os.environ, "TZ": tz, "CFFIXED_USER_HOME": self.tmp.name})   # Foundation does not look at HOME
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

    # spectra-scenario: usage / A missing count is unknown and never zero / A request without the details
    def test_every_sum_says_what_it_leaves_out(self):
        self.request("a", task="t")
        self.request("b", task="t", usage={"input_tokens": 90, "output_tokens": 10, "total_tokens": 100})
        (g,) = self.rows("--group", "task,task")
        self.assertEqual((g["input_tokens"], g["cached_input_tokens"], g["unknown"]), (180, 50, 0))
        self.assertEqual(g["left_out"], {"cached_input_tokens": 1, "net_new_input_tokens": 1, "reasoning_output_tokens": 1})
        self.assertIn("left\\_out", self.run_bin("--group", "task"))
        self.assertIsNone(self.rows("--group", "task", "--status", "completed", "--seat", "x") or None)

    # spectra-scenario: usage / A missing count is unknown and never zero / A lost worker that was found days later
    def test_lost_worker(self):
        self.write("a", "start", 0, account="acc", requested_model="m")
        self.write("a", "end", 3 * 86400, status="worker_lost")
        (r,) = self.rows()
        self.assertEqual((r["status"], r["end"], r["elapsed_ms"]), ("worker_lost", None, None))
        for when, used in ((10, 1), (20, 2), (3 * 86400, 3), (3 * 86400 + 5, 4)):
            self.limit(when, used, reset=9999999)
        self.assertEqual([(r["requests_in_interval"], r["open_requests"]) for r in self.rows("--view", "limits")][1:], [(0, 1), (0, 1), (0, 0)])
        self.write("killed", "start", 0, account="acc")          # never ended: it may have run on the first day, and not on the third
        self.assertEqual([r["open_requests"] for r in self.rows("--view", "limits")][1:], [2, 2, 0])

    def test_complete_needs_a_sound_total(self):
        bad = {"sum": {**USAGE, "total_tokens": 101}, "reasoning": {**USAGE, "output_tokens_details": {"reasoning_tokens": 11}},
               "cached": {**USAGE, "input_tokens_details": {"cached_tokens": 91}}}
        for name, usage in bad.items():
            self.request(name, usage=usage)
        self.request("cut", status="incomplete")
        self.request("huge", usage={**USAGE, "input_tokens": 2 ** 53, "total_tokens": 8 * 10 ** 18})
        rows = {r["attempt_id"]: r for r in self.rows()}
        self.assertEqual({r["coverage"] for r in rows.values()}, {"partial"})
        self.assertIsNone(rows["huge"]["total_tokens"])

    def test_clock_set_back(self):
        self.write("a", "start", 10, account="acc")
        self.write("a", "terminal", 5, status="completed", usage=USAGE)
        self.assertIsNone(self.rows()[0]["elapsed_ms"])

    def test_rejected_label_is_shown(self):
        self.request("a", rejected=["requested_model"])
        self.assertEqual(self.rows()[0]["rejected"], "requested_model")

    # spectra-scenario: usage / A field the recorder does not know keeps a row from being complete / A renamed field
    def test_unrecognized(self):
        self.request("a", usage={**USAGE, "unrecognized": {"audio_tokens": 3}})
        (r,) = self.rows()
        self.assertEqual((r["coverage"], r["total_tokens"], r["unrecognized"]), ("partial", 100, {"audio_tokens": 3}))
        self.request("b", start=9, usage={"unrecognized": {"new_total": 3}})          # every field was renamed
        self.assertEqual(self.rows()[1]["coverage"], "partial")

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
        self.assertEqual(g["attempts"], 4)
        self.assertIn("| attempts |", self.run_bin("--group", "task"))
        self.assertNotIn("attempts", self.run_bin("--group", "task", "--status", "transport_error"))

    def test_replay_keeps_an_unrecognized_field(self):
        self.request("a", start=0, end=2, rid="same", usage=None)
        self.request("b", start=1, end=3, rid="same", usage={**USAGE, "unrecognized": {"new": 1}})
        (r,) = self.rows()
        self.assertEqual((r["total_tokens"], r["coverage"], r["unrecognized"]), (100, "partial", {"new": 1}))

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
        self.assertEqual(rows, {"a": ("fast", "effective"), "b": ("fast", "requested"), "c": (None, None)})
        self.assertEqual(len(self.rows("--speed", "fast")), 2)
        self.request("d", requested_tier="Fast", status="timeout", terminal=False)
        self.assertEqual(len(self.rows("--speed", "fast")), 3)
        self.assertEqual(len(self.rows("--speed", "priority")), 3)

    # spectra-scenario: usage / The speed of a request is told in one word / A speed that was not given
    def test_requested_speed_is_kept(self):
        self.request("a", requested_tier="fast")
        self.write("a", "terminal", 2, status="completed", response_id="r", usage=USAGE, effective_tier="priority")
        table = self.run_bin()
        self.assertNotIn("speed\\_source", table)
        self.assertNotIn("requested\\_speed", table)
        self.request("b", start=5, requested_tier="ultrafast")
        self.write("b", "terminal", 7, status="completed", response_id="r2", usage=USAGE, effective_tier="default")
        (r,) = self.rows("--requested-speed", "ultrafast")
        self.assertEqual((r["speed"], r["speed_source"], r["requested_speed"]), ("default", "effective", "ultrafast"))
        self.assertIn("requested\\_speed", self.run_bin())
        self.request("c", start=9, requested_tier="fast", status="timeout", terminal=False)
        self.assertIn("speed\\_source", self.run_bin())
        groups = [(g["speed"], g["speed_source"], g["requested_speed"], g["requests"]) for g in self.rows("--group", "speed")]
        self.assertEqual(groups, [("fast", "effective", "fast", 1), ("default", "effective", "ultrafast", 1), ("fast", "requested", "fast", 1)])
        self.assertIn("ultrafast", self.run_bin("--group", "speed"))
        groups = [(g["model"], g["speed_source"], g["requests"]) for g in self.rows("--speed", "fast", "--group", "requested_model,model")]
        self.assertEqual(groups, [("m-1", "effective", 1), ("m-1", "requested", 1)])
        self.assertIn("| requested |", self.run_bin("--group", "speed_source"))

    # spectra-scenario: usage / Requests can be selected, grouped and sorted / Six seats of one task
    def test_filters_groups_sort(self):
        for n in range(6):
            self.request(f"s{n}", start=n, end=10 - n, task="review", seat=f"seat{n}", effort="high" if n else "low")
        self.assertEqual([r["seat"] for r in self.rows("--sort=-elapsed_ms")], [f"seat{n}" for n in range(6)])
        self.assertEqual(len(self.rows("--effort", "high", "--task", "review")), 5)
        (g,) = self.rows("--group", "day,task")
        self.assertEqual((g["day"], g["requests"], g["total_tokens"], g["elapsed_ms"]), ("2001-02-03", 6, 600, 30000))
        self.assertEqual(self.rows("--task", "nothing"), [])
        for bad in (["--group", "secret"], ["--sort", "secret"], ["--status"], ["--since", "yesterday"], ["--nope"], ["--view", "x"],
                    ["--since", "2001/02/03"], ["--since", "2001-2-3  "], ["--since", "2001-02-30"], ["--task", "a", "--task", "b"],
                    ["--limit", "codex"], ["--view", "limits", "--task", "a"], ["--view", "limits", "--group", "day"], ["--group", ""], ["--group", ","], ["--sort", ","]):
            self.run_bin(*bad, ok=False)
            self.assertTrue(self.err.startswith("usage: "), self.err)

    def test_unknown_sorts_last_either_way(self):
        self.request("none", usage=None)
        self.request("big", usage={**USAGE, "input_tokens": 190, "total_tokens": 200})
        self.request("small")
        for sort, want in (("total_tokens", ["small", "big", "none"]), ("-total_tokens", ["big", "small", "none"])):
            self.assertEqual([r["attempt_id"] for r in self.rows(f"--sort={sort}")], want)

    def test_a_day_without_midnight(self):
        for tz, day in (("America/Santiago", "2024-09-08"), ("Africa/Cairo", "2024-04-26")):
            self.assertEqual(self.rows("--since", day, tz=tz), [])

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
        (self.journal / MONTH / "big.start.json").write_text(json.dumps({"schema": 1, "pad": "x" * 1_000_000}))
        self.assertEqual(len(self.rows()), 1)
        for name in ("big.start.json", "x.start.json", "y.start.json", "z.start.json"):
            self.assertIn(name, self.err)
        self.assertNotIn(".left.tmp", self.err)

    # spectra-scenario: usage / What cannot be read is named and does not stop the report / A month without permission
    def test_unreadable_folder(self):
        self.request("a")
        march = self.journal / "2001-03"
        march.mkdir(mode=0o000)
        (self.journal / "old").mkdir()
        (self.journal / "old" / "x.start.json").write_text("{cut")
        self.assertEqual(len(self.rows()), 1)
        self.assertIn("2001-03", self.err)
        self.assertNotIn("old", self.err)
        march.rmdir()
        march.symlink_to(self.journal / MONTH)
        self.assertEqual(len(self.rows()), 1)
        self.assertIn("2001-03", self.err)
        march.unlink()
        self.journal.chmod(0o000)
        self.run_bin(ok=False)
        self.journal.chmod(0o700)
        self.assertIn("cannot read", self.err)
        self.run_bin("--journal", str(self.journal / MONTH), journal=False)
        self.assertIn("no month folder", self.err)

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
        self.run_bin("--output", "~/home.md")
        self.assertTrue((Path(self.tmp.name) / "home.md").is_file())

    def test_a_write_that_fails_leaves_no_half_report(self):
        self.request("a")
        out = Path(self.tmp.name) / "half"
        def small(): resource.setrlimit(resource.RLIMIT_FSIZE, (10, 10))
        p = subprocess.run([BIN, "--journal", str(self.journal), "--output", str(out)], capture_output=True, text=True, preexec_fn=small, restore_signals=False)
        self.assertEqual((p.returncode, out.exists()), (2, False), p.stderr)
        p = subprocess.run(["/bin/sh", "-c", 'exec "$0" --journal "$1" >&-', BIN, str(self.journal)], capture_output=True, text=True)
        self.assertEqual(p.returncode, 2)
        self.assertEqual(len(p.stderr.splitlines()), 1, p.stderr)

    def test_table_is_safe_markdown(self):
        self.request("a", task="a|b\n<c>")
        out = self.run_bin()
        self.assertIn("a\\|b \\<c\\>", out)
        self.assertEqual(len([line for line in out.splitlines() if line.startswith("|")]), 3)

    def test_hostile_text(self):
        self.request("a", task="=1+1", seat="a\u202eb\u009bc", issue="https://x.example")
        (r,) = csv.DictReader(io.StringIO(self.run_bin("--format", "csv")))
        self.assertEqual((r["task"], r["total_tokens"]), ("'=1+1", "100"))
        self.request("b", start=9, task="x\r\n=2+2", seat='q"\u0301,=3', issue="\r\n=4")
        out = Path(self.tmp.name) / "h.csv"
        self.run_bin("--format", "csv", "--output", str(out))
        with open(out, newline="", encoding="utf-8") as f:   # a pipe read as text would turn \\r\\n into \\n
            rows = list(csv.DictReader(f))
        self.assertEqual((len(rows), rows[1]["task"], rows[1]["seat"], rows[1]["issue"]), (2, "x\r\n=2+2", 'q"\u0301,=3', "'\r\n=4"))
        self.request("c", start=19, task="p|\u0301q")
        out = self.run_bin()
        self.assertIn("p\\|\u0301q", out)
        self.assertIn("a b c", out)
        self.request("d", start=29, task="＝1", seat="\x1b[2Jz")
        raw = self.run_bin("--format", "csv")
        self.assertIn("\"'＝1\"", raw)
        self.assertNotIn("\x1b", raw)
        self.request("e", start=39, usage={**USAGE, "unrecognized": {"a\u202eb": 1}})
        self.assertNotIn("\u202e", self.run_bin("--format", "csv"))
        self.assertNotIn("\\u001b", self.run_bin("--format", "json"))
        self.run_bin("--\x1b[2J", ok=False)
        self.assertNotIn("\x1b", self.err)
        self.assertNotIn("https://", out)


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

    # spectra-scenario: usage / A limit changes only between two comparable readings / A reading that falls and comes back
    def test_way_back_up_is_not_use(self):
        for when, used in ((0, 48), (10, 30), (20, 48), (30, 50)):
            self.limit(when, used)
        self.assertEqual(self.states(), [("first", None), ("fell", None), ("observed", 0), ("observed", 2)])

    def test_the_highest_reading_survives_a_gap_and_another_window(self):
        self.limit(0, 48)
        self.limit(5, 3, reset=9900)
        self.limit(10, 30)
        self.limit(20, 48)
        self.limit(25, None)
        self.limit(30, 20)
        self.limit(40, 49)
        self.assertEqual(self.states(), [("first", None), ("new window", None), ("new window", None), ("observed", 0), ("incomplete", None), ("first", None), ("observed", 1)])

    def test_impossible_numbers(self):
        self.limit(0, 1)
        self.limit(1, 1e303)
        self.limit(2, 5, reset=9 * 10 ** 15)
        rows = self.rows("--view", "limits")
        self.assertEqual([(r["used_percent"], r["resets_at"] is None) for r in rows], [(1, False), (None, False), (5, True)])

    # spectra-scenario: usage / A limit changes only between two comparable readings / Two answers at one moment
    def test_conflict(self):
        self.limit(0, 1)
        self.limit(10, 2, name="x")
        self.limit(10, 80, name="y", kind="stream")
        self.limit(20, 81)
        self.limit(30, 82)
        self.assertEqual(self.states(), [("first", None), ("conflict", None), ("conflict", None), ("first", None), ("observed", 1)])

    def test_conflict_in_the_reset_alone(self):
        self.limit(0, 5, name="x")
        self.limit(0, 5, name="y", reset=9900)
        self.assertEqual(self.states(), [("conflict", None)] * 2)

    def test_a_gap_starts_again(self):
        self.limit(0, 1)
        self.limit(1, None)
        self.limit(2, 3)
        self.limit(3, 3, reset=3)
        self.limit(4, 4)
        self.assertEqual(self.states(), [("first", None), ("incomplete", None), ("first", None), ("past its reset", None), ("first", None)])

    def test_without_account_or_window_nothing_is_compared(self):
        for when in (0, 1):
            self.limit(when, when, account=None)
            self.limit(when, when, minutes=None, name=f"w{when}")
        self.assertEqual(self.states(), [("incomplete", None)] * 4)

    def test_borders_of_an_interval(self):
        self.request("before", start=0, end=10)
        self.request("after", start=20, end=30)
        self.request("inside", start=10, end=20)
        self.request("opens", start=20, end=None)
        self.request("whole", start=5, end=25)
        self.write("back", "start", 50, account="acc")
        self.write("back", "end", 5, status="completed", elapsed_ms=1)
        self.request("once", start=11, end=12, rid="r-inside")
        self.limit(10, 1)
        self.limit(20, 2)
        row = self.rows("--view", "limits")[1]
        self.assertEqual((row["requests_in_interval"], row["open_requests"]), (2, 0))
        self.write("point", "start", 20, account="acc")
        self.write("point", "end", 20, status="completed", elapsed_ms=0)
        self.limit(20, 2, name="same")
        self.assertGreaterEqual(min(r["requests_in_interval"] or 0 for r in self.rows("--view", "limits")), 0)

    def test_series_are_separate(self):
        self.limit(0, 10)
        self.limit(1, 50, minutes=10080)
        self.limit(2, 60, limit="other")
        self.limit(3, 70, account="b")
        self.limit(4, 90, limit=None)
        self.limit(5, 12)
        self.assertEqual(self.states(), [("first", None)] * 4 + [("unnamed", None), ("observed", 2)])
        self.assertEqual(len(self.rows("--view", "limits", "--limit", "other")), 1)
        self.limit(6, 1, limit="codex-x")
        self.assertEqual(len(self.rows("--view", "limits", "--limit", "codex-x")), 1)
        self.assertIn("| account |", self.run_bin("--view", "limits"))
        self.assertNotIn("account", self.run_bin("--view", "limits", "--account", "b"))

    def test_grouped_accounts_are_named(self):
        self.request("a", account="acct-1")
        self.assertIn("| acct-1 |", self.run_bin("--group", "account"))
        self.assertNotIn("acct-1", self.run_bin())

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
        self.limit(1, 20, account=None)
        self.assertEqual([r["state"] for r in self.rows("--view", "limits", *args)], ["incomplete", "repeated", "repeated"])
        self.assertEqual(self.rows("--view", "threads", *self.events(count(1, 150))), [])
        self.assertIn("session_meta", self.err)

    def test_active_read_joins_the_series(self):
        self.limit(0, 20)
        bucket = {"limitId": "codex", "primary": {"windowDurationMins": 300, "resetsAt": epoch(9000), "usedPercent": 23}}
        args = self.events({"at": at(60), "account": "acc", "method": "account/rateLimits/read",
                            "result": {"rateLimits": bucket, "rateLimitsByLimitId": {"codex": bucket}}})
        rows = self.rows("--view", "limits", *args)
        self.assertEqual([(r["source"], r["change"]) for r in rows], [("header", None), ("read", 3)])

    def test_bad_line(self):
        path = Path(self.tmp.name) / "events.jsonl"
        path.write_text(json.dumps(self.note(1, 1, 1)) + "\r\n{cut\n\r\n")
        self.assertEqual(len(self.rows("--view", "threads", "--events", str(path))), 1)
        self.assertIn("events.jsonl:2", self.err)
        self.assertNotIn("events.jsonl:3", self.err)
        self.run_bin("--events", str(path) + ".no", ok=False)
        self.run_bin(*self.events({"method": "other/thing"}))
        self.assertNotIn("not read", self.err)
        self.run_bin(*self.events({"id": 1, "result": {"rateLimits": {"limitId": "codex"}}}))   # the answer as the server prints it
        self.assertIn("not read", self.err)


def event(**fields):
    return b"data: " + json.dumps(fields).encode() + b"\n\n"


class Backend(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_POST(self):
        mode = json.loads(self.rfile.read(int(self.headers["content-length"])))["input"][0]["content"][0]["text"]
        self.send_response(429 if mode == "429" else 200)
        reset = str(int(time.time()) + 9000)
        for key, value in (("Content-Type", "text/event-stream"), ("x-codex-primary-used-percent", mode if mode.isdigit() and mode != "429" else "12"),
                           ("x-codex-primary-window-minutes", "300"), ("x-codex-primary-reset-at", getattr(self.server, "reset", reset))):
            self.send_header(key, value)
        self.end_headers()
        usage = {"renamed": {"input_tokens": 5, "new_count": 7}, "cut": {"input_tokens": 5}}.get(mode, USAGE)
        if mode == "broken":      # the connection ends in the middle
            self.wfile.write(event(type="response.created", response={"id": "resp_broken"}) + event(type="response.output_text.delta", delta="he"))
            return
        if mode == "cut":
            self.wfile.write(event(type="response.output_text.delta", delta="he")
                             + event(type="response.incomplete", response={"id": "resp_cut", "status": "incomplete", "usage": usage}))
            return
        if mode.startswith("wait"):
            time.sleep(0.5)
        self.wfile.write(b'{"error":"x"}' if mode == "429" else event(type="response.created", response={"id": "resp_" + mode})
                         + event(type="response.output_text.delta", delta="hello")
                         + event(type="response.completed", response={"id": "resp_" + mode, "model": "m-1-real", "service_tier": "priority", "usage": usage}))


class Written(Report):
    """What the vendored codex-call writes is what the report reads."""

    @classmethod
    def setUpClass(cls):
        cls.work = tempfile.TemporaryDirectory()
        cls.addClassCleanup(cls.work.cleanup)
        cls.server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Backend)
        cls.server.reset = str(int(time.time()) + 9000)
        threading.Thread(target=cls.server.serve_forever, daemon=True).start()
        cls.addClassCleanup(cls.server.shutdown)
        text = (Path(__file__).resolve().parent.parent / "plugins/codex-pro/runtime/codex-call").read_text().split("\n", 1)[1]
        here = f"http://127.0.0.1:{cls.server.server_address[1]}/"
        for old, new in (("FileManager.default.homeDirectoryForCurrentUser", 'URL(fileURLWithPath: String(cString: getenv("TEST_HOME")))'),
                         ('ProcessInfo.processInfo.environment["HOME"] ?? NSHomeDirectory()', 'String(cString: getenv("TEST_HOME"))'),
                         ("https://chatgpt.com/backend-api/codex/responses", here), ("https://auth.openai.com/oauth/token", here)):
            if text.count(old) != 1:
                raise AssertionError(f"{old} is not in the snapshot once")
            text = text.replace(old, new)
        if "https://" in text:
            raise AssertionError("the copy could still reach a server outside this computer")
        (Path(cls.work.name) / "main.swift").write_text(text)
        cls.writer = cls.work.name + "/codex-call"
        subprocess.run(["/usr/bin/swiftc", "-swift-version", "5", "-o", cls.writer, cls.work.name + "/main.swift"], check=True, capture_output=True)

    def setUp(self):
        super().setUp()
        claims = base64.urlsafe_b64encode(json.dumps({"exp": int(time.time()) + 10 ** 7}).encode()).decode().rstrip("=")
        (Path(self.tmp.name) / ".codex").mkdir()
        auth = Path(self.tmp.name) / ".codex" / "auth.json"
        auth.write_text(json.dumps({"tokens": {"access_token": f"x.{claims}.x", "refresh_token": "r", "account_id": "PRIVATE"}}))
        auth.chmod(0o600)
        self.journal = Path(self.tmp.name) / ".codex-call-usage"

    # spectra-scenario: usage / A producer labels its request / A folder whose name looks like a credential
    def test_the_label_of_every_folder_is_accepted(self):
        skill = (Path(__file__).resolve().parent.parent / "plugins/codex-pro/skills/codex-review/SKILL.md").read_text()
        lines = [line for line in skill.splitlines() if "CODEX_PROJECT=" in line or "CODEX_FOLDER=" in line]
        self.assertEqual(len(lines), 3)
        source = (Path(__file__).resolve().parent.parent / "plugins/codex-pro/skills/codex-visual-xval/scripts/xval.py").read_text(encoding="utf-8")
        function = re.search(r"^def project_label\(\).*?(?=^def )", source, re.M | re.S).group(0)
        code = "import hashlib, os, re, subprocess\n" + function + "\nprint(project_label())"   # the function alone: xval.py as a whole needs Python 3.10, this layer runs on the 3.9 of macOS
        seen = []
        for name in ("plain", "sk-learn-demo", "rt_analysis", "AKIAry", "0123456789abcdef0123456789abcdef", "-dash", ".dot", "a b", "資料夾", "論文集", "n" * 120):
            folder = Path(self.tmp.name) / name
            folder.mkdir()
            for shell in ("/bin/bash", "/bin/zsh"):
                label = subprocess.run([shell, "-c", "\n".join(lines) + '\nprintf %s "$CODEX_PROJECT"'], cwd=folder, capture_output=True, text=True, check=True).stdout
                seen.append(label)
            xval = subprocess.run(["python3", "-B", "-c", code], cwd=folder, capture_output=True, text=True, check=True).stdout.strip()
            self.assertEqual({seen[-1], seen[-2]}, {xval})
            gone = subprocess.run(["/bin/sh", "-c", f"cd {str(folder)!r} && rmdir {str(folder)!r} && exec python3 -B -c \"$0\"", code], capture_output=True, text=True)
            self.assertIn("repo:", gone.stdout, gone.stderr)
            self.assertEqual(self.call(f"m{len(seen)}", "--usage-project", xval), 0, name)
        self.assertEqual(len(set(seen)), 11)
        self.assertEqual({r["project"] for r in self.rows()}, set(seen))
        self.assertIn("repo:plain", seen)

    def call(self, mode, *args):
        return subprocess.run([self.writer, "--model", "m-1", "--effort", "low", "--service-tier", "fast", *args, "--output", self.tmp.name + "/o.md", mode],
                              capture_output=True, text=True, env={**os.environ, "TEST_HOME": self.tmp.name}).returncode

    # spectra-scenario: usage / Every record of the vendored codex-call is read / Four requests
    def test_what_codex_call_writes_is_read(self):
        labels = ["--usage-task", "review", "--usage-call-id", "review-1", "--usage-issue", "7", "--usage-round", "2", "--usage-seat", "s1"]
        self.assertEqual([self.call("10", *labels), self.call("renamed"), self.call("429"), self.call("14")], [0, 0, 1, 0])
        rows = self.rows()
        self.assertEqual(self.err, "")
        self.assertEqual([(r["status"], r["coverage"], r["total_tokens"]) for r in rows],
                         [("completed", "complete", 100), ("completed", "partial", None), ("rate_limited", "unknown", None), ("completed", "complete", 100)])
        first = rows[0]
        self.assertEqual([first[k] for k in ("task", "call_id", "issue", "round", "seat", "model", "requested_model", "effort", "speed", "speed_source", "response_id")],
                         ["review", "review-1", "7", "2", "s1", "m-1-real", "m-1", "low", "fast", "effective", "resp_10"])
        self.assertEqual(rows[1]["unrecognized"], {"new_count": 7})
        self.assertNotIn("PRIVATE", self.run_bin("--format", "json"))
        limits = self.rows("--view", "limits")
        self.assertEqual([(r["used_percent"], r["state"]) for r in limits], [(10, "first"), (12, "observed"), (12, "observed"), (14, "observed")])
        self.assertEqual([r["change"] for r in limits], [None, 2, 0, 2])

    # spectra-scenario: usage / Recording never costs the caller the reply / Six seats in two projects
    def test_six_requests_at_once_from_two_projects(self):
        env = {**os.environ, "TEST_HOME": self.tmp.name}
        running = [subprocess.Popen([self.writer, "--model", "m-1", "--effort", "low", "--usage-task", "review", "--usage-seat", f"s{n}", "--usage-project",
                                     f"p{n % 2}", "--output", f"{self.tmp.name}/o{n}.md", f"wait{n}"], env=env, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
                   for n in range(6)]
        self.assertEqual([(p.communicate(), p.returncode)[1] for p in running], [0] * 6)
        rows = self.rows()
        self.assertEqual(sorted((r["seat"], r["coverage"], r["total_tokens"]) for r in rows), [(f"s{n}", "complete", 100) for n in range(6)])
        self.assertEqual([(g["project"], g["requests"], g["total_tokens"]) for g in self.rows("--group", "project", "--sort", "project")], [("p0", 3, 300), ("p1", 3, 300)])
        for path in self.journal.rglob("*"):
            self.assertEqual(stat.S_IMODE(path.stat().st_mode), 0o700 if path.is_dir() else 0o600)
            if path.is_file():
                text = path.read_text()
                for private in ("wait", "hello", "PRIVATE", "x."):      # the prompt, the reply, the account, the token
                    self.assertNotIn(private, text.replace("resp_wait", ""))
        self.assertEqual(Path(self.tmp.name, "o0.md").read_text().strip(), "hello")

    # spectra-scenario: usage / Recording never costs the caller the reply / A journal that cannot be written
    def test_journal_that_cannot_be_written(self):
        self.journal.write_text("a file is in the way")
        self.assertEqual(self.call("10"), 0)
        self.assertEqual(Path(self.tmp.name, "o.md").read_text().strip(), "hello")

    def test_replies_that_do_not_finish(self):
        self.call("broken"); self.call("cut")
        broken, cut = self.rows()
        self.assertEqual((broken["status"], broken["coverage"], broken["response_id"]), ("missing_terminal", "unknown", "resp_broken"))
        self.assertEqual((cut["status"], cut["coverage"], cut["input_tokens"], cut["total_tokens"]), ("incomplete", "partial", 5, None))


if __name__ == "__main__":
    unittest.main()
