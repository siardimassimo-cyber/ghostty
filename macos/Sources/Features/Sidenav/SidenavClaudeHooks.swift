import Foundation

/// Registers the bundled `ghostty-claude-hook` script in Claude Code's settings.json.
enum SidenavClaudeHooks {
    static let scriptName = "ghostty-claude-hook"

    static let events = [
        "SessionStart", "SessionEnd", "UserPromptSubmit", "PreToolUse",
        "PostToolUse", "PermissionRequest", "Notification", "Stop",
    ]

    static var defaultSettingsURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/settings.json")
    }

    enum InstallError: LocalizedError {
        case notAnObject

        var errorDescription: String? {
            "The existing settings file is not a JSON object, so it was left untouched."
        }
    }

    /// Adds one hook entry per event and keeps every other setting and hook. Entries from an
    /// earlier install are replaced, so reinstalling after moving the app fixes the path.
    static func install(scriptPath: String, settingsURL: URL = defaultSettingsURL) throws {
        // Write through a symlink (dotfiles setups) instead of replacing it.
        let url = settingsURL.resolvingSymlinksInPath()

        var settings: [String: Any] = [:]
        if FileManager.default.fileExists(atPath: url.path) {
            let data = try Data(contentsOf: url)
            if !data.isEmpty {
                guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                    throw InstallError.notAnObject
                }
                settings = object
            }
        }

        // /bin/sh so a lost exec bit in the bundle does not matter; quoted for spaces in the path.
        let quoted = "'" + scriptPath.replacingOccurrences(of: "'", with: "'\\''") + "'"
        let entry: [String: Any] = [
            "hooks": [["type": "command", "command": "/bin/sh \(quoted)", "timeout": 5]],
        ]

        var hooks = settings["hooks"] as? [String: Any] ?? [:]
        for event in events {
            let existing = (hooks[event] as? [Any] ?? []).compactMap(withoutOurs)
            hooks[event] = existing + [entry]
        }
        settings["hooks"] = hooks

        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let out = try JSONSerialization.data(
            withJSONObject: settings, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        try out.write(to: url, options: .atomic)
    }

    /// The matcher group minus our hook commands; nil when only ours were in it.
    private static func withoutOurs(_ matcherGroup: Any) -> Any? {
        guard var group = matcherGroup as? [String: Any],
              let hooks = group["hooks"] as? [Any] else { return matcherGroup }
        let kept = hooks.filter {
            (($0 as? [String: Any])?["command"] as? String)?.contains(scriptName) != true
        }
        if kept.count == hooks.count { return matcherGroup }
        if kept.isEmpty { return nil }
        group["hooks"] = kept
        return group
    }
}
