#!/usr/bin/swift
// usage.swift — reads what codex-call recorded about its model requests and prints a report (#72).
//
// It only reads: the journal is a folder of small files that codex-call writes and never changes, so there is no
// database to fill, to repair or to fall behind. Foundation only. No network, no sign-in, no Codex.
// The format of the journal: parallel-ai-agents, references/codex-call-contract.md, 〈本機用量紀錄〉.
import Foundation

// MARK: - Small things

typealias Object = [String: Any]

func stop(_ why: String) -> Never {
    say(why)
    exit(2)
}
func say(_ text: String) { FileHandle.standardError.write(Data("usage: \(flat(text))\n".utf8)) }
/// Names and labels from files reach a terminal: without what could move its cursor or reorder the text.
func flat(_ s: String, keep: String = "") -> String {
    let hidden: Set<Unicode.GeneralCategory> = [.control, .format, .lineSeparator, .paragraphSeparator]
    return each(s) { hidden.contains($0.properties.generalCategory) && !has(keep, $0) ? " " : String($0) }
}
// By Unicode scalar: to Swift "\r\n", or a bar with an accent, is one Character, and equal to neither of its parts.
func has(_ set: String, _ c: Unicode.Scalar?) -> Bool { c.map(set.unicodeScalars.contains) == true }
func each(_ s: String, _ change: (Unicode.Scalar) -> String) -> String { s.unicodeScalars.map(change).joined() }

func object(_ x: Any?) -> Object { x as? Object ?? [:] }
func text(_ x: Any?) -> String? { (x as? String).flatMap { $0.isEmpty ? nil : $0 } }
func number(_ x: Any?) -> Double? {
    guard let n = x as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(), n.doubleValue.isFinite, n.doubleValue >= 0 else { return nil }
    return n.doubleValue
}
// Above 2^53 a JSON number is no longer exact, and no real count comes near it: unknown rather than nearly right.
func count(_ x: Any?) -> Int? { number(x).flatMap { $0 < 9_007_199_254_740_992 && $0 == $0.rounded() ? Int($0) : nil } }
func path(_ s: String) -> String { (s as NSString).expandingTildeInPath }   // a quoted ~ reaches us as it is

let withFraction: ISO8601DateFormatter = { let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f }()
let withoutFraction = ISO8601DateFormatter()
func moment(_ x: Any?) -> Date? { text(x).flatMap { withFraction.date(from: $0) ?? withoutFraction.date(from: $0) } }

func formatter(_ pattern: String, _ zone: TimeZone = .current) -> DateFormatter {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = zone; f.dateFormat = pattern; f.isLenient = false
    return f
}
let localTime = formatter("yyyy-MM-dd'T'HH:mm:ssxxx"), localDay = formatter("yyyy-MM-dd")
let calendarDay = formatter("yyyy-MM-dd", TimeZone(identifier: "UTC")!)   // whether a day exists: some have no midnight in their own zone

// MARK: - Arguments

