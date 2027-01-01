#!/usr/bin/env python3
"""Type-check the runtime on macOS and exercise only its offline collector."""
import json
import subprocess
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent / "tools"))
import usage_ledger as ledger

# Compile the actual producer and its collector, replacing the program entry point.
# The harness has no call to streamCodex, auth, --detach, or a real URLSession.
MOCK = r'''
let payload = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[2]))
let fixture = URL(string: "https://offline.invalid/")!
func mock(_ seat: String) -> UsageAttempt {
    UsageAttempt(id: UUID().uuidString, accountId: "PRIVATE_ACCOUNT", model: "mock",
                 effort: "low", tier: "fast", wire: "priority", tags: ["task": "test", "seat": seat])
}
let c = StreamCollector()
let usage = mock("completed")
c.usage = usage
c.statusCode = 200
usage.headers(HTTPURLResponse(url: fixture, statusCode: 200, httpVersion: nil, headerFields: [
    "x-request-id": "req_1", "Authorization": "PRIVATE_KEY", "x-codex-primary-used-percent": "105",
    "x-codex-primary-window-minutes": "300", "x-codex-primary-reset-at": "1799021026"
])!)
c.ingest(Data("data: {\"type\":\"codex.rate_limits\",\"rate_limits\":{\"primary\":{\"used_percent\":106,\"window_minutes\":300,\"reset_at\":1799021026}}}\n\n".utf8))
for byte in payload { c.ingest(Data([byte])) }
c.complete(transportError: nil)
usage.finish()
usage.finish(hardTimeout: true)
try finalizeOutput(c, outputFile: HOME_DIR.appendingPathComponent("result").path, structured: false)
let aborted = mock("aborted")
UsageJournal.interrupted(["usage_attempt": aborted.id], "aborted")
let timeout = mock("timeout")
timeout.observe("response.created", ["response": ["id": "resp_timeout"]])
timeout.finish(hardTimeout: true)
let limited = mock("rate_limited")
limited.headers(HTTPURLResponse(url: fixture, statusCode: 429, httpVersion: nil, headerFields: nil)!)
limited.finish()
mock("transport_error").finish(NSError(domain: NSURLErrorDomain, code: NSURLErrorNetworkConnectionLost))
let missing = mock("missing_terminal")
missing.finish()
let partial = mock("incomplete")
partial.observe("response.incomplete", ["response": ["usage": ["input_tokens": 2]]])
partial.finish()
let failed = mock("failed")
let errors = StreamCollector()
errors.statusCode = 200
errors.usage = failed
errors.ingest(Data(("data: {\"type\":\"error\",\"message\":\"outer\"}\n\n" +
    "data: {\"type\":\"response.failed\",\"response\":{\"id\":\"resp_f\",\"usage\":{\"total_tokens\":7}}}\n\n").utf8))
errors.complete(transportError: nil)
precondition((errors.streamError as NSError?)?.localizedDescription == "outer")
failed.finish()
'''

def main(runtime):
    if not __debug__:
        raise RuntimeError("Usage checks require Python assertions")
    source = Path(runtime).read_text()
    marker = "// MARK: - Main"
    home = "let HOME_DIR = FileManager.default.homeDirectoryForCurrentUser"
    assert source.count(marker) == source.count(home) == 1
    prefix = source.partition(marker)[0].replace(home, "let HOME_DIR = URL(fileURLWithPath: CommandLine.arguments[1])")
    assert "usage?.observe(type, json)" in prefix and "collector.usage = usage" in prefix
    if sys.platform != "darwin":
        print("SKIP Swift execution (requires macOS). Runtime source hooks found.")
        return
    with tempfile.TemporaryDirectory() as d:
        root = Path(d)
        script = root / "main.swift"
        script.write_text(source)
        subprocess.run(["swiftc", "-typecheck", str(script)], check=True)
        script.write_text(prefix + MOCK)
        cmd = ["swift", str(script), d, str(HERE/"usage-fixtures"/"terminal.sse")]
        result = subprocess.run(cmd, check=True, stdout=subprocess.PIPE)
        assert not result.stdout and (root/"result").read_text() == "PRIVATE_REPLY"
        journal = root/".codex-call-usage"
        assert all(b"PRIVATE" not in f.read_bytes() for f in journal.glob("*.json"))
        db = ledger.connect(root/"test.db")
        try:
            ledger.ingest(db, ledger.read_journal(journal))
            original = ledger.report(db, "raw")
            assert original
        finally:
            db.close()
        # The original output must not mask a lost result on the second run.
        (root / "result").unlink()
        db = ledger.connect(root / "test.db")
        try:
            assert ledger.report(db, "raw") == original
            ledger.ingest(db, ledger.read_journal(journal))
            assert ledger.report(db, "raw") == original
            rows = ledger.report(db,"provider")
            assert len(rows) == 8 and all(r["seat"] == r["status"] for r in rows)
            assert {r["seat"]: r["total_tokens"] for r in rows if r["total_tokens"] is not None} == {
                "completed": 100, "failed": 7}
            completed, = (r for r in rows if r["seat"] == "completed")
            timeout, = (r for r in rows if r["seat"] == "timeout")
            assert (timeout["response_id"], timeout["terminal_at"], timeout["total_tokens"]) == (
                "resp_timeout", None, None)
            assert (completed["requested_tier"], completed["wire_tier"], completed["effective_tier"]) == (
                "fast", "priority", "priority")
            assert (completed["response_id"], completed["request_id"]) == ("resp_1", "req_1")
            assert (completed["net_new_input_tokens"], completed["cache_write_tokens"],
                    completed["reasoning_output_tokens"]) == (40, 5, 6)
            snapshots = ledger.report(db, "meter")
            assert sorted((r["source"], r["used"]) for r in snapshots) == [("header", 105), ("stream", 106)]
            assert all(r["request_id"] == "req_1" and r["freshness"] == "fresh" and
                       r["arrival_at"] == r["at"] and r["effective_at"] is None for r in snapshots)
            assert len({r["poll_id"] for r in snapshots}) == 2
        finally:
            db.close()
        print("Verified 8 Swift attempts, 2 quota snapshots and idempotent replay after reopening SQLite.")
        journal.rename(root/"backup")
        journal.write_text("blocked")
        result = subprocess.run(cmd, check=True, capture_output=True)
        assert not result.stdout and b"usage ledger:" in result.stderr
        assert (root/"result").read_text() == "PRIVATE_REPLY"
        print("Swift offline collector, result contract and failed storage passed.")


if __name__ == "__main__":
    main(sys.argv[1])
