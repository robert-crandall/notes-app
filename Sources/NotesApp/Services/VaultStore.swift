import Foundation
import AppKit
import Observation

@MainActor
@Observable
final class VaultStore {
    static var defaultLiveVaultURL: URL {
        if let envPath = ProcessInfo.processInfo.environment["NOTES_VAULT_PATH"], !envPath.isEmpty {
            return URL(fileURLWithPath: (envPath as NSString).expandingTildeInPath)
        }
        if let saved = UserDefaults.standard.string(forKey: "notesapp.vaultPath"), !saved.isEmpty {
            return URL(fileURLWithPath: saved)
        }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Notes")
    }
    static let defaultSandboxURL = URL(fileURLWithPath: "/tmp/notes-app-sandbox-vault")

    var vaultMode: VaultMode
    var allNotes: [NoteItem] = []
    var rootFolders: [FolderNode] = []
    var rootLooseNotes: [NoteItem] = []
    var archivedNotes: [NoteItem] = []
    var recentNotes: [NoteItem] = []

    var selectedNoteID: String?
    var editorText: String = ""
    var editorSurfaceMode: EditorSurfaceMode = .wysiwyg
    var editorLoadGeneration: Int = 0
    var editorZoom: Double = 1.0 {
        didSet { UserDefaults.standard.set(editorZoom, forKey: "notesapp.editorZoom") }
    }
    var sidebarSection: SidebarSection = .notes
    var expandedFolders: Set<String> = []

    var showSidebar: Bool = true {
        didSet { UserDefaults.standard.set(showSidebar, forKey: "notesapp.showSidebar") }
    }
    var useThreePaneLayout: Bool = false {
        didSet { UserDefaults.standard.set(useThreePaneLayout, forKey: "notesapp.useThreePaneLayout") }
    }
    var selectedFolderPath: String? = nil
    var noteListSortOrder: NoteListSortOrder = .modifiedNewest {
        didSet { UserDefaults.standard.set(noteListSortOrder.rawValue, forKey: "notesapp.noteListSortOrder") }
    }
    var showInspector: Bool = false {
        didSet { UserDefaults.standard.set(showInspector, forKey: "notesapp.showInspector") }
    }
    var inspectorTab: InspectorTab = .info
    var showQuickSwitcher: Bool = false
    var showRenamePrompt: Bool = false
    var themeStyle: AppThemeStyle = .quietStudio {
        didSet { UserDefaults.standard.set(themeStyle.rawValue, forKey: "notesapp.themeStyle") }
    }
    var themeMode: AppThemeMode = .system {
        didSet { UserDefaults.standard.set(themeMode.rawValue, forKey: "notesapp.themeMode") }
    }

    var headings: [NoteHeading] = []
    var liveWordCount: Int = 0
    var liveLineCount: Int = 0
    var externalChangeDetected: Bool = false

    var gitStatus: GitStatusSummary = .empty
    var noteHistory: [GitCommitDiff] = []
    var isLoadingHistory: Bool = false
    var isSyncing: Bool = false
    var isSwitchingVault: Bool = false

    var toast: ToastMessage?
    var errorBanner: ErrorBanner?

    let editorController = EditorBridgeController()
    private let gitService = GitService()
    private var vaultWatcher: VaultWatcher?
    private var lastInternalWriteAt: Date = .distantPast
    private var saveTask: Task<Void, Never>?
    private var toastDismissTask: Task<Void, Never>?
    private var historyTask: Task<Void, Never>?

    var selectedNote: NoteItem? {
        guard let id = selectedNoteID else { return nil }
        return allNotes.first { $0.id == id }
    }

    var activeNoteCount: Int {
        allNotes.count - archivedNotes.count
    }

    var isThreePaneVisible: Bool {
        showSidebar && useThreePaneLayout
    }

    func toggleThreePaneLayout() {
        if showSidebar {
            useThreePaneLayout.toggle()
        } else {
            useThreePaneLayout = true
            showSidebar = true
        }
    }

    var notesForMiddlePane: [NoteItem] {
        let base: [NoteItem]
        switch sidebarSection {
        case .notes:
            let active = allNotes.filter { !$0.isArchived }
            if let folder = selectedFolderPath, !folder.isEmpty {
                let prefix = folder + "/"
                base = active.filter { $0.folderPath == folder || $0.folderPath.hasPrefix(prefix) }
            } else {
                base = active
            }
        case .recent:
            base = recentNotes
        case .archive:
            base = allNotes.filter(\.isArchived)
        }

        switch noteListSortOrder {
        case .modifiedNewest:
            return base.sorted { $0.modifiedAt > $1.modifiedAt }
        case .modifiedOldest:
            return base.sorted { $0.modifiedAt < $1.modifiedAt }
        case .titleAscending:
            return base.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        }
    }