let filters = ["project", "task", "issue", "round", "seat", "call-id", "model", "requested-model", "effort", "speed", "requested-speed", "status", "account", "limit", "thread"]
let groupings = ["day", "project", "task", "issue", "round", "seat", "call_id", "model", "requested_model", "effort", "speed", "speed_source", "requested_speed", "status", "account", "coverage"]
let help = """
usage.swift [--view requests|limits|threads] [--since YYYY-MM-DD] [--until YYYY-MM-DD]
            [--project|--task|--issue|--round|--seat|--call-id|--model|--requested-model|--effort|--speed|--requested-speed|--status|--account|--limit|--thread VALUE]
            [--group FIELD,…] [--sort FIELD,-FIELD,…] [--format table|csv|json] [--output FILE]
            [--journal FOLDER] [--events FILE]…
Groups: \(groupings.joined(separator: ", ")). Days and times are those of this computer.
--events reads notifications of the Codex app server, or a session file of the Codex CLI, one JSON object a line.
"""
var options = [String: String](), eventFiles = [String]()
var words = Array(CommandLine.arguments.dropFirst())
while !words.isEmpty {
    var word = words.removeFirst(), value: String? = nil
    if let equal = word.firstIndex(of: "=") { value = String(word[word.index(after: equal)...]); word = String(word[..<equal]) }
    if word == "--help" || word == "-h" { print(help); exit(0) }
    let name = String(word.dropFirst(2))
    guard word.hasPrefix("--"), (filters + ["view", "since", "until", "group", "sort", "format", "output", "journal", "events"]).contains(name) else { stop("unknown argument \(word); see --help") }
    if value == nil { if words.isEmpty { stop("\(word) needs a value") }; value = words.removeFirst() }
    if name == "events" { eventFiles.append(path(value!)); continue }
    if options[name] != nil { stop("\(word) is given twice") }
    options[name] = name == "output" || name == "journal" ? path(value!) : value!
}
func choice(_ name: String, _ allowed: [String]) -> String {
    let value = options[name] ?? allowed[0]
    guard allowed.contains(value) else { stop("--\(name) is one of \(allowed.joined(separator: ", "))") }
    return value
}
let view = choice("view", ["requests", "limits", "threads"]), format = choice("format", ["table", "csv", "json"])
func day(_ name: String) -> String? {
    guard let value = options[name] else { return nil }
    guard value.range(of: "^[0-9]{4}-[0-9]{2}-[0-9]{2}$", options: .regularExpression) != nil, calendarDay.date(from: value) != nil else { stop("--\(name) is a day, YYYY-MM-DD") }
    return value
}
let since = day("since"), until = day("until")
// Speeds are added up apart when they were only asked for, or when something else was asked for.
let groupBy = (options["group"].map { $0 + (options["speed"] == nil ? "" : ",speed") } ?? "").split(separator: ",").flatMap { $0 == "speed" ? ["speed", "speed_source", "requested_speed"] : [String($0)] }.reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
for list in ["group", "sort"] where options[list]?.allSatisfy({ $0 == "," }) == true { stop("--\(list) needs a field") }
if let bad = groupBy.first(where: { !groupings.contains($0) }) { stop("cannot group by \(bad); see --help") }
if !groupBy.isEmpty && view != "requests" { stop("--group belongs to --view requests") }

// MARK: - Reading

struct Phase { var at: Date; var row: Object }
struct Limit { let at: Date; let source: String; let account, limit: String?; let slot: String; let minutes: Int?; let used: Double?; let reset: Int? }
struct Counter { let at: Date; let source, thread: String; let total, last: Int? }

var attempts = [String: [String: Phase]](), limits = [Limit](), counters = [Counter](), unread = [String]()

func limitName(_ s: String) -> String { s.lowercased().replacingOccurrences(of: "-", with: "_") }
func addLimits(_ bucket: Object, source: String, at: Date, account: String?, name: String? = nil) {
    let limit = (text(bucket["limit_id"]) ?? text(bucket["limitId"]) ?? name).map(limitName)
    for slot in ["primary", "secondary"] {
        let w = object(bucket[slot])
        guard !w.isEmpty else { continue }
        limits.append(Limit(at: at, source: source, account: account, limit: limit, slot: slot,
                            minutes: count(w["window_minutes"] ?? w["windowDurationMins"]),
                            used: number(w["used_percent"] ?? w["usedPercent"]).flatMap { $0 <= 1e6 ? $0 : nil },   // over 100 happens; this is no percentage
                            reset: count(w["resets_at"] ?? w["resetsAt"]).flatMap { $0 < 253_402_300_800 ? $0 : nil }))   // before the year 10000
    }
}

/// One file of the journal. False: it cannot be used.
func takeRecord(_ row: Object) -> Bool {
    guard count(row["schema"]) == 1, let kind = text(row["kind"]), let attempt = text(row["attempt_id"]), let at = moment(row["at"]) else { return false }
    switch kind {
    case "start", "terminal", "end": attempts[attempt, default: [:]][kind] = Phase(at: at, row: row)
    case "header", "stream": addLimits(object(row["rate_limits"]), source: kind, at: at, account: text(row["account"]))
    default: return false
    }
    return true
}

