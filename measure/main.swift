// Smallest server for the measurement of #16: initialize, tools/list, one tool that starts a worker with posix_spawn.
// It never sends a request to Codex; `streamCodex` is only referenced, so that it has to compile and link.
import Darwin
import Foundation

let argv = CommandLine.arguments
if argv.count == 3, argv[1] == "--worker" {
    let beat = argv[2]
    for n in 0..<120 {
        try? "\(getpid()) \(getsid(0)) \(getppid()) \(n)\n".write(toFile: beat, atomically: true, encoding: .utf8)
        usleep(250_000)
    }
    exit(0)
}
// Can this process read and write in the project? Used on a real Mac, where Documents and Desktop are protected.
func place(_ who: String) -> String {
    let read: String
    do { read = try String(contentsOfFile: "hello.txt", encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines) == "hello" ? "yes" : "NO (other text)" }
    catch { read = "NO (\((error as NSError).code))" }
    var write = "yes"
    do { try who.write(toFile: "written-by-\(who).txt", atomically: false, encoding: .utf8) }
    catch { write = "NO (\((error as NSError).code))" }
    return "\(who) read=\(read) write=\(write)\n"
}
func log(_ line: String) {
    guard let path = ProcessInfo.processInfo.environment["MEASURE_LOG"], let out = fopen(path, "a") else { return }
    fputs(line, out)
    fclose(out)
}
if argv.count == 2, argv[1] == "--late" {   // a worker that uses the project after the server is gone
    for _ in 0..<240 where getppid() != 1 { usleep(250_000) }
    log(place("worker"))
    exit(0)
}
if argv.count == 2, argv[1] == "--never" {
    var auth = (try? loadAuthRaw()) ?? [:]
    try? refreshIfNeeded(&auth)
    _ = buildRequestBody
    _ = streamCodex
    exit(0)
}

func startWorker(_ words: [String]) -> Int32 {
    var attr: posix_spawnattr_t? = nil
    posix_spawnattr_init(&attr)
    posix_spawnattr_setflags(&attr, Int16(POSIX_SPAWN_SETSID | POSIX_SPAWN_CLOEXEC_DEFAULT))
    var files: posix_spawn_file_actions_t? = nil
    posix_spawn_file_actions_init(&files)
    posix_spawn_file_actions_addopen(&files, 0, "/dev/null", O_RDONLY, 0)
    posix_spawn_file_actions_addopen(&files, 1, "/dev/null", O_WRONLY, 0)
    posix_spawn_file_actions_addopen(&files, 2, "/dev/null", O_WRONLY, 0)
    var pid: pid_t = 0
    let me = Bundle.main.executablePath ?? argv[0]
    let args: [UnsafeMutablePointer<CChar>?] = ([me] + words).map { strdup($0) } + [nil]
    let rc = posix_spawn(&pid, me, &files, &attr, args, environ)
    return rc == 0 ? pid : -rc
}

func reply(_ id: Any, _ result: [String: Any]) {
    let data = try! JSONSerialization.data(withJSONObject: ["jsonrpc": "2.0", "id": id, "result": result])
    FileHandle.standardOutput.write(data + Data("\n".utf8))
}
while let line = readLine() {
    guard let message = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
          let method = message["method"] as? String, let id = message["id"] else { continue }
    switch method {
    case "initialize":
        if ProcessInfo.processInfo.environment["MEASURE_LOG"] != nil {
            log(place("server"))
            _ = startWorker(["--late"])
        }
        reply(id, ["protocolVersion": "2025-11-25", "capabilities": ["tools": [String: Any]()],
                   "serverInfo": ["name": "measure", "version": "0"]])
    case "tools/list":
        reply(id, ["tools": [["name": "start", "description": "start a worker", "inputSchema": ["type": "object"]]]])
    case "tools/call":
        let arguments = (message["params"] as? [String: Any])?["arguments"] as? [String: Any]
        let pid = startWorker(["--worker", arguments?["beat"] as? String ?? "/tmp/beat"])
        reply(id, ["content": [["type": "text", "text": "\(pid)"]]])
    default:
        reply(id, [:])
    }
}
