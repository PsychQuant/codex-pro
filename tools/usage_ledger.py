#!/usr/bin/env python3
"""Offline accounting for codex-call. No model, auth, or network dependencies."""
import argparse
import csv
import datetime as dt
import json
import itertools
import math
import os
import re
import sqlite3
import stat
import sys
from collections import defaultdict
from contextlib import closing
from pathlib import Path

HOME = Path.home() / ".codex-call-usage"
STATUS = {"completed", "failed", "incomplete", "missing_terminal", "timeout",
          "cancelled", "aborted", "http_error", "rate_limited", "transport_error"}
TAG = re.compile(r"[a-zA-Z0-9_][a-zA-Z0-9_.:/-]{0,127}")
TOKEN_KEYS = ("input_tokens", "cached_input_tokens", "output_tokens",
              "reasoning_output_tokens", "total_tokens", "cache_write_tokens")
TAGS = ("account", "project", "task", "issue", "round", "seat", "call_id",
        "requested_model", "effort", "requested_tier", "wire_tier", "runtime")
SOURCES = {"read", "header", "stream", "rollout"}


def obj(x):
    return x if isinstance(x, dict) else {}


def label(x):
    if type(x) is int and x >= 0:
        x = str(x)
    if isinstance(x, str) and TAG.fullmatch(x) and not x.lower().startswith(("sk-", "eyj")):
        return x


def number(x):
    if type(x) is int and 0 <= x <= 2**63 - 1:
        return x


def timestamp(x):
    if not isinstance(x, str):
        raise ValueError("missing observation time")
    v = dt.datetime.fromisoformat(x.replace("Z", "+00:00"))
    if not v.tzinfo:
        raise ValueError("missing timezone")
    return v.astimezone(dt.timezone.utc).isoformat(timespec="microseconds").replace("+00:00", "Z")


def tokens(raw):
    """Allow-list wire usage. Keep absent fields absent, including nested details."""
    u = obj(raw)
    out = {k: number(u[k]) for k in TOKEN_KEYS if k in u}
    for parent, fields in (("input_tokens_details", ("cached_tokens", "cache_write_tokens")),
                           ("output_tokens_details", ("reasoning_tokens",))):
        if parent in u:
            d = obj(u[parent])
            out[parent] = {k: number(d[k]) for k in fields if k in d}
    return out


def counts(u):
    row = {k: u.get(k) for k in TOKEN_KEYS}
    for parent, name, key in (("input_tokens_details", "cached_tokens", "cached_input_tokens"),
                              ("input_tokens_details", "cache_write_tokens", "cache_write_tokens"),
                              ("output_tokens_details", "reasoning_tokens", "reasoning_output_tokens")):
        if name in u.get(parent, {}):
            row[key] = u[parent][name]
    return row


def counter_counts(d):
    return {k: number(d.get(k, d.get(re.sub(r"_([a-z])", lambda m: m[1].upper(), k))))
            for k in TOKEN_KEYS}


def windows(event, source, at, event_id):
    payload = obj(event.get("result")) or obj(event.get("params")) or event
    compat = obj(payload.get("rateLimits", payload.get("rate_limits")))
    buckets = list(obj(payload.get("rateLimitsByLimitId")).items())
    if compat:
        buckets.append((None, compat))
    # Deduplicate compatibility aliases within a poll only. Keep conflicting values
    # as separate evidence and flag them instead of picking a winner.
    observed = defaultdict(dict)
    for key, bucket in buckets:
        b = obj(bucket)
        limit = label(b.get("limitId") or b.get("limit_id") or key)
        if limit:
            limit = limit.lower().replace("-", "_")
        for slot in ("primary", "secondary"):
            w = obj(b.get(slot))
            if not w:
                continue
            minutes = number(w.get("windowDurationMins", w.get("window_minutes"))) or None
            reset = number(w.get("resetsAt", w.get("resets_at", w.get("reset_at")))) or None
            used = w.get("usedPercent", w.get("used_percent"))
            if type(used) not in (int, float) or not math.isfinite(used) or used < 0:
                used = None
            observed[limit, minutes or slot][reset, used] = slot
    for (limit, duration), values in observed.items():
        for (reset, used), slot in values.items():
            account = label(event.get("account"))
            poll = label(event.get("poll_id")) or event_id
            if not poll:
                raise ValueError("need stable observation ID")
            fresh = source != "rollout"
            row = dict(source=source, account=account, limit=limit, slot=slot,
                       minutes=duration if type(duration) is int else None, reset=reset,
                       used=used, remaining=None if used is None else 100-used,
                       freshness="fresh" if fresh else ("reused" if event.get("reused") is True else "unknown"),
                       arrival_at=at if fresh else None, effective_at=None, poll_id=poll if fresh else None,
                       event_id=event_id, response_id=label(event.get("response_id")),
                       request_id=label(event.get("request_id")), attempt_id=label(event.get("attempt_id")),
                       conflict=len(values) > 1, gap=event.get("gap") is True,
                       confirmed_refill=fresh and event.get("confirmed_refill") is True)
            identity = [account, source, poll, limit, duration]
            if row["conflict"]:
                identity += [reset, used]
            yield "meter", identity, row


