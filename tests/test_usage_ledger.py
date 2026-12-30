"""Offline regressions from PsychQuant/codex-pro#72. All writes in temp dirs."""
import csv
import io
import json
import shutil
import sqlite3
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
FIX = HERE / "usage-fixtures"
sys.path.insert(0, str(HERE.parent / "tools"))
import usage_ledger as ledger


def fixture(name):
    return [json.loads(x) for x in (FIX / (name + ".jsonl")).read_text().splitlines()]


def clock(n):
    return f"2000-01-01T00:00:{n:02d}Z"


def start(i, **kwargs):
    return dict(kind="start", attempt_id=str(i), at=clock(0), account="mock", **kwargs)


def terminal(i, **kwargs):
    return dict(kind="terminal", attempt_id=str(i), at=clock(3), status="completed", **kwargs)


def meter(n, used, reset=946702800, **kwargs):
    return dict(at=clock(n), kind="read", account="mock", poll_id="p"+str(n),
                rate_limits=dict(limit_id="codex", primary=dict(window_minutes=300,
                                 resets_at=reset, used_percent=used)), **kwargs)


class Ledger(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.path = self.root / "ledger.db"
        self.db = ledger.connect(self.path)
        self.addCleanup(self.db.close)
        self.cli = [sys.executable, ledger.__file__, "--db", str(self.path)]

    def add(self, rows):
        ledger.ingest(self.db, ((e, None) for e in rows))

    def rows(self, k="provider"):
        return ledger.report(self.db, k)

    def test_71367(self):
        events = fixture("71367")
        self.add(events*2)
        r = self.rows("counter")
        self.assertEqual([a["observed_delta"] for a in r], [255375, 0, 255376])
        self.assertEqual(sum(a["observed_delta"] for a in r), 510751)
        self.assertEqual(sum(a["last"]["total_tokens"] for a in r), 530185)
        self.assertEqual(sum(a["total"]["total_tokens"] for a in r), 1021501)
        self.assertEqual(self.rows(), [])
        self.add([terminal(i, response_id=str(i), usage={"total_tokens": n})
                  for i, n in enumerate([255375, 255376])])
        self.assertEqual(sum(a["total_tokens"] for a in self.rows()), 510751)

    def test_resume_unknown_and_decrease(self):
        events = fixture("71367")
        events[0]["baseline"] = 500
        for i, e in enumerate(events):
            e["params"]["tokenUsage"]["total"]["totalTokens"] = 600
            e["reconnect"] = str(i)
        self.add(events)
        self.assertEqual([a["observed_delta"] for a in self.rows("counter")], [100, 0, 0])
        self.assertFalse(self.rows())
        events[0].pop("baseline")
        for i, e in enumerate(events):
            e["epoch"] = "next"
            e["params"]["tokenUsage"]["total"]["totalTokens"] = [200, 30, 35][i]
        self.add(events)
        self.assertEqual([r["observed_delta"] for r in self.rows("counter")
                          if r["epoch"] == "next"], [None, None, 5])

    def test_71487(self):
        self.add(fixture("71487")[::-1])
        r = self.rows("meter")
        self.assertEqual([v["remaining"] for v in r], [48, 100, 48, 100, 99])
        self.assertEqual([v["state"] for v in r], ["unknown"]+["discontinuity"]*3+["observed"])
        self.assertEqual([v["observed_pp"] for v in r], [None]*4+[1])

    def test_simultaneous_poll_conflict_is_independent_of_import_order(self):
        events = fixture("simultaneous")
        self.add(events[:2])
        self.assertEqual(self.rows("meter")[-1]["observed_pp"], 1)
        # A late poll can invalidate a previously comparable interval.
        self.add(events[2:])
        self.add([dict(e, account="reverse") for e in reversed(events)])
        for account in ("mock", "reverse"):
            rows = [r for r in self.rows("meter") if r["account"] == account]
            self.assertEqual([r["observed_pp"] for r in rows], [None]*4 + [1])
            self.assertEqual([r["state"] for r in rows],
                             ["unknown", "discontinuity", "discontinuity", "unknown", "observed"])
        self.assertEqual(len(self.rows("raw")), 10)
        self.assertFalse(any(r["conflict"] for r in self.rows("raw")))

    def test_reused_meter_cannot_poison_a_simultaneous_fresh_read(self):
        events = fixture("simultaneous")
        events[2].update(kind="rollout", reused=True, event_id="r")
        self.add(events)
        self.assertEqual([r["observed_pp"] for r in self.rows("meter")], [None, 1, None, 89, 1])

    def test_identical_poll_reimport_from_another_capture(self):
        # A real poll ID takes precedence over the file name and line number.
        event = meter(1, 3)
        ledger.ingest(self.db, [(event, "file-a:1"), (event, "file-b:9")])
        self.add([meter(2, 3)])
        self.assertEqual([r["observed_pp"] for r in self.rows("meter")], [None, 0])

    def test_counter_simultaneous_conflict_invalidates_next_baseline(self):
        first, second, third = fixture("71367")
        self.add([first, second, dict(third, at=clock(2), event_id="other"), third])
        self.assertEqual([r["observed_delta"] for r in self.rows("counter")], [255375, None, None, None])

    def test_repeated_baseline_is_not_a_new_interval(self):
        events = fixture("71367")
        for e, total in zip(events, (100, 200, 200)):
            e["baseline"] = 0
            e["params"]["tokenUsage"]["total"]["totalTokens"] = total
        self.add(events[::-1])
        self.assertEqual([r["observed_delta"] for r in self.rows("counter")], [100, 100, 0])
        self.assertEqual([r["baseline"] for r in self.rows("raw")], [0, 0, 0])
        self.assertFalse(self.rows())

    def test_counter_cannot_bridge_epoch_or_source_changes(self):
        first, second, third = fixture("71367")
        self.add([first, dict(second, epoch="new"), third])
        self.assertEqual([r["observed_delta"] for r in self.rows("counter")], [255375, None, None])
        self.add([dict(first, account="other"),
                  dict(kind="rollout", at=clock(2), event_id="r", account="other",
                       thread_id="mock-thread", epoch="mock", info={"total_token_usage": {"total_tokens": 50}}),
                  dict(third, account="other")])
        self.assertEqual([r["observed_delta"] for r in self.rows("counter")
                          if r["account"] == "other"], [255375, None, None])

    def test_71513(self):
        self.add(fixture("71513")*2)
        a, b = self.rows()
        self.assertEqual((a["net_new_input_tokens"], a["output_tokens"]), (166, 86))
        self.assertEqual((b["input_tokens"], b["output_tokens"]), (100, 10))
        self.assertIsNone(b["net_new_input_tokens"])
        self.assertIsNone(a["total_tokens"])
        r = self.rows("meter")
        self.assertEqual([x["observed_pp"] for x in r], [None, None, 77, 12, None, None, 0, 0])
        self.assertEqual([x["freshness"] for x in r], ["fresh"]*4+["reused"]*2+["fresh"]*2)
        self.assertEqual(r[6]["since"], r[2]["arrival_at"])
        self.assertIsNone(r[4]["arrival_at"])
        self.assertTrue(all(v["effective_at"] is None for v in r))
        self.assertTrue(all("observed_pp" not in x for x in [a,b]))
        self.assertNotIn(b"QUOTA_ALIAS", self.path.read_bytes())

    def test_rollout_only(self):
        event = fixture("71513")[-2]
        for k in ["reused", "event_id", "account", "thread_id"]:
            event.pop(k)
        f = self.root/"input"
        f.write_text('\n'.join(json.dumps(x) for x in [
            dict(type="session_meta", payload={"id":"session1"}), dict(type="message", text="PRIVATE"),
            event]))
        for _ in range(2):
            subprocess.check_call(self.cli+["import","--jsonl",str(f),"--capture","file1","--rollout"])
        self.assertFalse(self.rows())
        self.assertEqual(self.rows("counter")[0]["thread"], "session1")
        r = self.rows("meter")
        self.assertEqual([v["freshness"] for v in r], ["unknown"]*2)
        self.assertIsNone(r[0]["arrival_at"])
        self.assertIsNone(r[0]["poll_id"])

    def test_rollout_trace_id_is_not_a_receipt_or_fresh_read(self):
        event = fixture("71513")[-2]
        event.pop("reused")
        event["payload"].update(response_id="R2", text="PRIVATE")
        self.add([event])
        self.assertEqual(self.rows(), [])
        counter, = self.rows("counter")
        self.assertEqual(counter["response_id"], "R2")
        for row in self.rows("meter"):
            self.assertEqual((row["response_id"], row["freshness"]), ("R2", "unknown"))
            self.assertIsNone(row["arrival_at"])
            self.assertIsNone(row["observed_pp"])
        self.assertNotIn(b"PRIVATE", self.path.read_bytes())

    def test_boundary_gap_reverse_overage(self):
        self.add([meter(0,98), meter(1,0,confirmed_refill=True), meter(2,3,gap=True),
                  meter(3,1),meter(4,107),meter(5,110,None),meter(6,111)])
        r = self.rows("meter")
        self.assertEqual([x["observed_pp"] for x in r], [None,None,3,None,106,None,None])
        self.assertEqual(r[1]["state"],"confirmed_boundary")
        self.assertEqual(r[2]["coverage"],"gap")
        self.assertEqual(r[3]["state"],"discontinuity")
        self.assertEqual(r[4]["remaining"],-7)

    def test_account_scoping_and_alias_conflict(self):
        first = fixture("71513")[0]
        first["result"]["rateLimits"]["primary"]["usedPercent"] = 90
        self.add([first, meter(2,92), dict(meter(3,99),account="other")])
        r = self.rows("meter")
        self.assertEqual(sum(x["conflict"] for x in r),2)
        self.assertTrue(all(x["observed_pp"] is None for x in r))

    def test_sse_replay_equal_counts_distinct_ids(self):
        stream = (FIX/"terminal.sse").read_text()
        self.add([start("first",requested_model="before",requested_tier="fast",
                        wire_tier="priority",prompt="PRIVATE_PROMPT",credential="PRIVATE",cookie="PRIVATE")])
        for aid, rid in [("first","resp_1"),("replay","resp_1"),("second","resp_2")]:
            self.add(ledger.sse(stream.replace("resp_1",rid).splitlines(),aid,clock(3)))
        self.assertEqual(len(self.rows()),2)
        r = self.rows()[0]
        self.assertEqual((r["coverage"],r["returned_model"],r["effective_tier"]),("complete","returned","priority"))
        self.assertEqual([r[k] for k in ledger.TOKEN_KEYS], [90,50,10,6,100,5])
        self.assertEqual(r["net_new_input_tokens"],40)
        self.assertEqual(sum(x["total_tokens"] for x in self.rows()),200)
        self.assertNotIn(b"PRIVATE",self.path.read_bytes())
        self.assertEqual(self.path.stat().st_mode & 0o777,0o600)

    def test_failure_missing_partial_and_open(self):
        statuses = ["aborted","timeout","rate_limited","transport_error","cancelled","missing_terminal"]
        for s in statuses:
            self.add([start(s),dict(kind="end",status=s,attempt_id=s,at=clock(1))])
        self.add([start("open"),terminal("empty")])
        self.add(ledger.sse(['data: {"type":"response.incomplete","response":{"usage":{"input_tokens":0}}}'],
                            "partial",clock(1)))
        r = {a["attempt_id"]:a for a in self.rows()}
        for k in statuses+["empty","open"]:
            self.assertIsNone(r[k]["total_tokens"])
            self.assertEqual(r[k]["coverage"],"unknown")
        self.assertEqual([r[k]["status"] for k in statuses],statuses)
        self.assertEqual(r["open"]["status"],"open_unknown")
        self.assertEqual(r["partial"]["coverage"],"partial")
        self.assertEqual(r["partial"]["input_tokens"],0)
        self.assertIsNone(r["partial"]["output_tokens"])
        self.assertIsNone(list(ledger.groups(self.rows(),["task"]))[0]["observed_tokens"])

    def test_interrupted_sse_and_created_id_replay(self):
        created = ['data: {"type":"response.created","response":{"id":"R"}}', ""]
        self.add(ledger.sse(created + ['data: {"type":"response.output_text.delta","delta":"PRIVATE"}'],
                            "lost", clock(1)))
        interrupted, = self.rows()
        self.assertEqual((interrupted["response_id"], interrupted["status"]), ("R", "missing_terminal"))
        self.assertIsNone(interrupted["terminal_at"])
        self.assertIsNone(interrupted["finish"])
        self.assertIsNone(interrupted["total_tokens"])
        self.assertNotIn(b"PRIVATE", self.path.read_bytes())
        stream = created + ['data: {"type":"response.completed","response":{"usage":{"total_tokens":100}}}']
        self.add(ledger.sse(stream, "a", clock(2)))
        self.add(ledger.sse(stream, "b", clock(3)))
        receipt, = self.rows()
        self.assertEqual((receipt["response_id"], receipt["status"], receipt["total_tokens"]),
                         ("R", "completed", 100))

    def test_truncated_capture_does_not_overwrite_real_outcome(self):
        partial = ['event: response.created', 'data: {"response":{"id":"R"}}', ""]
        self.add([start("a", task="original")])
        self.add(ledger.sse(partial, "a", clock(1)))
        self.add(ledger.sse(partial + ['event: response.completed',
                                      'data: {"response":{"usage":{"total_tokens":12}}}'], "a", clock(3)))
        self.add([dict(kind="end", attempt_id="a", at=clock(4), status="completed")])
        row, = self.rows()
        self.assertEqual((row["task"], row["response_id"], row["status"], row["total_tokens"],
                          row["elapsed_ms"]), ("original", "R", "completed", 12, 4000))

    def test_sse_cannot_mix_response_ids(self):
        with self.assertRaisesRegex(ValueError, "conflicting"):
            self.add(ledger.sse(['data: {"type":"response.created","response":{"id":"R"}}', "",
                                 'data: {"type":"response.completed","response":{"id":"S"}}'], "a", clock(1)))
        self.assertEqual(self.rows("raw"), [])

    def test_incompatible_partial_and_terminal_imports_are_atomic(self):
        partial = ['data: {"type":"response.created","response":{"id":"R"},"request_id":"req1"}']
        self.add(ledger.sse(partial, "a", clock(1)))
        with self.assertRaisesRegex(ValueError, "conflicting response IDs"):
            self.add([start("other"), terminal("a", response_id="S")])
        row, = self.rows()
        self.assertEqual((row["status"], row["request_id"]), ("missing_terminal", "req1"))
        self.add([terminal("a", response_id="R")])
        row, = self.rows()
        self.assertEqual((row["status"], row["request_id"]), ("completed", "req1"))

    def test_end_response_id_survives_timeout_and_deduplicates_replay(self):
        self.add([start("lost"), dict(kind="end", attempt_id="lost", at=clock(2),
                                      status="timeout", response_id="R")])
        row, = self.rows()
        self.assertEqual((row["status"], row["response_id"], row["total_tokens"]), ("timeout", "R", None))
        self.add([terminal("replay", response_id="R", usage={"total_tokens":100})])
        row, = self.rows()
        self.assertEqual((row["status"], row["total_tokens"]), ("completed", 100))
        self.assertEqual(len(self.rows("raw")), 3)

    def test_end_cannot_attach_a_different_response_to_the_same_attempt(self):
        end = dict(kind="end", attempt_id="a", at=clock(4), status="completed", response_id="R")
        for other in (terminal("a", response_id="S"),
                      dict(kind="sse_eof", attempt_id="a", at=clock(1), status="missing_terminal", response_id="S")):
            for pair in ([end, other], [other, end]):
                with self.assertRaisesRegex(ValueError, "conflicting response IDs"):
                    self.add(pair)
                self.assertEqual(self.rows("raw"), [])

    def test_replay_can_supply_missing_usage_but_not_conflicting_totals(self):
        self.add([start("original", task="parent"), terminal("original", response_id="R"),
                  dict(terminal("copy", response_id="R", usage={"total_tokens":100}), at=clock(4))])
        row, = self.rows()
        self.assertEqual((row["task"], row["total_tokens"]), ("parent", 100))
        self.add([dict(terminal("different", response_id="R", usage={"total_tokens":120}), at=clock(5))])
        row, = self.rows()
        self.assertTrue(row["replay_conflict"])
        self.assertIsNone(row["total_tokens"])
        self.assertIsNone(list(ledger.groups(self.rows(), ["task"]))[0]["observed_tokens"])
        self.assertEqual(len(self.rows("raw")), 4)

    def test_overlap_and_retry(self):
        self.add([meter(0,1),meter(2,4)] + [start(i,task="parent",call_id="same") for i in range(3)] +
                 [terminal(i,usage={"total_tokens":100}) for i in range(3)])
        r = self.rows("meter")
        self.assertEqual(len(r),2)
        self.assertEqual(r[1]["observed_pp"],3)
        self.assertEqual(set(r[1]["overlapping_attempts"]),{"0","1","2"})
        self.assertEqual(list(ledger.groups(self.rows(),["task"]))[0]["observed_tokens"],300)

    def test_six_seats_two_worktrees_cleanup_restart(self):
        # One shared DB, independent process cwd and journal per seat, two readers per seat.
        processes = []
        self.db.close()
        self.path.unlink()
        repo = self.root / "repo"
        subprocess.check_call(["git", "init", "-q", str(repo)])
        git = ["git", "-C", str(repo), "-c", "core.hooksPath=/dev/null",
               "-c", "user.name=test", "-c", "user.email=test@localhost"]
        subprocess.check_call(git+["commit", "--no-gpg-sign", "-qm", "fixture", "--allow-empty"])
        for n in range(2):
            subprocess.check_call(git+["worktree", "add", "-q", "--detach", str(self.root/f"work{n}")])
        for i in range(6):
            work = self.root/("work"+str(i%2))
            tmp = work/str(i)
            tmp.mkdir(parents=True)
            (tmp/".incomplete.tmp").write_text("{")
            for j, e in enumerate([start(i,task="parent",seat=str(i)),terminal(i,usage={"total_tokens":i+1})]):
                (tmp/f"{j}.json").write_text(json.dumps(e))
            for _ in range(2):
                processes.append(subprocess.Popen(self.cli+["import","--directory",str(tmp)],cwd=work,
                                                  stdout=subprocess.PIPE,stderr=subprocess.PIPE))
        results=[(p.communicate(timeout=30),p.returncode) for p in processes]
        self.assertEqual(results,[((b"",b""),0)]*12)
        for d in self.root.glob("work*"):
            shutil.rmtree(d)
        rows=json.loads(subprocess.check_output(self.cli+["report","--sort","seat"]))
        self.assertEqual([r["seat"] for r in rows],list("012345"))
        parent=json.loads(subprocess.check_output(self.cli+["report","--group","task"]))[0]
        self.assertEqual((parent["attempts"],parent["observed_tokens"]),(6,21))

    def test_cumulative_reconnect_and_epoch(self):
        rows = fixture("71367")
        for e, total in zip(rows, (100, 200, 200)):
            e["params"]["tokenUsage"]["total"]["totalTokens"] = total
        self.add(rows)
        self.assertEqual(sum(x["observed_delta"] for x in self.rows("counter")), 200)
        self.add([dict(rows[-1], event_id="4", epoch=None, at=clock(4))])
        self.assertIsNone(self.rows("counter")[-1]["observed_delta"])

    def test_stale_reset_and_simultaneous_read(self):
        self.add([meter(0, 1, 946684802), meter(1, 2, 946684802),
                  meter(2, 8, 946684802), meter(3, 9), dict(meter(3, 40), poll_id="fresh")])
        self.assertEqual([v["observed_pp"] for v in self.rows("meter")], [None, 1, None, None, None])

    def test_terminal_without_id_replay_and_failure(self):
        failed = ['data: {"type":"error","message":"PRIVATE"}', "",
                  'data: {"type":"response.failed","response":{"usage":{"total_tokens":9}}}']
        self.add(ledger.sse(failed, "a", clock(2)))
        self.add(ledger.sse(failed, "a", clock(4)))
        self.add(ledger.sse(failed[:2], "b", clock(3)))
        self.add(ledger.sse(["data: [DONE]"], "no_observation", clock(5)))
        rows = self.rows()
        self.assertEqual([(r["status"], r["total_tokens"]) for r in rows], [("failed", 9), ("failed", None)])
        self.assertNotIn(b"PRIVATE", self.path.read_bytes())

    def test_missing_and_malformed_counts(self):
        self.add([terminal("a",usage=dict(input_tokens=5, output_tokens=True, total_tokens=-1,
                                         input_tokens_details={"cached_tokens":7})),
                  terminal("b",usage=dict(input_tokens=5,cache_write_tokens=2,output_tokens=0))])
        a,b=self.rows()
        self.assertIsNone(a["net_new_input_tokens"])
        self.assertIsNone(a["output_tokens"])
        self.assertIsNone(a["total_tokens"])
        self.assertEqual(b["cache_write_tokens"],2)
        self.assertEqual(b["coverage"],"partial")

    def test_multibucket_stream_and_active_read(self):
        raw = fixture("71513")[0]
        raw["result"]["rateLimitsByLimitId"]["extra"] = dict(
            primary=dict(windowDurationMins=300, resetsAt=946702800, usedPercent=4))
        stream = dict(meter(2, 5), kind="stream")
        stream["rate_limits"]["limit_id"] = "extra"
        self.add([raw,stream])
        self.assertEqual(len(self.rows("meter")),4)
        self.assertEqual(self.rows("meter")[-1]["observed_pp"],1)
        self.assertEqual(self.rows("meter")[-1]["limit"],"extra")

    def test_actual_retry_and_speed(self):
        for i, status in enumerate(["timeout", "rate_limited", "completed"]):
            tier = ["standard","fast","ultrafast"][i]
            self.add([start(i,task="task1",call_id="one",requested_tier=tier),
                      dict(kind="end",status=status,attempt_id=i,at=clock(i+1))])
        self.add([terminal(2,usage={"total_tokens":19},effective_tier="ultrafast")])
        group = list(ledger.groups(self.rows(),["call_id"]))[0]
        self.assertEqual((group["attempts"],group["unknown_totals"],group["observed_tokens"]),(3,2,19))
        self.assertEqual([r["effective_tier"] for r in self.rows()],[None,None,"ultrafast"])

    def test_rollback_and_storage_failure(self):
        self.add([start("prior")])
        with self.assertRaises(ValueError):
            self.add([terminal("prior"),start("prior",seat="conflict")])
        self.assertEqual(self.rows()[0]["status"],"open_unknown")
        self.db.execute("PRAGMA query_only=ON")
        with self.assertRaises(sqlite3.OperationalError):
            self.add([terminal("prior")])
        p=subprocess.run(self.cli[:2]+["--db",str(self.root),"import","--jsonl",str(FIX/"71513.jsonl")],
                         capture_output=True)
        self.assertEqual(p.returncode,2)
        self.assertFalse(p.stdout)
        self.assertIn(b"usage ledger",p.stderr)

    def test_crashed_writer(self):
        code = """import sqlite3,os,sys
c=sqlite3.connect(sys.argv[1])
c.execute("INSERT INTO observations(kind,identity,at,body) VALUES('end','x','abc','{}')")
os._exit(19)"""
        self.assertEqual(subprocess.run([sys.executable,"-c",code,str(self.path)]).returncode,19)
        self.assertFalse(self.rows("raw"))
        self.add([start("ok")])
        self.assertEqual(len(self.rows()),1)

    def test_filters_sort_csv(self):
        for i,tier in enumerate(["standard","fast","ultrafast"]):
            self.add([start(i,task="t",project="p",requested_tier=tier,requested_model="m",effort="low"),
                      dict(terminal(i),at=clock(i+1))])
        csvdata=subprocess.check_output(self.cli+["report","--date","2000-01-01","--task","t",
            "--project","p","--model","m","--effort","low","--status","completed",
            "--sort","task,model,speed,at","--format","csv"],text=True)
        rows=list(csv.DictReader(io.StringIO(csvdata)))
        self.assertEqual([x["speed"] for x in rows],["fast","standard","ultrafast"])
        self.assertTrue(all(x["effective_tier"]=="" for x in rows))
        rows=json.loads(subprocess.check_output(self.cli+["report","--sort=-elapsed_ms"]))
        self.assertEqual([x["elapsed_ms"] for x in rows],[3000,2000,1000])


if __name__ == "__main__":
    unittest.main()
