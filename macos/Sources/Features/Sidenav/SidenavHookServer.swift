import Foundation

/// Listens for Claude Code hook events from `ghostty-claude-hook` on a Unix socket. Each connection
/// carries one JSON line: `{"surface_id":"<uuid>","status":"idle|running|waiting|hidden","pid":123}`.
final class SidenavHookServer {
    static let socketEnv = "GHOSTTY_SIDENAV_SOCKET"
    static let surfaceEnv = "GHOSTTY_SIDENAV_SURFACE_ID"

    /// Started on first use, which is the first surface creation, so no surface misses the env vars.
    static let shared = SidenavHookServer(
        path: (NSTemporaryDirectory() as NSString).appendingPathComponent("ghostty-sidenav-\(getpid()).sock"),
        state: .shared)

    /// Nil when the socket could not be bound; the feature is then off and no env vars are injected.
    private(set) var socketPath: String?

    private let state: SidenavState
    private let queue = DispatchQueue(label: "com.mitchellh.ghostty.sidenav-hooks")
    private var listenSource: DispatchSourceRead?
    private var exitSources: [Int32: DispatchSourceProcess] = [:]

    struct Message: Decodable {
        let surface_id: UUID
        let status: String
        let pid: Int32?
    }

    init(path: String, state: SidenavState) {
        self.state = state
        let fd = Self.bind(path: path)
        guard fd >= 0 else { return }
        socketPath = path

        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        source.setEventHandler { [weak self] in self?.accept(fd) }
        source.setCancelHandler { close(fd) }
        source.resume()
        listenSource = source
    }

    func stop() {
        listenSource?.cancel()
        listenSource = nil
        if let socketPath { unlink(socketPath) }
        socketPath = nil
    }

    private static func bind(path: String) -> Int32 {
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let capacity = MemoryLayout.size(ofValue: addr.sun_path)
        guard path.utf8.count < capacity else { return -1 }
        withUnsafeMutableBytes(of: &addr.sun_path) { buf in
            buf.copyBytes(from: path.utf8)
            buf[path.utf8.count] = 0
        }

        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return -1 }
        unlink(path)
        let bound = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard bound == 0, chmod(path, 0o600) == 0, listen(fd, 16) == 0 else {
            close(fd)
            return -1
        }
        _ = fcntl(fd, F_SETFL, O_NONBLOCK)
        return fd
    }

    private func accept(_ listenFD: Int32) {
        while true {
            let fd = Darwin.accept(listenFD, nil, nil)
            guard fd >= 0 else { return }
            // The hook writes one small line then closes; a blocking read with a timeout is enough.
            var timeout = timeval(tv_sec: 1, tv_usec: 0)
            setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
            var nosigpipe: Int32 = 1
            setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &nosigpipe, socklen_t(MemoryLayout<Int32>.size))

            var data = Data()
            var buf = [UInt8](repeating: 0, count: 1024)
            while data.count < 1024, !data.contains(UInt8(ascii: "\n")) {
                let n = read(fd, &buf, buf.count)
                guard n > 0 else { break }
                data.append(buf, count: n)
            }
            close(fd)

            let line = data.prefix { $0 != UInt8(ascii: "\n") }
            if let message = try? JSONDecoder().decode(Message.self, from: line) {
                handle(message)
            }
        }
    }

    /// Runs on `queue`.
    private func handle(_ message: Message) {
        let status = SidenavState.ClaudeStatus(rawValue: message.status)
        guard status != nil || message.status == "hidden" else { return }
        if let pid = message.pid, status != nil { watchExit(of: pid) }

        DispatchQueue.main.async { [state] in
            state.setClaudeStatus(status, surface: message.surface_id, pid: message.pid)
        }
    }

    /// Clears a session whose Claude process died without sending SessionEnd (crash, kill -9).
    private func watchExit(of pid: Int32) {
        guard exitSources[pid] == nil else { return }
        let source = DispatchSource.makeProcessSource(identifier: pid, eventMask: .exit, queue: queue)
        source.setEventHandler { [weak self] in self?.processExited(pid) }
        exitSources[pid] = source
        source.resume()
        // The process may have exited before the source was armed.
        if kill(pid, 0) != 0, errno == ESRCH { processExited(pid) }
    }

    private func processExited(_ pid: Int32) {
        guard let source = exitSources.removeValue(forKey: pid) else { return }
        source.cancel()
        DispatchQueue.main.async { [state] in state.clearClaudeStatus(pid: pid) }
    }
}
