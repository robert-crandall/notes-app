import Foundation

struct NoteItem: Identifiable, Hashable, Sendable {
    /// Vault-relative POSIX path, e.g. "Projects/Roadmap.md" or "_archive/Old Note.md"
    let id: String
    let relativePath: String
    let title: String
    let folderPath: String
    let isArchived: Bool
    let modifiedAt: Date
    let byteSize: Int64
    let wordCount: Int
    let lineCount: Int
    /// Cached plain content for instant in-memory search
    let content: String

    var pathComponents: [String] {
        relativePath.split(separator: "/").map(String.init)
    }

    var displayFolder: String {
        if isArchived {
            let stripped = relativePath.hasPrefix("_archive/")
                ? String(relativePath.dropFirst("_archive/".count))
                : relativePath
            let dir = (stripped as NSString).deletingLastPathComponent
            return dir.isEmpty ? "Archive" : "Archive / \(dir)"
        }
        return folderPath.isEmpty ? "Vault Root" : folderPath
    }

    /// Concise 2-line plain-text preview for the 3-pane note list.
    var previewSnippet: String {
        var lines: [String] = []
        let splitLines = content.split(maxSplits: 48, omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        var index = splitLines.startIndex

        // Skip leading YAML frontmatter block (`---` ... `---` or `...`)
        if index < splitLines.endIndex &&
            splitLines[index].trimmingCharacters(in: .whitespacesAndNewlines) == "---" {
            index = splitLines.index(after: index)
            while index < splitLines.endIndex {
                let marker = splitLines[index].trimmingCharacters(in: .whitespacesAndNewlines)
                index = splitLines.index(after: index)
                if marker == "---" || marker == "..." {
                    break
                }
            }
        }

        var scanned = 0
        while index < splitLines.endIndex && scanned < 24 && lines.count < 2 {
            let rawLine = splitLines[index]
            index = splitLines.index(after: index)
            scanned += 1
            let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { continue }
            if trimmed == "---" || trimmed == "***" { continue }
            // Strip leading markdown syntax markers for clean preview prose
            var cleaned = trimmed
            while cleaned.hasPrefix("#") {
                cleaned.removeFirst()
            }
            cleaned = cleaned.trimmingCharacters(in: .whitespaces)
            if cleaned.hasPrefix("- [ ] ") || cleaned.hasPrefix("- [x] ") || cleaned.hasPrefix("- [X] ") {
                cleaned = String(cleaned.dropFirst(6))
            } else if cleaned.hasPrefix("- ") || cleaned.hasPrefix("* ") || cleaned.hasPrefix("> ") {
                cleaned = String(cleaned.dropFirst(2))
            }
            if cleaned.isEmpty { continue }
            // Skip first line if it just repeats the note title
            if lines.isEmpty && cleaned.caseInsensitiveCompare(title) == .orderedSame {
                continue
            }
            lines.append(cleaned)
        }
        return lines.joined(separator: " ")
    }
}

enum NoteListSortOrder: String, CaseIterable, Identifiable {
    case modifiedNewest = "Modified (Newest)"
    case modifiedOldest = "Modified (Oldest)"
    case titleAscending = "Title (A–Z)"

    var id: String { rawValue }
}

struct NoteHeading: Identifiable, Hashable, Sendable {
    let id: Int
    let level: Int
    let text: String
    let index: Int
}

struct FolderNode: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let isArchiveRoot: Bool
    var subfolders: [FolderNode]
    var notes: [NoteItem]

    var totalNoteCount: Int {
        notes.count + subfolders.reduce(0) { $0 + $1.totalNoteCount }
    }
}

struct SearchResult: Identifiable, Hashable, Sendable {
    let id: String
    let note: NoteItem
    let score: Int
    let snippet: String
    let matchedLineNumber: Int?
    let matchKind: MatchKind

    enum MatchKind: String, Sendable {
        case title = "Title"
        case path = "Path"
        case content = "Content"
    }
}

struct GitStatusSummary: Sendable, Equatable {
    let isGitRepo: Bool
    let branch: String
    let modifiedCount: Int
    let untrackedCount: Int
    let aheadCount: Int
    let behindCount: Int
    let lastCommitRelative: String
    let lastCommitMessage: String
    let dirtyPaths: Set<String>

    var totalDirtyCount: Int { modifiedCount + untrackedCount }
    var isClean: Bool { totalDirtyCount == 0 }

    static let empty = GitStatusSummary(
        isGitRepo: false,
        branch: "",
        modifiedCount: 0,
        untrackedCount: 0,
        aheadCount: 0,
        behindCount: 0,
        lastCommitRelative: "",
        lastCommitMessage: "",
        dirtyPaths: []
    )
}

struct GitCommitDiff: Identifiable, Hashable, Sendable {
    let id: String
    let shortHash: String
    let message: String
    let author: String
    let relativeDate: String
    let diffText: String
    let isWorkingTree: Bool
}

struct ToastMessage: Identifiable, Equatable {
    let id = UUID()
    let text: String
    let undoLabel: String?
    let undoAction: (@MainActor () -> Void)?

    static func == (lhs: ToastMessage, rhs: ToastMessage) -> Bool {
        lhs.id == rhs.id && lhs.text == rhs.text && lhs.undoLabel == rhs.undoLabel
    }
}

struct ErrorBanner: Identifiable, Equatable {
    let id = UUID()
    let summary: String
    let details: String
    let retryAction: (@MainActor () -> Void)?

    static func == (lhs: ErrorBanner, rhs: ErrorBanner) -> Bool {
        lhs.id == rhs.id && lhs.summary == rhs.summary && lhs.details == rhs.details
    }
}

enum EditorSurfaceMode: String, CaseIterable, Identifiable {
    case wysiwyg = "Editor"
    case source = "Markdown"

    var id: String { rawValue }
}

enum InspectorTab: String, CaseIterable, Identifiable {
    case info = "Outline"
    case history = "History"

    var id: String { rawValue }
}

enum SidebarSection: String, CaseIterable, Identifiable {
    case notes = "Notes"
    case recent = "Recent"
    case archive = "Archive"

    var id: String { rawValue }
}

enum VaultMode: Equatable {
    case liveWritable(URL)
    case liveReadOnly(URL)
    case sandboxWritable(URL)

    var url: URL {
        switch self {
        case .liveWritable(let url), .liveReadOnly(let url), .sandboxWritable(let url):
            return url
        }
    }

    var isReadOnly: Bool {
        if case .liveReadOnly = self { return true }
        return false
    }

    var isLiveWritable: Bool {
        if case .liveWritable = self { return true }
        return false
    }

    var isSandbox: Bool {
        if case .sandboxWritable = self { return true }
        return false
    }

    var badgeTitle: String {
        switch self {
        case .liveWritable(let url): return url.lastPathComponent
        case .liveReadOnly(let url): return "\(url.lastPathComponent) · Read-Only"
        case .sandboxWritable: return "Sandbox"
        }
    }

    var modeDescription: String {
        switch self {
        case .liveWritable: return "Live · Writable"
        case .liveReadOnly: return "Live · Read-Only"
        case .sandboxWritable: return "Sandbox · Writable"
        }
    }
}