func readJournal(_ folder: String, given: Bool) {
    let files = FileManager.default
    var isFolder: ObjCBool = false
    guard files.fileExists(atPath: folder, isDirectory: &isFolder), isFolder.boolValue else {
        if given { stop("no such folder: \(folder)") }
        return say("nothing recorded yet: codex-call creates \(folder) with its first request")
    }
    // A folder that cannot be listed is said, never taken for an empty one: the sums would be too low without a word.
    guard let all = try? files.contentsOfDirectory(atPath: folder) else { stop("cannot read \(folder)") }
    let months = all.sorted().filter { $0.range(of: "^[0-9]{4}-[0-9]{2}$", options: .regularExpression) != nil }
    if months.isEmpty && given { say("no month folder (YYYY-MM) in \(folder)") }
    for month in months {
        guard (try? files.attributesOfItem(atPath: folder + "/" + month))?[.type] as? FileAttributeType == .typeDirectory,   // codex-call refuses a link here too
              let names = try? files.contentsOfDirectory(atPath: folder + "/" + month) else { unread.append("all of \(month)"); continue }
        for name in names.sorted() where name.hasSuffix(".json") && !name.hasPrefix(".") {
            let path = folder + "/" + month + "/" + name
            guard (try? files.attributesOfItem(atPath: path))?[.type] as? FileAttributeType == .typeRegular,   // the link itself, not its target
                  ((try? files.attributesOfItem(atPath: path))?[.size] as? Int ?? 0) < 1_000_000,   // a record is a few hundred bytes
                  let data = files.contents(atPath: path), let row = (try? JSONSerialization.jsonObject(with: data)) as? Object, takeRecord(row)
            else { unread.append(month + "/" + name); continue }
        }
    }
}

/// Notifications of the app server and lines of a session file. Anything else in the file is left alone.
func readEvents(_ path: String) {
    guard let data = FileManager.default.contents(atPath: path) else { stop("cannot read \(path)") }
    let file = (path as NSString).lastPathComponent
    let known: Set = ["thread/tokenUsage/updated", "account/rateLimits/read", "account/rateLimits/updated"]
    var nameless = false
    var session: String? = nil   // a forked session repeats the session_meta of its parent after its own
    for (n, line) in data.split(separator: 10, omittingEmptySubsequences: false).enumerated() where line.contains(where: { $0 > 32 }) {
        guard let row = (try? JSONSerialization.jsonObject(with: Data(line))) as? Object else { unread.append("\(file):\(n + 1)"); continue }
        let payload = object(row["payload"]), type = text(payload["type"]), method = text(row["method"])
        if text(row["type"]) == "session_meta" { session = session ?? text(payload["id"]); continue }
        if method == nil && object(row["result"])["rateLimits"] != nil { unread.append("\(file):\(n + 1)"); continue }   // an answer without its question: no time, no account
        guard method.map(known.contains) ?? (type == "token_count") else { continue }
        guard let at = moment(row["at"] ?? row["timestamp"]) else { unread.append("\(file):\(n + 1)"); continue }
        let account = text(row["account"])
        if type == "token_count" {
            let info = object(payload["info"])
            if session == nil && !info.isEmpty { nameless = true }
            if let thread = session, !info.isEmpty {
                counters.append(Counter(at: at, source: "session file", thread: thread, total: count(object(info["total_token_usage"])["total_tokens"]),
                                        last: count(object(info["last_token_usage"])["total_tokens"])))
            }
            addLimits(object(payload["rate_limits"]), source: "session file", at: at, account: account)
        } else if method == "thread/tokenUsage/updated" {
            let p = object(row["params"]), use = object(p["tokenUsage"])
            guard let thread = text(p["threadId"]) else { unread.append("\(file):\(n + 1)"); continue }
            counters.append(Counter(at: at, source: "app server", thread: thread, total: count(object(use["total"])["totalTokens"]), last: count(object(use["last"])["totalTokens"])))
        } else if method == "account/rateLimits/read" || method == "account/rateLimits/updated" {
            let body = object(row["result"] ?? row["params"]), named = object(body["rateLimitsByLimitId"])
            // rateLimits repeats one of the named limits
            if named.isEmpty { addLimits(object(body["rateLimits"]), source: "read", at: at, account: account) }
            for (name, bucket) in named { addLimits(object(bucket), source: "read", at: at, account: account, name: name) }
        }
    }
    if nameless { unread.append("the totals of \(file) before or without a session_meta") }
}