def parse(event, capture=None):
    """Produce only safe, versioned observations. Never serialize an input envelope."""
    if type(event.get("schema", 1)) is not int or event.get("schema", 1) != 1:
        raise ValueError("unsupported schema")
    at = timestamp(event.get("at", event.get("timestamp")))
    kind = event.get("kind") or event.get("method")
    event_id = label(event.get("event_id")) or capture
    p = obj(event.get("payload")) or event
    if kind == "thread/tokenUsage/updated":
        kind = "counter"
        p = obj(event.get("params"))
    elif kind in ("account/rateLimits/read", "account/rateLimits/updated"):
        kind = "read" if kind.endswith("read") else "stream"
    elif p.get("type") == "token_count":
        kind = "rollout"
    if kind in ("counter", "rollout"):
        # Keep explicit trace IDs for auditing only. A combined row cannot
        # establish either a new provider receipt or the time of a debit.
        response_id = label(event.get("response_id")) or label(p.get("response_id"))
        u = obj(p.get("tokenUsage", p.get("info")))
        if u:
            if not event_id:
                raise ValueError("need stable counter observation ID")
            thread = label(p.get("threadId") or event.get("thread_id"))
            row = dict(thread=thread, turn=label(p.get("turnId") or event.get("turn_id")),
                       account=label(event.get("account")), epoch=label(event.get("epoch")),
                       reconnect=label(event.get("reconnect")), source=kind, event_id=event_id,
                       last=counter_counts(obj(u.get("last", u.get("last_token_usage")))),
                       total=counter_counts(obj(u.get("total", u.get("total_token_usage")))),
                       baseline=number(event.get("baseline")), gap=event.get("gap") is True)
            if response_id:
                row["response_id"] = response_id
            yield "counter", [row["account"], thread, row["epoch"], event_id], at, row
        if kind == "rollout":
            event = dict(event, rate_limits=p.get("rate_limits"), response_id=response_id)
        else:
            return
    if kind in SOURCES:
        # A file offset is a fallback identity only. The same poll can occur
        # in several captures, at different offsets, without being a new read.
        meter_id = label(event.get("event_id")) if label(event.get("poll_id")) else event_id
        for typ, key, row in windows(event, kind, at, meter_id):
            yield typ, key, at, row
        return
    if kind not in ("start", "terminal", "end", "sse_eof"):
        raise ValueError("unknown event type")
    aid = label(event.get("attempt_id"))
    if not aid:
        raise ValueError("need stable attempt ID")
    row = dict(attempt_id=aid)
    if kind == "start":
        row.update({k: label(event.get(k)) for k in TAGS})
        for k, allowed in (("backend", ("chatgpt", "api")), ("credential", ("oauth", "api_key"))):
            row[k] = event.get(k) if event.get(k) in allowed else None
    else:
        status = event.get("status")
        if status not in STATUS:
            raise ValueError("invalid status")
        row.update(status=status, request_id=label(event.get("request_id")))
        if kind == "sse_eof":
            if status not in ("missing_terminal", "failed"):
                raise ValueError("invalid status")
            row["response_id"] = label(event.get("response_id"))
        elif kind == "terminal":
            row.update(response_id=label(event.get("response_id")), model=label(event.get("model")),
                       effective_tier=label(event.get("effective_tier")), usage=tokens(event.get("usage")))
        else:
            row.update(elapsed_ms=number(event.get("elapsed_ms")), http_status=number(event.get("http_status")))
            # Older journals omit this key. Preserve their stored JSON on replay.
            if rid := label(event.get("response_id")):
                row["response_id"] = rid
    yield kind, [aid], at, row