    init(initialMode: VaultMode? = nil) {
        if let initialMode {
            self.vaultMode = initialMode
        } else {
            self.vaultMode = .liveWritable(Self.defaultLiveVaultURL)
        }
        let defaults = UserDefaults.standard
        if let rawStyle = defaults.string(forKey: "notesapp.themeStyle"),
           let style = AppThemeStyle(rawValue: rawStyle) {
            self.themeStyle = style
        }
        if let rawMode = defaults.string(forKey: "notesapp.themeMode"),
           let mode = AppThemeMode(rawValue: rawMode) {
            self.themeMode = mode
        }
        let savedZoom = defaults.double(forKey: "notesapp.editorZoom")
        if savedZoom >= 0.8 && savedZoom <= 1.5 {
            self.editorZoom = savedZoom
        }
        if defaults.object(forKey: "notesapp.showSidebar") != nil {
            self.showSidebar = defaults.bool(forKey: "notesapp.showSidebar")
        }
        if defaults.object(forKey: "notesapp.useThreePaneLayout") != nil {
            self.useThreePaneLayout = defaults.bool(forKey: "notesapp.useThreePaneLayout")
        }
        if let rawSort = defaults.string(forKey: "notesapp.noteListSortOrder"),
           let sort = NoteListSortOrder(rawValue: rawSort) {
            self.noteListSortOrder = sort
        }
        if defaults.object(forKey: "notesapp.showInspector") != nil {
            self.showInspector = defaults.bool(forKey: "notesapp.showInspector")
        }
        reloadVault()
        startWatchingVault()
    }

    private func startWatchingVault() {
        vaultWatcher?.stop()
        let rootPath = vaultMode.url.path
        vaultWatcher = VaultWatcher(url: vaultMode.url) { [weak self] changedPaths in
            Task { @MainActor [weak self] in
                self?.handleExternalFileEvents(changedPaths, rootPath: rootPath)
            }
        }
    }

    private func handleExternalFileEvents(_ paths: [String], rootPath: String) {
        // Ignore FSEvents echoes from our own saves within the last second
        if Date().timeIntervalSince(lastInternalWriteAt) < 1.0 { return }

        if let currentID = selectedNoteID {
            let currentFullPath = vaultMode.url.appendingPathComponent(currentID).path
            if paths.contains(currentFullPath) {
                let diskContent = try? String(contentsOfFile: currentFullPath, encoding: .utf8)
                if let diskContent, diskContent != editorText {
                    externalChangeDetected = true
                }
            }
        }
        refreshGitStatus()
    }

    func reloadSelectedNoteFromDisk() {
        guard let currentID = selectedNoteID else { return }
        let fileURL = vaultMode.url.appendingPathComponent(currentID)
        guard let diskContent = try? String(contentsOf: fileURL, encoding: .utf8) else { return }
        externalChangeDetected = false
        editorText = diskContent
        editorLoadGeneration += 1
        reloadVault()
        showToast("Reloaded note from disk")
    }

    // MARK: - Vault Loading & Indexing