// MARK: - Requests

// The server answers "priority" for what codex-call and the Codex CLI call "fast".
func speed(_ tier: String?) -> String? { (tier?.lowercased()).map { $0 == "priority" ? "fast" : $0 } }

let countFields = ["input_tokens", "cached_input_tokens", "cache_write_tokens", "output_tokens", "reasoning_output_tokens", "total_tokens"]
func counts(_ usage: Object) -> [String: Int] {
    let input = object(usage["input_tokens_details"]), output = object(usage["output_tokens_details"])
    let all = [count(usage["input_tokens"]), count(input["cached_tokens"]), count(input["cache_write_tokens"] ?? usage["cache_write_tokens"]),
               count(usage["output_tokens"]), count(output["reasoning_tokens"]), count(usage["total_tokens"])]
    return Dictionary(uniqueKeysWithValues: zip(countFields, all).compactMap { k, v in v.map { (k, $0) } })
}

struct Request { var id: String; var phases: [String: Phase]; var first: Date
    var start: Date? { phases["start"]?.at }
    // An end without elapsed_ms was written by --poll, --abort or --force-reap, maybe days later: it only says that
    // the request was over by then.
    var end: Date? { (count(value("end", "elapsed_ms")) == nil ? nil : phases["end"]?.at) ?? phases["terminal"]?.at }
    var overBy: Date? { end ?? phases["end"]?.at }
    func value(_ phase: String, _ key: String) -> Any? { phases[phase]?.row[key] }
}