def sse(lines, attempt, at):
    """Replay one provider attempt. No terminal => no invented success or usage."""
    data = []
    name = None
    response_id = None
    request_id = None
    saw_response = False
    saw_error = False
    saw_terminal = False
    for line in itertools.chain(lines, [""]):
        line = line.rstrip("\r\n")
        if line.startswith("event:"):
            name = line[6:].strip()
        elif line.startswith("data:"):
            data.append(line[5:].lstrip(" "))
        elif not line:
            event_name, name = name, None
            if not data:
                continue
            payload = "\n".join(data)
            data = []
            if payload == "[DONE]":
                continue
            e = json.loads(payload)
            typ = e.get("type") or event_name
            r = obj(e.get("response"))
            if isinstance(typ, str) and typ.startswith("response."):
                saw_response = True
                request_id = label(e.get("request_id")) or request_id
                for rid in (label(r.get("id")), label(e.get("response_id"))):
                    if rid and response_id and rid != response_id:
                        raise ValueError("conflicting response IDs")
                    response_id = rid or response_id
            if typ == "error":
                saw_error = True
                continue
            if typ not in ("response.completed", "response.incomplete", "response.failed",
                           "response.cancelled"):
                continue
            saw_terminal = True
            yield dict(kind="terminal", attempt_id=attempt, at=at, status=typ.split(".")[-1],
                       response_id=response_id, request_id=request_id,
                       model=r.get("model"), effective_tier=r.get("service_tier"), usage=r.get("usage"))
    if not saw_terminal and (saw_response or saw_error):
        # EOF in an incomplete capture is not the end of the HTTP request.
        yield dict(kind="sse_eof", attempt_id=attempt, at=at, response_id=response_id, request_id=request_id,
                   status="failed" if saw_error else "missing_terminal")


def connect(path):
    path = Path(path)
    path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    fd = os.open(path, os.O_CREAT | os.O_RDWR | os.O_NOFOLLOW, 0o600)
    try:
        info = os.fstat(fd)
        if not stat.S_ISREG(info.st_mode) or info.st_uid != os.geteuid() or info.st_mode & 0o077:
            raise PermissionError("unsafe database")
    finally:
        os.close(fd)
    db = sqlite3.connect(path, timeout=15)
    db.execute("PRAGMA synchronous=FULL")
    db.execute("""CREATE TABLE IF NOT EXISTS observations(
        seq INTEGER PRIMARY KEY, schema INTEGER NOT NULL DEFAULT 1,
        kind TEXT NOT NULL, identity TEXT NOT NULL, at TEXT NOT NULL,
        body TEXT NOT NULL, UNIQUE(kind, identity))""")
    return db


def ingest(db, events):
    with db:
        for event, capture in events:
            for k, key, at, row in parse(event, capture):
                args = (k, json.dumps(key), at, json.dumps(row, sort_keys=True, allow_nan=False))
                inserted = db.execute("""INSERT INTO observations(kind,identity,at,body)
                    VALUES(?,?,?,?) ON CONFLICT(kind,identity) DO NOTHING""", args)
                if not inserted.rowcount:
                    old = db.execute("SELECT body FROM observations WHERE kind=? AND identity=?", args[:2]).fetchone()
                    if old[0] != args[3]:
                        raise ValueError("conflicting replay")
                elif k in ("terminal", "sse_eof", "end") and row.get("response_id"):
                    # A capture, transport result and terminal can arrive in any order.
                    prior = db.execute("""SELECT body FROM observations WHERE identity=?
                        AND kind IN ('terminal','sse_eof','end') AND kind<>?""", (args[1], k))
                    if any(json.loads(body).get("response_id") not in (None, row["response_id"])
                           for (body,) in prior):
                        raise ValueError("conflicting response IDs")


def read_journal(directory):
    for f in sorted(directory.iterdir()):
        if f.suffix != ".json":
            continue
        if f.is_symlink() or not f.is_file():
            raise ValueError("invalid journal entry")
        yield json.loads(f.read_bytes()), None


def observations(db):
    for seq, version, k, at, body in db.execute(
            "SELECT seq,schema,kind,at,body FROM observations ORDER BY at,seq"):
        yield dict(json.loads(body), seq=seq, schema=version, kind=k, at=at)


