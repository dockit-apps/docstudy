// docstudy-mcp: an MCP server (stdio, JSON-RPC 2.0) that lets Claude use DocStudy.
//
// Claude Desktop starts this program and talks to it over stdin/stdout. Every tool call is
// forwarded to the running DocStudy app over its local socket, so only the app needs access to
// Calendar and Reminders and only the app writes its files. If DocStudy isn't running, it is
// started in the background.
import Foundation

let socketPath = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    .appendingPathComponent("DocStudy/docstudy.sock").path
let appBundleID = "local.docstudy"

func log(_ message: String) {
    FileHandle.standardError.write(("docstudy-mcp: " + message + "\n").data(using: .utf8)!)
}

// MARK: Tools

func tool(_ name: String, _ description: String, _ properties: [String: Any] = [:], required: [String] = []) -> [String: Any] {
    ["name": name, "description": description,
     "inputSchema": ["type": "object", "properties": properties, "required": required]]
}

let text = ["type": "string"]
let number = ["type": "number"]
let boolean = ["type": "boolean"]
func described(_ base: [String: String], _ description: String) -> [String: Any] { base.merging(["description": description]) { $1 } }

let dateHint = "Local date \"2026-12-01\" or date and time \"2026-12-01T18:00\"."

let tools: [[String: Any]] = [
    tool("get_overview", "What's going on now: the running or next study block with its tasks, today's calendar, overdue tasks and tasks due soon. Start here."),
    tool("list_semesters", "All semesters with dates, which one is current and their modules."),
    tool("list_modules", "Modules (courses) with semester, ECTS, open task count, average and folders.",
         ["include_archived": described(boolean, "Also list archived modules.")]),
    tool("list_tasks", "Tasks (to-dos) of one module or all modules, ordered by due date.",
         ["module": described(text, "Module name, code or id. Omit for all modules."),
          "include_completed": described(boolean, "Also list completed tasks."),
          "limit": described(number, "Maximum number of tasks (default 100).")]),
    tool("add_task", "Add a task to a module (saved in Apple Reminders).",
         ["module": described(text, "Module name, code or id."),
          "title": described(text, "What to do."),
          "due": described(text, "Optional due date. " + dateHint),
          "priority": described(text, "Optional: high, medium or low."),
          "notes": described(text, "Optional notes.")],
         required: ["module", "title"]),
    tool("complete_task", "Check off a task (or reopen it with done=false). Tasks checked off during a running study block are logged in that block.",
         ["task_id": described(text, "Task id from list_tasks or get_overview."),
          "done": described(boolean, "true to check off (default), false to reopen.")],
         required: ["task_id"]),
    tool("list_study_blocks", "Study blocks in a date range (default: today and the next 14 days), with modules, tasks done and Pomodoros.",
         ["from": described(text, dateHint), "to": described(text, dateHint),
          "module": described(text, "Only blocks of this module.")]),
    tool("get_study_block", "One study block: details, the tasks up next in its modules, what was done, reflection and rating.",
         ["block_id": described(text, "Block id from list_study_blocks.")], required: ["block_id"]),
    tool("create_study_block", "Plan a study block in the calendar for one or more modules. Saved in DocStudy's default calendar.",
         ["modules": ["type": "array", "items": text, "description": "Module names, codes or ids."],
          "start": described(text, "Start. A date without time makes an all-day block. " + dateHint),
          "end": described(text, "Optional end. " + dateHint),
          "duration_minutes": described(number, "Optional length instead of end (default 90)."),
          "title": described(text, "Optional title (default \"Study: <modules>\")."),
          "notes": described(text, "Optional goal for the block."),
          "location": described(text, "Optional location."),
          "all_day": described(boolean, "All-day block without a fixed time."),
          "repeat_weekly_until": described(text, "Optional: repeat every week until this date.")],
         required: ["modules", "start"]),
    tool("list_events", "All calendar entries (not only study blocks) in a date range (default: next 7 days).",
         ["from": described(text, dateHint), "to": described(text, dateHint)]),
    tool("list_grades", "Grades. With a module: its graded parts, weights, average, final grade and the average still needed to pass. Without: every semester with average and ECTS.",
         ["module": described(text, "Module name, code or id. Omit for the overview.")]),
    tool("add_grade", "Add a graded part (exam, project…) to a module.",
         ["module": described(text, "Module name, code or id."),
          "title": described(text, "Name of the part, e.g. \"Exam 1\"."),
          "weight_percent": described(number, "Share of the final grade in percent."),
          "grade": described(number, "Optional grade, if known."),
          "counts": described(boolean, "false to keep the grade visible but leave it out of the final grade (default true)."),
          "date": described(text, "Optional date. " + dateHint)],
         required: ["module", "title", "weight_percent"]),
    tool("update_grade", "Change a graded part of a module: enter or change its grade, weight, title or whether it counts.",
         ["module": described(text, "Module name, code or id."),
          "part": described(text, "Title or id of the part."),
          "grade": described(number, "New grade."),
          "weight_percent": described(number, "New weight in percent."),
          "counts": described(boolean, "Whether it counts towards the final grade."),
          "new_title": described(text, "New name.")],
         required: ["module", "part"]),
]