    func reloadVault() {
        let rootURL = vaultMode.url
        let fm = FileManager.default

        let ignoredTopLevel: Set<String> = [".git", ".obsidian", ".obsidian.mobile", ".DS_Store"]
        var loaded: [NoteItem] = []

        if let enumerator = fm.enumerator(
            at: rootURL,
            includingPropertiesForKeys: [.isRegularFileKey, .contentModificationDateKey, .fileSizeKey, .isDirectoryKey],
            options: [.skipsPackageDescendants]
        ) {
            for case let fileURL as URL in enumerator {
                let rel = fileURL.path.replacingOccurrences(of: rootURL.path + "/", with: "")
                let firstComponent = rel.split(separator: "/").first.map(String.init) ?? ""
                if ignoredTopLevel.contains(firstComponent) {
                    enumerator.skipDescendants()
                    continue
                }

                guard fileURL.pathExtension.lowercased() == "md" else { continue }
                guard let values = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .contentModificationDateKey, .fileSizeKey]),
                      values.isRegularFile == true else { continue }

                let content = (try? String(contentsOf: fileURL, encoding: .utf8)) ?? ""
                let isArchived = rel.hasPrefix("_archive/")
                let dir = (rel as NSString).deletingLastPathComponent
                let title = fileURL.deletingPathExtension().lastPathComponent
                let words = content.split(whereSeparator: \.isWhitespace).count
                let lines = content.isEmpty ? 0 : content.components(separatedBy: .newlines).count

                loaded.append(NoteItem(
                    id: rel,
                    relativePath: rel,
                    title: title,
                    folderPath: dir,
                    isArchived: isArchived,
                    modifiedAt: values.contentModificationDate ?? .distantPast,
                    byteSize: Int64(values.fileSize ?? content.utf8.count),
                    wordCount: words,
                    lineCount: lines,
                    content: content,
                    previewSnippet: NoteItem.makePreviewSnippet(content: content, title: title)
                ))
            }
        }

        allNotes = loaded.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        archivedNotes = allNotes.filter(\.isArchived)
            .sorted { $0.modifiedAt > $1.modifiedAt }
        recentNotes = Array(
            allNotes.filter { !$0.isArchived }
                .sorted { $0.modifiedAt > $1.modifiedAt }
                .prefix(40)
        )

        buildFolderTree()

        if let folder = selectedFolderPath, !folder.isEmpty {
            let prefix = folder + "/"
            let folderStillExists = allNotes.contains { note in
                !note.isArchived && (note.folderPath == folder || note.folderPath.hasPrefix(prefix))
            }
            if !folderStillExists {
                selectedFolderPath = nil
            }
        }

        // Preserve selection if still valid, otherwise select first sensible note
        if let currentID = selectedNoteID, let match = allNotes.first(where: { $0.id == currentID }) {
            editorText = match.content
            liveWordCount = match.wordCount
            liveLineCount = match.lineCount
            editorLoadGeneration += 1
        } else if let firstRecent = recentNotes.first {
            selectNote(firstRecent)
        } else if let firstAny = allNotes.first {
            selectNote(firstAny)
        } else {
            selectedNoteID = nil
            editorText = ""
            headings = []
            liveWordCount = 0
            liveLineCount = 0
        }

        refreshGitStatus()
        if showInspector && inspectorTab == .history {
            refreshSelectedNoteHistory()
        }
    }

    private func buildFolderTree() {
        let activeNotes = allNotes.filter { !$0.isArchived }
        var loose: [NoteItem] = []

        final class Builder {
            let id: String
            let name: String
            var children: [String: Builder] = [:]
            var notes: [NoteItem] = []
            init(id: String, name: String) {
                self.id = id
                self.name = name
            }
            func toNode() -> FolderNode {
                FolderNode(
                    id: id,
                    name: name,
                    isArchiveRoot: id == "_archive",
                    subfolders: children.values
                        .map { $0.toNode() }
                        .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending },
                    notes: notes.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
                )
            }
        }

        let root = Builder(id: "", name: "")
        for note in activeNotes {
            let parts = note.folderPath.split(separator: "/").map(String.init)
            if parts.isEmpty {
                loose.append(note)
            } else {
                var current = root
                var accPath = ""
                for part in parts {
                    accPath = accPath.isEmpty ? part : "\(accPath)/\(part)"
                    if let existing = current.children[part] {
                        current = existing
                    } else {
                        let next = Builder(id: accPath, name: part)
                        current.children[part] = next
                        current = next
                    }
                }
                current.notes.append(note)
            }
        }

        rootLooseNotes = loose.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        rootFolders = root.children.values
            .map { $0.toNode() }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    // MARK: - Selection & Navigation

    func selectNote(_ note: NoteItem) {
        flushPendingSave()
        selectedNoteID = note.id
        editorText = note.content
        liveWordCount = note.wordCount
        liveLineCount = note.lineCount
        externalChangeDetected = false
        editorLoadGeneration += 1
        expandAncestors(of: note)
        if useThreePaneLayout && sidebarSection == .notes && !note.isArchived,
           let folder = selectedFolderPath, !folder.isEmpty {
            let prefix = folder + "/"
            if note.folderPath != folder && !note.folderPath.hasPrefix(prefix) {
                selectedFolderPath = note.folderPath.isEmpty ? nil : note.folderPath
            }
        }
        if showInspector && inspectorTab == .history {
            refreshSelectedNoteHistory()
        }
    }

    func updateInspectorMetrics(headings: [NoteHeading], wordCount: Int?, lineCount: Int?) {
        self.headings = headings
        if let wordCount { self.liveWordCount = wordCount }
        if let lineCount { self.liveLineCount = lineCount }
    }

    func handleWebEditorContentChanged(path: String, markdown: String, headings: [NoteHeading], wordCount: Int?, lineCount: Int?) {
        if path == selectedNoteID {
            self.headings = headings
            if let wordCount { self.liveWordCount = wordCount }
            if let lineCount { self.liveLineCount = lineCount }
            guard markdown != editorText else { return }
            editorText = markdown
        } else {
            // Allow flushed saves from a note we just navigated away from
            guard let existing = allNotes.first(where: { $0.id == path }),
                  existing.content != markdown else { return }
        }
        guard !vaultMode.isReadOnly else { return }
        persistText(markdown, forNoteID: path)
    }

    var backlinksForSelectedNote: [NoteItem] {
        guard let target = selectedNote else { return [] }
        let titleNeedle = target.title.lowercased()
        let pathNoExt = (target.relativePath as NSString).deletingPathExtension.lowercased()
        let candidates = [
            "[[\(titleNeedle)]]",
            "[[\(titleNeedle)|",
            "[[\(titleNeedle)#",
            "[[\(pathNoExt)]]",
            "[[\(pathNoExt)|",
            "[[\(pathNoExt)#"
        ]
        return allNotes.filter { note in
            guard !note.isArchived, note.id != target.id else { return false }
            let lower = note.content.lowercased()
            return candidates.contains { lower.contains($0) }
        }
    }

    func toggleEditorSurfaceMode() {
        if editorSurfaceMode == .wysiwyg {
            editorController.flushSave()
        }
        flushPendingSave()
        editorSurfaceMode = (editorSurfaceMode == .wysiwyg) ? .source : .wysiwyg
        if editorSurfaceMode == .wysiwyg {
            editorLoadGeneration += 1
        }
    }

    func openWikiLink(_ rawTarget: String) {
        openWikilink(rawTarget)
    }

    func expandAncestors(of note: NoteItem) {
        guard !note.isArchived, !note.folderPath.isEmpty else { return }
        let parts = note.folderPath.split(separator: "/").map(String.init)
        var acc = ""
        for part in parts {
            acc = acc.isEmpty ? part : "\(acc)/\(part)"
            expandedFolders.insert(acc)
        }
    }

    func openWikilink(_ rawTarget: String) {
        let cleaned = rawTarget
            .components(separatedBy: "|").first?
            .components(separatedBy: "#").first?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? rawTarget

        guard !cleaned.isEmpty else { return }

        let targetLower = cleaned.lowercased()
        let active = allNotes.filter { !$0.isArchived }

        if let exact = active.first(where: { $0.title.lowercased() == targetLower || $0.relativePath.lowercased() == targetLower || $0.relativePath.lowercased() == "\(targetLower).md" }) {
            selectNote(exact)
            return
        }
        if let anyMatch = allNotes.first(where: { $0.title.lowercased() == targetLower }) {
            selectNote(anyMatch)
            return
        }
        showToast("Note not found: \"\(cleaned)\"")
    }

    // MARK: - Editing & Auto-save

    func updateEditorText(_ newText: String) {
        guard newText != editorText else { return }
        editorText = newText

        guard !vaultMode.isReadOnly, let noteID = selectedNoteID else { return }

        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            self?.persistText(newText, forNoteID: noteID)
        }
    }

    @discardableResult
    func flushPendingSave() -> Bool {
        saveTask?.cancel()
        saveTask = nil
        guard !vaultMode.isReadOnly,
              let note = selectedNote,
              editorText != note.content else { return true }
        return persistText(editorText, forNoteID: note.id)
    }

    @discardableResult
    private func persistText(_ text: String, forNoteID noteID: String) -> Bool {
        let fileURL = vaultMode.url.appendingPathComponent(noteID)
        do {
            lastInternalWriteAt = Date()
            try text.write(to: fileURL, atomically: true, encoding: .utf8)
            if let idx = allNotes.firstIndex(where: { $0.id == noteID }) {
                let old = allNotes[idx]
                let updated = NoteItem(
                    id: old.id,
                    relativePath: old.relativePath,
                    title: old.title,
                    folderPath: old.folderPath,
                    isArchived: old.isArchived,
                    modifiedAt: Date(),
                    byteSize: Int64(text.utf8.count),
                    wordCount: text.split(whereSeparator: \.isWhitespace).count,
                    lineCount: text.isEmpty ? 0 : text.components(separatedBy: .newlines).count,
                    content: text,
                    previewSnippet: NoteItem.makePreviewSnippet(content: text, title: old.title)
                )
                allNotes[idx] = updated
                recentNotes = Array(
                    allNotes.filter { !$0.isArchived }
                        .sorted { $0.modifiedAt > $1.modifiedAt }
                        .prefix(40)
                )
            }
            refreshGitStatus()
            if showInspector && inspectorTab == .history {
                refreshSelectedNoteHistory()
            }
            return true
        } catch {
            errorBanner = ErrorBanner(
                summary: "Failed to save note",
                details: "WRITE \(fileURL.path)\n\(error.localizedDescription)",
                retryAction: { [weak self] in
                    self?.persistText(text, forNoteID: noteID)
                }
            )
            return false
        }
    }

    func toggleCheckbox(atLineIndex lineIndex: Int) {
        guard let note = selectedNote else { return }
        if vaultMode.isReadOnly {
            promptSwitchToSandbox(reason: "Read-only mode: enable editing to toggle checkboxes.")
            return
        }
        var lines = editorText.components(separatedBy: "\n")
        guard lines.indices.contains(lineIndex) else { return }
        let line = lines[lineIndex]
        if let range = line.range(of: "- [ ] ") {
            lines[lineIndex] = line.replacingCharacters(in: range, with: "- [x] ")
        } else if let range = line.range(of: "- [x] ") {
            lines[lineIndex] = line.replacingCharacters(in: range, with: "- [ ] ")
        } else if let range = line.range(of: "- [X] ") {
            lines[lineIndex] = line.replacingCharacters(in: range, with: "- [ ] ")
        } else {
            return
        }
        let updated = lines.joined(separator: "\n")
        editorText = updated
        persistText(updated, forNoteID: note.id)
    }

    // MARK: - Create Note (Plain Markdown, no YAML frontmatter)

    func createNote(title rawTitle: String, folder: String = "inbox") {
        if vaultMode.isReadOnly {
            promptSwitchToSandbox(reason: "Read-only mode: enable editing to create notes.")
            return
        }
        let cleanTitle = rawTitle
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "/", with: "-")
        let finalTitle = cleanTitle.isEmpty ? "Untitled Note" : cleanTitle
        let relPath = folder.isEmpty ? "\(finalTitle).md" : "\(folder)/\(finalTitle).md"
        let destURL = uniqueURL(for: vaultMode.url.appendingPathComponent(relPath))
        let actualRel = destURL.path.replacingOccurrences(of: vaultMode.url.path + "/", with: "")

        do {
            try FileManager.default.createDirectory(
                at: destURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            let initialBody = "# \(finalTitle)\n\n"
            lastInternalWriteAt = Date()
            try initialBody.write(to: destURL, atomically: true, encoding: .utf8)
            reloadVault()
            if let created = allNotes.first(where: { $0.id == actualRel }) {
                selectNote(created)
            }
            showToast("Created \"\(actualRel)\"")
        } catch {
            errorBanner = ErrorBanner(
                summary: "Could not create note",
                details: "CREATE \(destURL.path)\n\(error.localizedDescription)",
                retryAction: nil
            )
        }
    }

    // MARK: - Rename Note (with 1-click Undo)

    func renameSelectedNote(to rawNewTitle: String, announceUndo: Bool = true) {
        guard let note = selectedNote else { return }
        if vaultMode.isReadOnly {
            promptSwitchToSandbox(reason: "Read-only mode: enable editing to rename notes.")
            return
        }
        let cleanTitle = rawNewTitle
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "/", with: "-")
        guard !cleanTitle.isEmpty, cleanTitle != note.title else { return }

        flushPendingSave()
        let srcURL = vaultMode.url.appendingPathComponent(note.relativePath)
        let newRel = note.folderPath.isEmpty ? "\(cleanTitle).md" : "\(note.folderPath)/\(cleanTitle).md"
        let dstURL = uniqueURL(for: vaultMode.url.appendingPathComponent(newRel))
        let actualRel = dstURL.path.replacingOccurrences(of: vaultMode.url.path + "/", with: "")
        let oldTitle = note.title

        do {
            lastInternalWriteAt = Date()
            try FileManager.default.moveItem(at: srcURL, to: dstURL)
            selectedNoteID = actualRel
            reloadVault()
            if announceUndo {
                showToast("Renamed to \"\(cleanTitle)\"", undoLabel: "Undo") { [weak self] in
                    self?.renameSelectedNote(to: oldTitle, announceUndo: false)
                }
            } else {
                showToast("Restored name \"\(cleanTitle)\"")
            }
        } catch {
            errorBanner = ErrorBanner(
                summary: "Could not rename \"\(note.title)\"",
                details: "MOVE \(srcURL.path) -> \(dstURL.path)\n\(error.localizedDescription)",
                retryAction: nil
            )
        }
    }

    // MARK: - First-Class Archive / Unarchive (with 1-click Undo)

    func toggleArchiveForSelectedNote() {
        guard let note = selectedNote else { return }
        if note.isArchived {
            unarchiveNote(note)
        } else {
            archiveNote(note)
        }
    }

    func archiveNote(_ note: NoteItem) {
        if vaultMode.isReadOnly {
            promptSwitchToSandbox(reason: "Read-only mode: enable editing to archive notes.")
            return
        }
        guard !note.isArchived else { return }
        flushPendingSave()

        let srcURL = vaultMode.url.appendingPathComponent(note.relativePath)
        let targetRel = "_archive/\(note.relativePath)"
        let dstURL = uniqueURL(for: vaultMode.url.appendingPathComponent(targetRel))
        let actualArchivedRel = dstURL.path.replacingOccurrences(of: vaultMode.url.path + "/", with: "")

        do {
            try FileManager.default.createDirectory(
                at: dstURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try FileManager.default.moveItem(at: srcURL, to: dstURL)
            let wasSelected = (selectedNoteID == note.id)
            reloadVault()
            if wasSelected {
                if let next = recentNotes.first {
                    selectNote(next)
                } else {
                    selectedNoteID = nil
                    editorText = ""
                }
            }
            showToast("Archived \"\(note.title)\"", undoLabel: "Undo") { [weak self] in
                guard let self, let archived = self.allNotes.first(where: { $0.id == actualArchivedRel }) else { return }
                self.unarchiveNote(archived, announceUndo: false)
            }
        } catch {
            errorBanner = ErrorBanner(
                summary: "Archive failed for \"\(note.title)\"",
                details: "MOVE \(srcURL.path) -> \(dstURL.path)\n\(error.localizedDescription)",
                retryAction: { [weak self] in self?.archiveNote(note) }
            )
        }
    }

    func unarchiveNote(_ note: NoteItem, announceUndo: Bool = true) {
        if vaultMode.isReadOnly {
            promptSwitchToSandbox(reason: "Read-only mode: enable editing to restore archived notes.")
            return
        }
        guard note.isArchived, note.relativePath.hasPrefix("_archive/") else { return }
        flushPendingSave()

        let originalRel = String(note.relativePath.dropFirst("_archive/".count))
        let srcURL = vaultMode.url.appendingPathComponent(note.relativePath)
        let dstURL = uniqueURL(for: vaultMode.url.appendingPathComponent(originalRel))
        let actualRestoredRel = dstURL.path.replacingOccurrences(of: vaultMode.url.path + "/", with: "")

        do {
            try FileManager.default.createDirectory(
                at: dstURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try FileManager.default.moveItem(at: srcURL, to: dstURL)
            reloadVault()
            if let restored = allNotes.first(where: { $0.id == actualRestoredRel }) {
                selectNote(restored)
            }
            if announceUndo {
                showToast("Restored \"\(note.title)\"", undoLabel: "Undo") { [weak self] in
                    guard let self, let restored = self.allNotes.first(where: { $0.id == actualRestoredRel }) else { return }
                    self.archiveNote(restored)
                }
            } else {
                showToast("Undid archive for \"\(note.title)\"")
            }
        } catch {
            errorBanner = ErrorBanner(
                summary: "Restore failed for \"\(note.title)\"",
                details: "MOVE \(srcURL.path) -> \(dstURL.path)\n\(error.localizedDescription)",
                retryAction: { [weak self] in self?.unarchiveNote(note) }
            )
        }
    }

    // MARK: - Delete Note (Move to Trash with 1-click Undo)

    func deleteSelectedNote() {
        guard let note = selectedNote else { return }
        deleteNote(note)
    }

    func deleteNote(_ note: NoteItem) {
        if vaultMode.isReadOnly {
            promptSwitchToSandbox(reason: "Read-only mode: enable editing to delete notes.")
            return
        }
        let vaultRoot = vaultMode.url

        let performDelete: @MainActor () -> Void = { [weak self] in
            guard let self,
                  !self.vaultMode.isReadOnly,
                  self.vaultMode.url.standardizedFileURL == vaultRoot.standardizedFileURL else { return }
            guard self.flushPendingSave() else { return }

            let srcURL = vaultRoot.appendingPathComponent(note.relativePath)
            guard FileManager.default.fileExists(atPath: srcURL.path) else {
                self.reloadVault()
                return
            }

            do {
                var trashedNSURL: NSURL?
                try FileManager.default.trashItem(at: srcURL, resultingItemURL: &trashedNSURL)
                let trashedURL = trashedNSURL as URL?
                let wasSelected = (self.selectedNoteID == note.id)
                self.reloadVault()
                if wasSelected {
                    if let next = self.recentNotes.first {
                        self.selectNote(next)
                    } else {
                        self.selectedNoteID = nil
                        self.editorText = ""
                    }
                }
                if let trashedURL {
                    self.showToast("Moved \"\(note.title)\" to Trash", undoLabel: "Undo") { [weak self] in
                        self?.restoreDeletedNote(from: trashedURL, toOriginalRelativePath: note.relativePath, inVaultRoot: vaultRoot, title: note.title)
                    }
                } else {
                    self.showToast("Moved \"\(note.title)\" to Trash")
                }
            } catch {
                self.errorBanner = ErrorBanner(
                    summary: "Delete failed for \"\(note.title)\"",
                    details: "TRASH \(srcURL.path)\n\(error.localizedDescription)",
                    retryAction: { [weak self] in
                        guard let self,
                              self.vaultMode.url.standardizedFileURL == vaultRoot.standardizedFileURL else { return }
                        self.deleteNote(note)
                    }
                )
            }
        }

        if editorController.canFlush {
            editorController.flushSave { flushed in
                guard flushed else { return }
                performDelete()
            }
        } else {
            performDelete()
        }
    }

    private func restoreDeletedNote(from trashedURL: URL, toOriginalRelativePath relativePath: String, inVaultRoot vaultRoot: URL, title: String) {
        guard !vaultMode.isReadOnly else {
            promptSwitchToSandbox(reason: "Read-only mode: enable editing to restore notes.")
            return
        }
        guard vaultMode.url.standardizedFileURL == vaultRoot.standardizedFileURL else {
            showToast("Switch back to \(vaultRoot.lastPathComponent) to undo delete.")
            return
        }
        let performRestore: @MainActor () -> Void = { [weak self] in
            guard let self,
                  !self.vaultMode.isReadOnly,
                  self.vaultMode.url.standardizedFileURL == vaultRoot.standardizedFileURL else { return }
            guard self.flushPendingSave() else { return }
            let dstURL = self.uniqueURL(for: vaultRoot.appendingPathComponent(relativePath))
            let restoredRel = dstURL.path.replacingOccurrences(of: vaultRoot.path + "/", with: "")
            do {
                try FileManager.default.createDirectory(
                    at: dstURL.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                try FileManager.default.moveItem(at: trashedURL, to: dstURL)
                self.reloadVault()
                if let restored = self.allNotes.first(where: { $0.id == restoredRel }) {
                    self.selectNote(restored)
                }
                self.showToast("Restored \"\(title)\" from Trash")
            } catch {
                self.errorBanner = ErrorBanner(
                    summary: "Restore from Trash failed for \"\(title)\"",
                    details: "MOVE \(trashedURL.path) -> \(dstURL.path)\n\(error.localizedDescription)",
                    retryAction: nil
                )
            }
        }

        if editorController.canFlush {
            editorController.flushSave { flushed in
                guard flushed else { return }
                performRestore()
            }
        } else {
            performRestore()
        }
    }

    private func uniqueURL(for url: URL) -> URL {
        let fm = FileManager.default
        if !fm.fileExists(atPath: url.path) { return url }
        let dir = url.deletingLastPathComponent()
        let base = url.deletingPathExtension().lastPathComponent
        let ext = url.pathExtension
        var counter = 2
        while true {
            let candidate = dir.appendingPathComponent("\(base) \(counter).\(ext)")
            if !fm.fileExists(atPath: candidate.path) { return candidate }
            counter += 1
        }
    }

    // MARK: - Sandbox / Vault Switching

    func switchToSandbox(forceReset: Bool = false) {
        guard !isSwitchingVault else { return }
        isSwitchingVault = true
        errorBanner = nil

        let source = Self.defaultLiveVaultURL
        let dest = Self.defaultSandboxURL
        let currentSelection = selectedNoteID

        Task { [weak self] in
            guard let self else { return }
            do {
                try await gitService.createSandboxClone(from: source, to: dest, forceReset: forceReset)
                vaultMode = .sandboxWritable(dest)
                selectedNoteID = currentSelection
                selectedFolderPath = nil
                reloadVault()
                startWatchingVault()
                isSwitchingVault = false
                showToast(forceReset ? "Reset sandbox copy from live vault" : "Switched to writable sandbox copy")
            } catch {
                isSwitchingVault = false
                errorBanner = ErrorBanner(
                    summary: "Failed to create sandbox copy",
                    details: error.localizedDescription,
                    retryAction: { [weak self] in self?.switchToSandbox(forceReset: forceReset) }
                )
            }
        }
    }

    func openVaultFolderPanel(writable: Bool = true) {
        guard !isSwitchingVault else { return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.message = writable
            ? "Choose a Markdown vault folder to open"
            : "Choose a Markdown vault folder to open (read-only)"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        editorController.flushSave { [weak self] _ in
            guard let self, self.flushPendingSave() else { return }
            if writable {
                UserDefaults.standard.set(url.path, forKey: "notesapp.vaultPath")
            }
            self.vaultMode = writable ? .liveWritable(url) : .liveReadOnly(url)
            self.selectedNoteID = nil
            self.selectedFolderPath = nil
            self.reloadVault()
            self.startWatchingVault()
            self.showToast("Opened \(url.lastPathComponent)\(writable ? "" : " (Read-Only)")")
        }
    }

    func switchToLiveWritable() {
        switchLiveMode(readOnly: false)
    }

    func switchToLiveReadOnly() {
        switchLiveMode(readOnly: true)
    }

    private func switchLiveMode(readOnly: Bool) {
        guard !isSwitchingVault else { return }
        let targetURL = vaultMode.isSandbox ? Self.defaultLiveVaultURL : vaultMode.url
        let targetMode: VaultMode = readOnly ? .liveReadOnly(targetURL) : .liveWritable(targetURL)
        guard vaultMode != targetMode else { return }

        editorController.flushSave { [weak self] _ in
            guard let self, !self.isSwitchingVault else { return }
            guard self.flushPendingSave() else { return }
            let currentSelection = self.selectedNoteID
            let sameDirectory = self.vaultMode.url.standardizedFileURL == targetURL.standardizedFileURL
            self.vaultMode = targetMode
            if !sameDirectory {
                self.selectedNoteID = currentSelection
                self.selectedFolderPath = nil
                self.reloadVault()
                self.startWatchingVault()
            }
            self.showToast(readOnly ? "Switched to Live Vault (Read-Only)" : "Switched to Live Vault (Writable)")
        }
    }

    private func promptSwitchToSandbox(reason: String) {
        showToast(reason, undoLabel: "Enable Editing") { [weak self] in
            self?.switchToLiveWritable()
        }
    }

    // MARK: - Instant Search (Excludes _archive/ by default)

    func search(query rawQuery: String, includeArchived: Bool) -> [SearchResult] {
        let query = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let pool = includeArchived ? allNotes : allNotes.filter { !$0.isArchived }

        if query.isEmpty {
            return pool
                .sorted { $0.modifiedAt > $1.modifiedAt }
                .prefix(25)
                .map { note in
                    SearchResult(
                        id: note.id,
                        note: note,
                        score: 0,
                        snippet: firstNonEmptyPreview(of: note.content),
                        matchedLineNumber: nil,
                        matchKind: .title
                    )
                }
        }

        let lowerQuery = query.lowercased()
        let terms = lowerQuery.split(whereSeparator: \.isWhitespace).map(String.init)
        var results: [SearchResult] = []
        results.reserveCapacity(40)

        for note in pool {
            let titleLower = note.title.lowercased()
            let pathLower = note.relativePath.lowercased()
            let contentLower = note.content.lowercased()

            var score = 0
            var kind: SearchResult.MatchKind = .content

            if titleLower == lowerQuery {
                score = 1000
                kind = .title
            } else if titleLower.hasPrefix(lowerQuery) {
                score = 750
                kind = .title
            } else if titleLower.contains(lowerQuery) {
                score = 550
                kind = .title
            } else if pathLower.contains(lowerQuery) {
                score = 350
                kind = .path
            } else if terms.count > 1 && terms.allSatisfy({ titleLower.contains($0) || pathLower.contains($0) }) {
                score = 320
                kind = .path
            }

            var matchedLine: Int?
            var snippet = ""

            if let range = contentLower.range(of: lowerQuery) {
                score += (score == 0 ? 150 : 60)
                let (s, lineNum) = extractSnippet(from: note.content, around: range)
                snippet = s
                matchedLine = lineNum
            } else if terms.count > 1 && terms.allSatisfy({ titleLower.contains($0) || pathLower.contains($0) || contentLower.contains($0) }) {
                if score == 0 { score = 110 }
                if let firstTerm = terms.first, let range = contentLower.range(of: firstTerm) {
                    let (s, lineNum) = extractSnippet(from: note.content, around: range)
                    snippet = s
                    matchedLine = lineNum
                }
            }

            guard score > 0 else { continue }

            // Slight penalty for archived notes when included, so active notes rank first
            if note.isArchived { score -= 40 }

            if snippet.isEmpty {
                snippet = firstNonEmptyPreview(of: note.content)
            }

            results.append(SearchResult(
                id: note.id,
                note: note,
                score: score,
                snippet: snippet,
                matchedLineNumber: matchedLine,
                matchKind: kind
            ))
        }

        return Array(
            results
                .sorted { lhs, rhs in
                    if lhs.score != rhs.score { return lhs.score > rhs.score }
                    return lhs.note.modifiedAt > rhs.note.modifiedAt
                }
                .prefix(40)
        )
    }

    private func firstNonEmptyPreview(of content: String) -> String {
        for rawLine in content.components(separatedBy: .newlines) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty || trimmed.hasPrefix("#") || trimmed == "---" { continue }
            return String(trimmed.prefix(140))
        }
        return ""
    }

    private func extractSnippet(from content: String, around lowerRange: Range<String.Index>) -> (String, Int) {
        // Compute line number and extract the matching line + brief context
        let prefix = content[..<lowerRange.lowerBound]
        let lineNumber = prefix.reduce(into: 1) { count, ch in if ch == "\n" { count += 1 } }

        let lineStart = content[..<lowerRange.lowerBound].lastIndex(of: "\n").map { content.index(after: $0) } ?? content.startIndex
        let lineEnd = content[lowerRange.lowerBound...].firstIndex(of: "\n") ?? content.endIndex
        let line = String(content[lineStart..<lineEnd]).trimmingCharacters(in: .whitespaces)

        if line.count <= 150 {
            return (line, lineNumber)
        }
        let offset = content.distance(from: lineStart, to: lowerRange.lowerBound)
        let startOffset = max(0, offset - 50)
        let startIdx = line.index(line.startIndex, offsetBy: min(startOffset, line.count))
        let endIdx = line.index(startIdx, offsetBy: min(140, line.distance(from: startIdx, to: line.endIndex)))
        let prefixDots = startOffset > 0 ? "…" : ""
        let suffixDots = endIdx < line.endIndex ? "…" : ""
        return ("\(prefixDots)\(line[startIdx..<endIdx])\(suffixDots)", lineNumber)
    }

    // MARK: - Git Status, History & Sync

    func refreshGitStatus() {
        let url = vaultMode.url
        Task {
            let status = await gitService.status(in: url)
            self.gitStatus = status
        }
    }

    func refreshSelectedNoteHistory() {
        historyTask?.cancel()
        guard let note = selectedNote else {
            noteHistory = []
            return
        }
        isLoadingHistory = true
        let url = vaultMode.url
        let relPath = note.relativePath

        historyTask = Task {
            let commits = await gitService.history(for: relPath, in: url)
            guard !Task.isCancelled else { return }
            self.noteHistory = commits
            self.isLoadingHistory = false
        }
    }

    func triggerSync() {
        if vaultMode.isReadOnly {
            promptSwitchToSandbox(reason: "Read-only mode: enable editing to sync the vault.")
            return
        }
        guard !isSyncing else { return }
        flushPendingSave()
        isSyncing = true
        errorBanner = nil

        let url = vaultMode.url
        let isSandbox: Bool
        if case .sandboxWritable = vaultMode {
            isSandbox = true
        } else {
            isSandbox = false
        }

        Task { [weak self] in
            guard let self else { return }
            do {
                let message = try await gitService.sync(in: url, isSandbox: isSandbox)
                self.isSyncing = false
                self.reloadVault()
                self.showToast(message)
            } catch {
                self.isSyncing = false
                self.errorBanner = ErrorBanner(
                    summary: "Git sync failed",
                    details: error.localizedDescription,
                    retryAction: { [weak self] in self?.triggerSync() }
                )
            }
        }
    }

    // MARK: - Quiet Feedback

    func showToast(_ text: String, undoLabel: String? = nil, undoAction: (@MainActor () -> Void)? = nil) {
        toastDismissTask?.cancel()
        toast = ToastMessage(text: text, undoLabel: undoLabel, undoAction: undoAction)
        toastDismissTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(undoAction != nil ? 6 : 3))
            guard !Task.isCancelled else { return }
            self?.toast = nil
        }
    }
}