def unique_responses(events):
    """Group by provider ID when observed, otherwise only by stable attempt ID."""
    attempts = defaultdict(dict)
    for e in events:
        if e["kind"] in ("start", "terminal", "end", "sse_eof"):
            attempts[e["attempt_id"]][e["kind"]] = e
    by_response = defaultdict(list)
    for aid, phases in attempts.items():
        rid = next((phase["response_id"] for phase in phases.values() if phase.get("response_id")), None)
        by_response[rid, None if rid else aid].append((aid, phases))

    def priority(item):
        aid, phases = item
        # Prefer a real terminal to an interrupted copy, then the earliest terminal.
        evidence = phases.get("terminal") or next(iter(phases.values()))
        return ("terminal" not in phases, evidence["at"], "start" not in phases, aid)

    for (rid, _), copies in by_response.items():
        aid, phases = min(copies, key=priority)
        if len(copies) == 1:
            yield aid, phases, rid, counts(phases.get("terminal", {}).get("usage", {})), False
            continue
        # A replay may fill in missing counts. Never choose a winner for conflicting
        # numbers, or add the same provider response twice. Raw phases stay intact.
        usage = [counts(p.get("terminal", {}).get("usage", {})) for _, p in copies]
        values = {k: {c[k] for c in usage if c[k] is not None} for k in TOKEN_KEYS}
        conflict = any(len(v) > 1 for v in values.values())
        merged = {k: None if conflict else next(iter(v), None) for k, v in values.items()}
        yield aid, phases, rid, merged, conflict


def receipts(events):
    for aid, phases, rid, c, conflict in unique_responses(events):
        a, t, end, eof = (phases.get(k, {}) for k in ("start", "terminal", "end", "sse_eof"))
        start, finish = a.get("at"), end.get("at") or t.get("at")
        elapsed = end.get("elapsed_ms")
        if elapsed is None and start and finish and finish >= start:
            elapsed = round((dt.datetime.fromisoformat(finish[:-1]) -
                             dt.datetime.fromisoformat(start[:-1])).total_seconds()*1000)
        inp, cached, out, reason, total = (c[k] for k in TOKEN_KEYS[:5])
        net = inp-cached if None not in (inp, cached) and inp >= cached else None
        complete = (None not in (net, out, reason, total) and reason <= out and total == inp+out
                    and t.get("status") == "completed")
        coverage = "complete" if complete else "partial" if any(v is not None for v in c.values()) else "unknown"
        row = {k: a.get(k) for k in TAGS + ("backend", "credential")}
        yield dict(row, **c, attempt_id=aid, response_id=rid,
                   request_id=t.get("request_id") or end.get("request_id") or eof.get("request_id"),
                   at=start or finish or eof.get("at"), start=start, finish=finish,
                   terminal_at=t.get("at"), elapsed_ms=elapsed,
                   status=end.get("status") or t.get("status") or eof.get("status") or "open_unknown",
                   terminal_status=t.get("status"), http_status=end.get("http_status"),
                   returned_model=t.get("model"), model=t.get("model") or a.get("requested_model"),
                   effective_tier=t.get("effective_tier"), speed=t.get("effective_tier") or a.get("requested_tier"),
                   speed_source="effective" if t.get("effective_tier") else
                   "requested" if a.get("requested_tier") else None,
                   net_new_input_tokens=net, coverage=coverage, replay_conflict=conflict)


def time_batches(events, kind):
    # observations() is ordered by UTC time. A SQLite sequence number breaks
    # display ties but conveys no chronology across concurrent importers.
    rows = (e for e in events if e["kind"] == kind)
    for _, batch in itertools.groupby(rows, key=lambda e: e["at"]):
        yield list(batch)


def counters(events):
    previous = {}
    seen = set()
    for batch in time_batches(events, "counter"):
        totals = defaultdict(set)
        for e in batch:
            totals[e["account"], e["thread"], e["epoch"]].add(
                (e["source"], e["total"]["total_tokens"]))
        current = defaultdict(dict)
        for e in batch:
            thread = (e["account"], e["thread"])
            epoch = e["epoch"]
            key = (*thread, epoch)
            total = e["total"]["total_tokens"]
            series = (epoch, e["source"])
            # A baseline describes the beginning of an epoch, never each
            # notification. A source switch or intervening epoch breaks adjacency.
            base = e["baseline"] if key not in seen else previous.get(thread, {}).get(series)
            seen.add(key)
            delta, state = None, "unknown"
            if len(totals[key]) > 1:
                state = "discontinuity"
                total = None
            elif (e["thread"] and epoch and series not in current[thread]
                  and None not in (base, total)):
                if total < base:
                    state = "discontinuity"
                else:
                    delta, state = total-base, "observed"
            current[thread][series] = total
            yield dict(e, observed_delta=delta, state=state, scope="thread",
                       coverage="gap" if e["gap"] else "endpoints_only")
        previous.update(current)