// MARK: Talking to the app

final class AppConnection {
    private var fd: Int32 = -1
    private var pending = Data()

    private func connect() -> Bool {
        let s = socket(AF_UNIX, SOCK_STREAM, 0)
        guard s >= 0 else { return false }
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let capacity = MemoryLayout.size(ofValue: address.sun_path)
        withUnsafeMutablePointer(to: &address.sun_path) { pointer in
            pointer.withMemoryRebound(to: CChar.self, capacity: capacity) { _ = strncpy($0, socketPath, capacity - 1) }
        }
        let result = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.connect(s, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        if result != 0 { close(s); return false }
        fd = s
        pending = Data()
        return true
    }

    /// Connects, starting DocStudy in the background if needed.
    private func ensureConnected() throws {
        if fd >= 0 { return }
        if connect() { return }
        log("DocStudy isn't running; starting it")
        let open = Process()
        open.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        open.arguments = ["-g", "-b", appBundleID]
        try? open.run()
        open.waitUntilExit()
        for _ in 0..<40 {
            Thread.sleep(forTimeInterval: 0.5)
            if connect() { return }
        }
        throw NSError(domain: "docstudy-mcp", code: 1, userInfo: [NSLocalizedDescriptionKey:
            "Couldn't reach DocStudy. Open the DocStudy app and try again."])
    }

    func call(_ tool: String, _ arguments: [String: Any]) throws -> (ok: Bool, text: String) {
        for attempt in 0..<2 {
            try ensureConnected()
            var request = try JSONSerialization.data(withJSONObject: ["tool": tool, "arguments": arguments])
            request.append(0x0A)
            let written = request.withUnsafeBytes { write(fd, $0.baseAddress, request.count) }
            if written == request.count, let line = readLine() {
                let reply = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any] ?? [:]
                return (reply["ok"] as? Bool ?? false, reply["text"] as? String ?? "No answer from DocStudy")
            }
            // The app was restarted: reconnect once.
            close(fd)
            fd = -1
            if attempt == 1 { break }
        }
        throw NSError(domain: "docstudy-mcp", code: 2, userInfo: [NSLocalizedDescriptionKey: "Lost the connection to DocStudy."])
    }

    private func readLine() -> Data? {
        var chunk = [UInt8](repeating: 0, count: 65536)
        while true {
            if let newline = pending.firstIndex(of: 0x0A) {
                let line = pending[pending.startIndex..<newline]
                pending.removeSubrange(pending.startIndex...newline)
                return Data(line)
            }
            let n = read(fd, &chunk, chunk.count)
            if n <= 0 { return nil }
            pending.append(contentsOf: chunk[0..<n])
        }
    }
}

// MARK: JSON-RPC over stdio

let connection = AppConnection()
let supportedVersions = ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"]

func send(_ message: [String: Any]) {
    guard var data = try? JSONSerialization.data(withJSONObject: message) else { return }
    data.append(0x0A)
    FileHandle.standardOutput.write(data)
}

func reply(_ id: Any, result: [String: Any]) { send(["jsonrpc": "2.0", "id": id, "result": result]) }
func fail(_ id: Any, code: Int, _ message: String) { send(["jsonrpc": "2.0", "id": id, "error": ["code": code, "message": message]]) }

while let line = Swift.readLine(strippingNewline: true) {
    guard !line.isEmpty,
          let message = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any],
          let method = message["method"] as? String else { continue }
    // Notifications (no id) need no answer.
    guard let id = message["id"] else { continue }
    let params = message["params"] as? [String: Any] ?? [:]

    switch method {
    case "initialize":
        let requested = params["protocolVersion"] as? String ?? supportedVersions[0]
        reply(id, result: [
            "protocolVersion": supportedVersions.contains(requested) ? requested : supportedVersions[0],
            "capabilities": ["tools": [:]],
            "serverInfo": ["name": "docstudy", "version": "0.1.0"],
            "instructions": "DocStudy is the user's study planner: modules (courses) per semester, tasks per module, study blocks in the calendar, and grades. Use get_overview first. Dates are local time.",
        ])
    case "ping":
        reply(id, result: [:])
    case "tools/list":
        reply(id, result: ["tools": tools])
    case "tools/call":
        guard let name = params["name"] as? String else { fail(id, code: -32602, "Missing tool name"); continue }
        let arguments = params["arguments"] as? [String: Any] ?? [:]
        do {
            let answer = try connection.call(name, arguments)
            reply(id, result: ["content": [["type": "text", "text": answer.text]], "isError": !answer.ok])
        } catch {
            reply(id, result: ["content": [["type": "text", "text": error.localizedDescription]], "isError": true])
        }
    default:
        fail(id, code: -32601, "Method not found: \(method)")
    }
}