func requests() -> [(row: Object, request: Request)] {
    // The same response in two attempts was paid for once. It goes to the attempt that got its end first.
    var byResponse = [String: [Request]]()
    for (id, phases) in attempts {
        let r = Request(id: id, phases: phases, first: phases.values.map { $0.at }.min()!)
        byResponse[(text(r.value("terminal", "response_id")) ?? text(r.value("end", "response_id"))).map { "r " + $0 } ?? "a " + id, default: []].append(r)
    }
    return byResponse.values.map { group in
        let copies = group.sorted { a, b in
            let x = (a.phases["terminal"]?.at ?? .distantFuture, a.first, a.id), y = (b.phases["terminal"]?.at ?? .distantFuture, b.first, b.id)
            return x < y
        }
        let r = copies[0]
        func from(_ phase: String, _ key: String) -> String? { copies.lazy.compactMap { text($0.value(phase, key)) }.first }
        var c = counts(object(r.value("terminal", "usage"))), unknown = Object()
        for copy in copies { for (name, value) in object(object(copy.value("terminal", "usage"))["unrecognized"]) where unknown[flat(name)] == nil { unknown[flat(name)] = value } }
        let all = copies.map { counts(object($0.value("terminal", "usage"))) }
        let conflict = countFields.contains { f in Set(all.compactMap { $0[f] }).count > 1 }
        if conflict { c = [:] } else { for other in all { c.merge(other) { mine, _ in mine } } }
        let wanted = speed(from("start", "requested_tier")), named = wanted == "none" ? nil : wanted   // "none": the caller left it to the server
        let status = text(r.value("end", "status")) ?? text(r.value("terminal", "status")) ?? "open"
        let input = c["input_tokens"], cached = c["cached_input_tokens"]
        let fresh = input.flatMap { i in cached.flatMap { $0 <= i ? i - $0 : nil } }
        let whole = status == "completed" && unknown.isEmpty && fresh != nil && c["reasoning_output_tokens"] != nil
            && c["output_tokens"].map { c["total_tokens"] == input! + $0 && c["reasoning_output_tokens"]! <= $0 } == true
        let effective = text(r.value("terminal", "effective_tier"))
        let model = text(r.value("terminal", "model")) ?? from("start", "requested_model")
        var row: Object = ["at": r.start ?? r.first, "day": localDay.string(from: r.start ?? r.first), "attempt_id": r.id, "copies": copies.count, "status": status,
                           "coverage": conflict ? "conflict" : whole ? "complete" : c.isEmpty && unknown.isEmpty ? "unknown" : "partial"]
        for key in ["project", "task", "issue", "round", "seat", "call_id", "requested_model", "effort", "account", "runtime"] { row[key] = from("start", key) }
        row["model"] = model
        row["speed"] = speed(effective) ?? named; row["requested_speed"] = wanted
        row["speed_source"] = effective != nil ? "effective" : named != nil ? "requested" : nil
        row["start"] = r.start; row["end"] = r.end
        row["elapsed_ms"] = count(r.value("end", "elapsed_ms")) ?? r.start.flatMap { s in r.end.flatMap { $0 < s ? nil : Int(($0.timeIntervalSince(s) * 1000).rounded()) } }   // a clock can be set back
        for f in countFields { row[f] = c[f] }
        row["net_new_input_tokens"] = fresh
        row["http_status"] = count(r.value("end", "http_status"))
        for key in ["backend", "credential"] { row[key] = text(r.value("start", key)) }
        row["request_id"] = text(r.value("terminal", "request_id")) ?? text(r.value("end", "request_id"))
        row["response_id"] = text(r.value("terminal", "response_id")) ?? text(r.value("end", "response_id"))
        if !unknown.isEmpty { row["unrecognized"] = unknown }
        if let refused = r.value("start", "rejected") as? [Any], !refused.isEmpty { row["rejected"] = refused.map { "\($0)" }.joined(separator: ",") }
        return (row, r)
    }.sorted { a, b in (a.row["at"] as! Date, a.request.id) < (b.row["at"] as! Date, b.request.id) }
}
let requestColumns = ["start", "end", "day", "project", "task", "issue", "round", "seat", "call_id", "model", "requested_model", "effort", "speed", "speed_source", "requested_speed",
                      "status", "coverage", "elapsed_ms", "input_tokens", "cached_input_tokens", "net_new_input_tokens", "cache_write_tokens", "output_tokens",
                      "reasoning_output_tokens", "total_tokens", "unrecognized", "rejected", "copies", "http_status", "account", "backend", "credential", "runtime", "attempt_id", "request_id", "response_id"]

func grouped(_ rows: [Object]) -> [Object] {
    var order = [String](), members = [String: [Object]]()
    for row in rows {
        let key = groupBy.map { text(row[$0]).map { "=" + $0 } ?? "-" }.joined(separator: "\u{1f}")
        if members[key] == nil { order.append(key) }
        members[key, default: []].append(row)
    }
    return order.map { key in
        let rows = members[key]!
        var out = Object()
        for field in groupBy { out[field] = rows[0][field] }
        out["requests"] = rows.count
        out["unknown"] = rows.filter { $0["total_tokens"] == nil }.count
        out["complete"] = rows.filter { text($0["coverage"]) == "complete" }.count
        out["attempts"] = rows.reduce(0) { $0 + ($1["copies"] as? Int ?? 1) }
        // A sum of what is known. `unknown` says how many requests the total leaves out, `left_out` where another sum
        // leaves out a different number.
        var leftOut = Object()
        for field in countFields + ["net_new_input_tokens", "elapsed_ms"] {
            let known = rows.compactMap { $0[field] as? Int }
            guard !known.isEmpty, let sum = known.reduce(Optional(0), { s, n in s.flatMap { let (x, over) = $0.addingReportingOverflow(n); return over ? nil : x } }) else { continue }
            out[field] = sum
            if rows.count - known.count != out["unknown"] as! Int { leftOut[field] = rows.count - known.count }
        }
        if !leftOut.isEmpty { out["left_out"] = leftOut }
        out["start"] = rows.compactMap { $0["start"] as? Date }.min(); out["end"] = rows.compactMap { $0["end"] as? Date }.max()
        return out
    }
}
let groupColumns = ["requests", "attempts", "complete", "unknown", "input_tokens", "cached_input_tokens", "net_new_input_tokens", "cache_write_tokens", "output_tokens", "reasoning_output_tokens", "total_tokens", "elapsed_ms", "left_out", "start", "end"]