def meter_timeline(events):
    for batch in time_batches(events, "meter"):
        values = defaultdict(set)
        for e in batch:
            if e["freshness"] == "fresh":
                key = (e["account"], e["limit"], e["minutes"])
                values[key].add((e["reset"], e["used"], e["confirmed_refill"]))
        for e in batch:
            key = (e["account"], e["limit"], e["minutes"])
            if e["freshness"] == "fresh" and len(values[key]) > 1:
                # A later import can reveal a conflict. Invalidate both readings
                # and the following interval without changing the raw observations.
                e = dict(e, conflict=True)
            yield key, e


def meters(events, attempts):
    prev = {}
    for key, e in meter_timeline(events):
        old = prev.get(key)
        state, delta, since = "unknown", None, None
        overlap = []
        if e["freshness"] == "fresh":
            # A reset time is a prediction. Crossing it breaks comparability
            # even if a stale server subsequently returns the identical timestamp.
            expired = (e["reset"] is not None and
                       dt.datetime.fromisoformat(e["at"][:-1]).replace(tzinfo=dt.timezone.utc).timestamp()
                       >= e["reset"])
            if expired or None in key or e["conflict"] or None in (e["reset"], e["used"]):
                state = "discontinuity"
                # Missing identifiers cannot silently bridge two otherwise comparable reads.
                for k in list(prev):
                    if all(x is None or x == y for x, y in zip(key, k)):
                        del prev[k]
            else:
                prev[key] = e
                if e["confirmed_refill"]:
                    state = "confirmed_boundary"
                elif old:
                    since = old["at"]
                    if old["reset"] != e["reset"] or e["used"] < old["used"] or since == e["at"]:
                        state = "discontinuity"
                    else:
                        delta = round(e["used"]-old["used"], 10)
                        state = "observed"
                        overlap = [a["attempt_id"] for a in attempts
                                   if a["account"] == e["account"] and a["start"] and a["finish"]
                                   and a["start"] < e["at"] and a["finish"] > since]
        yield dict(e, since=since, state=state, observed_pp=delta, scope="shared_account",
                   coverage="gap" if e["gap"] else "endpoints_only",
                   overlapping_attempts=overlap)


def groups(rows, fields):
    buckets = defaultdict(list)
    for r in rows:
        buckets[tuple(r[k] for k in fields)].append(r)
    for key, entries in buckets.items():
        totals = [r["total_tokens"] for r in entries if r["total_tokens"] is not None]
        durations = [r["elapsed_ms"] for r in entries if r["elapsed_ms"] is not None]
        starts = [r["start"] for r in entries if r["start"]]
        finishes = [r["finish"] for r in entries if r["finish"]]
        yield dict(zip(fields, key), first_start=min(starts, default=None), last_finish=max(finishes, default=None),
                   attempts=len(entries), unknown_totals=len(entries)-len(totals),
                   observed_tokens=sum(totals) if totals else None,
                   complete=sum(r["coverage"] == "complete" for r in entries),
                   attempt_ms=sum(durations) if durations else None)


def report(db, view):
    events = list(observations(db))
    if view == "raw":
        return events
    if view == "counter":
        return list(counters(events))
    rows = list(receipts(events))
    return list(meters(events, rows)) if view == "meter" else rows


FILTERS = ("project", "task", "model", "requested_model", "returned_model", "effort",
           "requested_tier", "effective_tier", "speed", "status", "seat", "issue", "round", "call_id")
DIMENSIONS = FILTERS + ("day", "speed_source", "account")
SORT = DIMENSIONS + ("at", "elapsed_ms", "total_tokens", "attempts", "attempt_ms", "observed_tokens",
                     "observed_delta", "observed_pp", "minutes", "limit", "seq", "first_start", "last_finish")


