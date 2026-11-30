import Foundation

/// Local socket the `docstudy-mcp` helper talks to, so Claude can use DocStudy while it runs.
///
/// One JSON request per line: `{"tool": "...", "arguments": {...}}`, answered with one line
/// `{"ok": true, "text": "..."}`. The socket lives in Application Support and is readable only
/// by the current user (mode 0600); nothing listens on the network.
final class AgentServer: @unchecked Sendable {
    static let socketPath = Paths.appSupport.appendingPathComponent("docstudy.sock").path

    private let handle: @Sendable (String, [String: Any]) async -> (ok: Bool, text: String)
    private var listenFD: Int32 = -1

    init(handle: @escaping @Sendable (String, [String: Any]) async -> (ok: Bool, text: String)) {
        self.handle = handle
    }

    func start() {
        let path = Self.socketPath
        unlink(path)
        listenFD = socket(AF_UNIX, SOCK_STREAM, 0)
        guard listenFD >= 0 else { NSLog("DocStudy: agent socket failed"); return }

        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let capacity = MemoryLayout.size(ofValue: address.sun_path)
        guard path.utf8.count < capacity else { NSLog("DocStudy: socket path too long"); return }
        withUnsafeMutablePointer(to: &address.sun_path) { pointer in
            pointer.withMemoryRebound(to: CChar.self, capacity: capacity) { _ = strncpy($0, path, capacity - 1) }
        }
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(listenFD, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard bound == 0, listen(listenFD, 8) == 0 else {
            NSLog("DocStudy: agent socket bind/listen failed: \(String(cString: strerror(errno)))")
            close(listenFD)
            return
        }
        chmod(path, 0o600)

        let fd = listenFD
        Thread.detachNewThread { [self] in
            while true {
                let client = accept(fd, nil, nil)
                if client < 0 { if errno == EINTR { continue } else { break } }
                Thread.detachNewThread { [self] in serve(client) }
            }
        }
    }

    /// Reads request lines until the client hangs up; answers each one.
    private func serve(_ fd: Int32) {
        defer { close(fd) }
        var buffer = Data()
        var chunk = [UInt8](repeating: 0, count: 65536)
        while true {
            let n = read(fd, &chunk, chunk.count)
            if n <= 0 { return }
            buffer.append(contentsOf: chunk[0..<n])
            while let newline = buffer.firstIndex(of: 0x0A) {
                let line = buffer[buffer.startIndex..<newline]
                buffer.removeSubrange(buffer.startIndex...newline)
                let reply = answer(Data(line))
                var out = (try? JSONSerialization.data(withJSONObject: ["ok": reply.ok, "text": reply.text])) ?? Data()
                out.append(0x0A)
                out.withUnsafeBytes { _ = write(fd, $0.baseAddress, out.count) }
            }
        }
    }

    private func answer(_ line: Data) -> (ok: Bool, text: String) {
        guard let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
              let tool = object["tool"] as? String else { return (false, "Malformed request") }
        let arguments = object["arguments"] as? [String: Any] ?? [:]
        // Run on the main actor and wait for the result on this socket thread.
        let semaphore = DispatchSemaphore(value: 0)
        let box = ResultBox()
        let handle = self.handle
        Task { @MainActor in
            box.value = await handle(tool, arguments)
            semaphore.signal()
        }
        if semaphore.wait(timeout: .now() + 60) == .timedOut { return (false, "DocStudy took too long to answer") }
        return box.value ?? (false, "No answer")
    }

    private final class ResultBox: @unchecked Sendable { var value: (ok: Bool, text: String)? }
}