// MARK: - Limits of the account

func limitRows() -> [Object] {
    // For each account: when its requests started and ended, each in order. What lies between two readings is then
    // a difference of two counts, whatever the number of requests.
    var starts = [String: [Date]](), ends = [String: [Date]](), open = [String: [Date]](), over = [String: [Date]]()
    for (row, request) in requests() {
        guard let start = request.start, let account = text(row["account"]) else { continue }
        if let end = request.end { starts[account, default: []].append(start); ends[account, default: []].append(max(start, end)) }   // a clock can be set back
        else { open[account, default: []].append(start); over[account, default: []].append(min(max(start, request.overBy ?? .distantFuture), start + 86400)) }   // no request runs for a day
    }
    for key in starts.keys { starts[key]!.sort(); ends[key]!.sort() }
    for key in open.keys { open[key]!.sort(); over[key]?.sort() }
    func before(_ list: [Date]?, _ t: Date, orAt: Bool = false) -> Int {
        guard let list else { return 0 }
        var low = 0, high = list.count
        while low < high { let mid = (low + high) / 2; if list[mid] < t || (orAt && list[mid] == t) { low = mid + 1 } else { high = mid } }
        return low
    }
    struct Key: Hashable { var account, limit: String?; var minutes: Int? }
    let ordered = limits.sorted { ($0.at, $0.source, $0.slot, $0.used ?? -1) < ($1.at, $1.source, $1.slot, $1.used ?? -1) }
    // Two different answers for one limit at one moment: neither can be compared with what follows.
    var answers = [Key: [Date: Set<String>]]()
    for x in ordered where x.source != "session file" { answers[Key(account: x.account, limit: x.limit, minutes: x.minutes), default: [:]][x.at, default: []].insert("\(x.used ?? -1) \(x.reset ?? -1)") }
    // The latest reading of each series, and the highest of each of its windows.
    struct Window: Hashable { var series: Key; var reset: Int }
    var last = [Key: Limit](), top = [Window: Limit]()
    return ordered.map { x in
        let key = Key(account: x.account, limit: x.limit, minutes: x.minutes), old = last[key]
        var row: Object = ["at": x.at, "day": localDay.string(from: x.at), "source": x.source]
        row["account"] = x.account; row["limit"] = x.limit; row["window_minutes"] = x.minutes; row["used_percent"] = x.used
        row["resets_at"] = x.reset.map { Date(timeIntervalSince1970: TimeInterval($0)) }
        let state: String
        if x.source == "session file" { state = "repeated" }   // the last limits that session knew, not a new reading
        else if x.limit == nil { state = "unnamed" }
        else if answers[key]![x.at]!.count > 1 { state = "conflict"; last[key] = nil }
        else if x.used == nil || x.reset == nil || x.minutes == nil || x.account == nil { state = "incomplete"; last[key] = nil }
        else if x.at.timeIntervalSince1970 >= TimeInterval(x.reset!) { state = "past its reset"; last[key] = nil }
        else {
            last[key] = x
            let window = Window(series: key, reset: x.reset!), high = top[window]
            if high == nil || x.used! >= high!.used! { top[window] = x }
            if old == nil { state = "first" }
            else if old!.reset != x.reset { state = "new window" }
            // Lower than before in the same window: a late answer, or a refill. The highest reading stays the base, so
            // that the way back up is not taken for use.
            else if x.used! < high!.used! { state = "fell" }
            else {
                let base = high!
                state = "observed"
                row["change"] = ((x.used! - base.used!) * 1e6).rounded() / 1e6
                row["since"] = base.at
                // requests that ran between the two readings, and those that may have: their end is not known
                row["requests_in_interval"] = max(0, before(starts[x.account!], x.at) - before(ends[x.account!], base.at, orAt: true))
                row["open_requests"] = max(0, before(open[x.account!], x.at) - before(over[x.account!], base.at, orAt: true))
            }
        }
        row["state"] = state
        return row
    }
}
let limitColumns = ["at", "day", "account", "limit", "window_minutes", "used_percent", "state", "change", "since", "requests_in_interval", "open_requests", "resets_at", "source"]