def query(db, args):
    rows = report(db, args.view)
    filters = {k: getattr(args, k) for k in FILTERS if getattr(args, k) is not None}
    if args.view != "provider" and (filters or args.group):
        raise ValueError("provider-only filters")
    for r in rows:
        r["day"] = r["at"][:10]
    rows = [r for r in rows if (not args.date or r["day"] == args.date)
            and all(r.get(k) == v for k, v in filters.items())]
    if args.account:
        rows = [r for r in rows if r.get("account") == args.account]
    if args.group:
        fields = args.group.split(",")
        if not set(fields) <= set(DIMENSIONS):
            raise ValueError("invalid grouping")
        rows = list(groups(rows, fields))
    order = args.sort or (args.group if args.group else "at")
    for term in reversed(order.split(",")):
        k = term.removeprefix("-")
        if k not in SORT or (rows and not any(k in r for r in rows)):
            raise ValueError("invalid sort")
        known = [r for r in rows if r.get(k) is not None]
        rows = sorted(known, key=lambda r: r[k], reverse=term.startswith("-")) + [
            r for r in rows if r.get(k) is None]
    return rows


def export(rows, fmt):
    if fmt == "json":
        print(json.dumps(rows, ensure_ascii=False, indent=2))
    elif rows:
        writer = csv.DictWriter(sys.stdout, fieldnames=list(dict.fromkeys(k for r in rows for k in r)))
        writer.writeheader()
        for r in rows:
            writer.writerow({k: json.dumps(v) if isinstance(v, (dict, list)) else v for k, v in r.items()})


def inputs(args):
    if args.directory:
        if args.directory.is_symlink() or not args.directory.is_dir():
            raise ValueError("missing directory")
        yield from read_journal(args.directory)
    elif args.sse:
        if not args.attempt or not args.at:
            raise ValueError("need --attempt and --at")
        with args.sse.open(encoding="utf-8") as f:
            for e in sse(f, args.attempt, args.at):
                yield e, None
    else:
        with args.jsonl.open(encoding="utf-8") as f:
            for n, line in enumerate(f, 1):
                if not line.strip():
                    continue
                event = json.loads(line)
                if args.capture and not label(args.capture + ":" + str(n)):
                    raise ValueError("invalid capture")
                if args.rollout:
                    if event.get("type") == "session_meta":
                        args.thread = label(obj(event.get("payload")).get("id")) or args.thread
                    if obj(event.get("payload")).get("type") != "token_count":
                        continue
                    event.update(thread_id=args.thread, epoch=args.epoch, account=args.account)
                yield event, args.capture + ":" + str(n) if args.capture else None


def main():
    os.umask(0o077)
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--db", type=Path, default=HOME / "usage.sqlite3")
    commands = parser.add_subparsers(dest="command", required=True)
    load = commands.add_parser("import")
    src = load.add_mutually_exclusive_group(required=True)
    src.add_argument("--directory", type=Path, help="codex-call journal")
    src.add_argument("--jsonl", type=Path)
    src.add_argument("--sse", type=Path)
    for k in ("attempt", "at", "capture", "thread", "epoch", "account"):
        load.add_argument("--" + k)
    load.add_argument("--rollout", action="store_true")
    show = commands.add_parser("report")
    show.add_argument("--view", choices=["provider", "meter", "counter", "raw"], default="provider")
    show.add_argument("--date", help="UTC YYYY-MM-DD")
    show.add_argument("--account", help="pseudonymous account identifier")
    show.add_argument("--sort", help="comma-separated fields, prefix - for descending")
    show.add_argument("--group", help="provider dimensions, comma-separated")
    show.add_argument("--format", choices=["json", "csv"], default="json")
    for k in FILTERS:
        show.add_argument("--" + k.replace("_", "-"))
    args = parser.parse_args()
    try:
        with closing(connect(args.db)) as db:
            if args.command == "import":
                ingest(db, inputs(args))
            else:
                export(query(db, args), args.format)
    except (ValueError, TypeError, AttributeError, OverflowError, OSError, sqlite3.Error) as exc:
        # No filenames, input fragments, error bodies, SQL parameter values or credentials.
        why = str(exc) if type(exc) is ValueError and str(exc) in {
            "invalid sort", "invalid grouping", "provider-only filters", "conflicting replay",
            "conflicting response IDs",
            "need stable counter observation ID", "need stable observation ID", "missing observation time",
            "missing timezone", "need stable attempt ID", "need --attempt and --at", "unsupported schema",
            "invalid status", "unknown event type", "missing directory", "invalid capture"} else type(exc).__name__
        parser.exit(2, f"usage ledger: {args.command} failed ({why}). Check input, IDs and storage.\n")


if __name__ == "__main__":
    main()
