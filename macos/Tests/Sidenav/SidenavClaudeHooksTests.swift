import Foundation
import Testing
@testable import Ghostty

struct SidenavClaudeHooksTests {
    private let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("claude-hooks-\(UUID().uuidString)/settings.json")
    private let script = "/Applications/Ghostty Sidenav.app/Contents/Resources/ghostty-claude-hook"

    private func settings() throws -> [String: Any] {
        try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
    }

    private func commands(_ event: String) throws -> [String] {
        let hooks = try #require(settings()["hooks"] as? [String: Any])
        let groups = try #require(hooks[event] as? [[String: Any]])
        return groups.flatMap { ($0["hooks"] as? [[String: Any]] ?? []).compactMap { $0["command"] as? String } }
    }

    @Test func createsSettingsWithEveryEvent() throws {
        try SidenavClaudeHooks.install(scriptPath: script, settingsURL: url)
        for event in SidenavClaudeHooks.events {
            #expect(try commands(event) == ["/bin/sh '\(script)'"])
        }
    }

    @Test func keepsOtherSettingsAndIsIdempotent() throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let existing = """
        {"model":"sonnet","hooks":{"Stop":[{"hooks":[
          {"type":"command","command":"other-tool"},
          {"type":"command","command":"/old/path/ghostty-claude-hook"}]}]}}
        """
        try Data(existing.utf8).write(to: url)

        try SidenavClaudeHooks.install(scriptPath: script, settingsURL: url)
        try SidenavClaudeHooks.install(scriptPath: script, settingsURL: url)

        #expect(try settings()["model"] as? String == "sonnet")
        #expect(try commands("Stop") == ["other-tool", "/bin/sh '\(script)'"])
    }

    @Test func leavesInvalidSettingsUntouched() throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("[1, 2]".utf8).write(to: url)

        #expect(throws: SidenavClaudeHooks.InstallError.self) {
            try SidenavClaudeHooks.install(scriptPath: script, settingsURL: url)
        }
        #expect(try String(contentsOf: url, encoding: .utf8) == "[1, 2]")
    }
}
