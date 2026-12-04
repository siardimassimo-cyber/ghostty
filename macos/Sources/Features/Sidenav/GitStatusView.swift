import SwiftUI

extension SidenavExtension {
    static let gitStatus = SidenavExtension(id: "git", title: "Git") { controller in
        AnyView(GitStatusView(pwd: controller?.sidenavPwd))
    }
}

struct GitStatus: Equatable {
    struct Entry: Hashable {
        let code: String
        let path: String

        private var parts: [Substring] { path.split(separator: "/") }
        var name: String { (parts.last.map(String.init) ?? path) + (path.hasSuffix("/") ? "/" : "") }
        var folder: String { parts.dropLast().joined(separator: "/") }
    }

    var branch = "HEAD"
    var ahead = 0
    var behind = 0
    var entries: [Entry] = []

    /// Parses `git status --porcelain=v1 --branch -z`.
    init(porcelain: String) {
        var records = porcelain.split(separator: "\0")[...]
        if let head = records.first, head.hasPrefix("## ") {
            records.removeFirst()
            var info = String(head.dropFirst(3))
            if let bracket = info.range(of: " [") {
                for part in info[bracket.upperBound...].dropLast().split(separator: ",") {
                    let words = part.split(separator: " ")
                    guard words.count == 2, let count = Int(words[1]) else { continue }
                    if words[0] == "ahead" { ahead = count }
                    if words[0] == "behind" { behind = count }
                }
                info = String(info[..<bracket.lowerBound])
            }
            info = info.replacingOccurrences(of: "No commits yet on ", with: "")
            branch = info.components(separatedBy: "...")[0]
        }
        while let record = records.popFirst() {
            guard record.count > 3 else { continue }
            let code = record.prefix(2)
            // Renames and copies are followed by a record holding the original path.
            if code.contains("R") || code.contains("C") { _ = records.popFirst() }
            entries.append(Entry(code: code.trimmingCharacters(in: .whitespaces), path: String(record.dropFirst(3))))
        }
    }
}

struct GitStatusView: View {
    let pwd: String?

    private enum Snapshot: Equatable {
        case loading
        case unavailable(String)
        case status(GitStatus)
    }

    @State private var snapshot = Snapshot.loading

    var body: some View {
        Group {
            switch snapshot {
            case .loading:
                ProgressView().controlSize(.small).padding(16)
            case .unavailable(let message):
                Text(message)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 6)
            case .status(let status):
                content(status)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .task(id: pwd) {
            snapshot = .loading
            guard let pwd else {
                snapshot = .unavailable("No working directory")
                return
            }
            while !Task.isCancelled {
                snapshot = await Self.load(pwd)
                try? await Task.sleep(nanoseconds: 3_000_000_000)
            }
        }
    }

    private func content(_ status: GitStatus) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: "arrow.triangle.branch")
                Text(status.branch)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 0)
                if status.ahead > 0 { Text("↑\(status.ahead)").accessibilityLabel("\(status.ahead) ahead") }
                if status.behind > 0 { Text("↓\(status.behind)").accessibilityLabel("\(status.behind) behind") }
            }
            .font(.callout.weight(.medium))
            .padding(.horizontal, 16)
            .padding(.vertical, 6)

            if status.entries.isEmpty {
                Text("Working tree clean")
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 16)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(status.entries, id: \.self) { entry in
                            HStack(spacing: 8) {
                                Text(entry.code)
                                    .font(.system(.caption, design: .monospaced).weight(.semibold))
                                    .foregroundStyle(Self.color(entry.code))
                                    .frame(width: 18, alignment: .leading)
                                Text(entry.name) + Text(entry.folder.isEmpty ? "" : "  " + entry.folder).foregroundColor(.secondary)
                            }
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .font(.callout)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 3)
                            .help(entry.path)
                        }
                    }
                }
            }
        }
    }

    private static func color(_ code: String) -> Color {
        if code.contains("?") { return .secondary }
        if code.contains("U") || code.contains("D") { return .red }
        if code.contains("A") { return .green }
        return .orange
    }

    private static func load(_ pwd: String) async -> Snapshot {
        await Task.detached {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
            process.arguments = ["--no-optional-locks", "-C", pwd, "status", "--porcelain=v1", "--branch", "-z"]
            let output = Pipe()
            process.standardOutput = output
            process.standardError = FileHandle.nullDevice
            do { try process.run() } catch { return .unavailable("git is not available") }
            let data = output.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { return .unavailable("Not a git repository") }
            return .status(GitStatus(porcelain: String(decoding: data, as: UTF8.self)))
        }.value
    }
}