// MARK: - Running totals of a thread

func threadRows() -> [Object] {
    var last = [String: Int]()
    return counters.enumerated().sorted { ($0.element.at, $0.offset) < ($1.element.at, $1.offset) }.map { _, x in
        let key = x.source + "\u{1f}" + x.thread, old = last[key]
        var row: Object = ["at": x.at, "day": localDay.string(from: x.at), "thread": x.thread, "source": x.source]
        row["total_tokens"] = x.total; row["last_tokens"] = x.last
        last[key] = x.total
        if x.total == nil { row["state"] = "incomplete" } else if old == nil { row["state"] = "first" } else if x.total! < old! { row["state"] = "fell" }
        else { row["state"] = "observed"; row["increase"] = x.total! - old! }
        return row
    }
}
let threadColumns = ["at", "day", "thread", "total_tokens", "increase", "last_tokens", "state", "source"]

// MARK: - Selecting and printing

readJournal(options["journal"] ?? FileManager.default.homeDirectoryForCurrentUser.path + "/.codex-call-usage", given: options["journal"] != nil)
eventFiles.forEach(readEvents)
if !unread.isEmpty { say("not read, and left out: \(unread.prefix(20).joined(separator: ", "))\(unread.count > 20 ? " and \(unread.count - 20) more" : "")") }

// Changes are worked out over everything and selected afterwards, so that the first row of a day keeps its difference.
var rows = view == "requests" ? requests().map { $0.row } : view == "limits" ? limitRows() : threadRows()
var columns = view == "requests" ? requestColumns : view == "limits" ? limitColumns : threadColumns
for name in filters {
    guard var wanted = options[name] else { continue }
    if name == "limit" { wanted = limitName(wanted) } else if name.hasSuffix("speed") { wanted = speed(wanted)! }   // as they are shown
    let field = name.replacingOccurrences(of: "-", with: "_")
    guard columns.contains(field) else { stop("--\(name) does not belong to --view \(view)") }
    rows = rows.filter { text($0[field]) == wanted }
}
rows = rows.filter { row in
    let d = row["day"] as! String
    return (since.map { d >= $0 } ?? true) && (until.map { d <= $0 } ?? true)
}
if !groupBy.isEmpty { rows = grouped(rows); columns = groupBy + groupColumns }

func less(_ a: Any, _ b: Any) -> Bool? {   // nil: equal
    switch (a, b) {
    case let (x as Date, y as Date): return x == y ? nil : x < y
    case let (x as String, y as String): return x == y ? nil : x < y
    default:
        guard let x = a as? NSNumber, let y = b as? NSNumber else { return nil }
        return x.doubleValue == y.doubleValue ? nil : x.doubleValue < y.doubleValue
    }
}
if let sort = options["sort"] {
    let terms = sort.split(separator: ",").map { (field: String($0.hasPrefix("-") ? $0.dropFirst() : $0), down: $0.hasPrefix("-")) }
    if let bad = terms.first(where: { !columns.contains($0.field) || ["unrecognized", "left_out"].contains($0.field) }) { stop("cannot sort by \(bad.field)") }
    rows = rows.enumerated().sorted { a, b in
        for (field, down) in terms {
            switch (a.element[field], b.element[field]) {
            case (nil, nil): continue
            case (nil, _): return false      // what is not known goes last, either way round
            case (_, nil): return true
            case let (x?, y?): if let smaller = less(x, y) { return smaller != down }
            }
        }
        return a.offset < b.offset
    }.map { $0.element }
}

