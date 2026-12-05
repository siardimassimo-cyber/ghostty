import Foundation
import Testing
@testable import Ghostty

@MainActor
@Suite(.serialized)
struct SidenavHookServerTests {
    private let state = SidenavState()
    private let server: SidenavHookServer
    private let surface = UUID()

    init() {
        let path = (NSTemporaryDirectory() as NSString)
            .appendingPathComponent("gst-\(UUID().uuidString.prefix(8)).sock")
        server = SidenavHookServer(path: path, state: state)
    }

    private func send(_ line: String) throws {
        let path = try #require(server.socketPath)
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        defer { close(fd) }
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of: &addr.sun_path) { buf in
            buf.copyBytes(from: path.utf8)
            buf[path.utf8.count] = 0
        }
        let rc = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        #expect(rc == 0)
        _ = (line + "\n").withCString { write(fd, $0, strlen($0)) }
    }

    /// Waits for the server queue and the main-queue hop to deliver.
    private func status(until expected: SidenavState.ClaudeStatus?) async -> SidenavState.ClaudeStatus? {
        for _ in 0..<100 {
            if state.claudeStatus(for: [surface]) == expected { break }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return state.claudeStatus(for: [surface])
    }

    @Test func updatesAndHidesStatus() async throws {
        defer { server.stop() }
        try send(#"{"surface_id":"\#(surface)","status":"running","session_id":"s"}"#)
        #expect(await status(until: .running) == .running)
        try send(#"{"surface_id":"\#(surface)","status":"hidden"}"#)
        #expect(await status(until: nil) == nil)
    }

    @Test func ignoresMalformedLines() async throws {
        defer { server.stop() }
        try send("not json")
        try send(#"{"surface_id":"\#(surface)","status":"bogus"}"#)
        try send(#"{"surface_id":"\#(surface)","status":"idle"}"#)
        #expect(await status(until: .idle) == .idle)
    }

    @Test func clearsWhenProcessExits() async throws {
        defer { server.stop() }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sleep")
        process.arguments = ["30"]
        try process.run()
        try send(#"{"surface_id":"\#(surface)","status":"waiting","pid":\#(process.processIdentifier)}"#)
        #expect(await status(until: .waiting) == .waiting)
        process.terminate()
        #expect(await status(until: nil) == nil)
    }

    @Test func aggregatesMostUrgent() {
        let other = UUID()
        state.setClaudeStatus(.idle, surface: surface, pid: nil)
        state.setClaudeStatus(.waiting, surface: other, pid: nil)
        #expect(state.claudeStatus(for: [surface, other]) == .waiting)
        #expect(state.claudeStatus(for: [UUID()]) == nil)
        server.stop()
    }
}