func printed(_ x: Any?) -> Any? { (x as? Date).map { localTime.string(from: $0) } ?? (x as? String).map { flat($0, keep: "\t\r\n") } ?? x }
func plain(_ x: Any?) -> String {
    guard let x = printed(x) else { return "" }
    if let s = x as? String { return s }
    if let o = x as? Object { return String(decoding: (try? JSONSerialization.data(withJSONObject: o, options: [.sortedKeys])) ?? Data(), as: UTF8.self) }
    return "\(x)".hasSuffix(".0") ? String("\(x)".dropLast(2)) : "\(x)"
}
var out = ""
switch format {
case "json":
    let whole: [Object] = rows.map { row in Dictionary(uniqueKeysWithValues: columns.map { ($0, printed(row[$0]) ?? NSNull()) }) }
    out = String(decoding: try! JSONSerialization.data(withJSONObject: whole, options: [.prettyPrinted, .sortedKeys]), as: UTF8.self) + "\n"
case "csv":
    // Text that a spreadsheet would run as a formula gets an apostrophe in front, and every text is quoted.
    func guarded(_ x: Any?) -> String {
        let s = plain(x)
        guard x is String || x is Object else { return s }
        return "\"" + (has("=+-@＝＋－＠\t\r\n", s.unicodeScalars.first { $0 != " " }) ? "'" : "") + each(s) { $0 == "\"" ? "\"\"" : String($0) } + "\""
    }
    out = ([columns] + rows.map { row in columns.map { guarded(row[$0]) } }).map { $0.joined(separator: ",") + "\r\n" }.joined()
default:
    // Columns without any value stay out; the identifiers are for the other two formats. A few columns are shown only
    // when the table would be misread without them.
    let long: Set = ["attempt_id", "request_id", "response_id", "backend", "credential", "runtime", "http_status"]
    let needed: [String: () -> Bool] = [
        "day": { !groupBy.isEmpty },
        "account": { groupBy.contains("account") || Set(rows.map { text($0["account"]) }).count > 1 },
        "copies": { rows.contains { ($0["copies"] as? Int ?? 1) > 1 } },   // fewer rows than attempts
        "attempts": { rows.contains { $0["attempts"] as? Int != $0["requests"] as? Int } },
        "speed_source": { groupBy.contains("speed_source") && !groupBy.contains("speed") || rows.contains { text($0["speed_source"]) == "requested" } },   // asked for, never confirmed
        "requested_speed": { groupBy.contains("requested_speed") || rows.contains { r in text(r["requested_speed"]).map { $0 != "none" && $0 != text(r["speed"]) } == true } },
    ]
    let shown = columns.filter { c in !long.contains(c) && needed[c]?() != false && rows.contains { $0[c] != nil } }
    func cell(_ s: String) -> String {
        each(flat(s)) { has("\\|_*`<>[]&@", $0) ? "\\\($0)" : String($0) }
            .replacingOccurrences(of: "://", with: "\\://", options: .literal)
    }
    if rows.isEmpty { out = "No records match.\n" } else {
        out = "| " + shown.map(cell).joined(separator: " | ") + " |\n|" + String(repeating: " --- |", count: shown.count) + "\n"
        for row in rows { out += "| " + shown.map { c in row[c] == nil ? "—" : cell(plain(row[c])) }.joined(separator: " | ") + " |\n" }
    }
}
if let path = options["output"] {
    let fd = open(path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0o600)   // a private file, and never in the place of another
    guard fd >= 0 else { stop("cannot create \(path): \(String(cString: strerror(errno)))") }
    let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    do { try file.write(contentsOf: Data(out.utf8)); try file.close() } catch { unlink(path); stop("cannot write \(path)") }   // ours: O_EXCL made it above
    say("wrote \(rows.count) rows to \(path)")
} else {
    do { try FileHandle.standardOutput.write(contentsOf: Data(out.utf8)) } catch { stop("cannot write the report to standard output") }
}
