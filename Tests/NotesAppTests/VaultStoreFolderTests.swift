import XCTest
@testable import NotesApp

@MainActor
final class VaultStoreFolderTests: XCTestCase {
    private var tempRoot: URL!
    private var vaultRoot: URL!
    private var trashRoot: URL!
    private var defaultsSuiteName: String!
    private var testDefaults: UserDefaults!

    override func setUp() async throws {
        tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("slate-vault-store-tests-\(UUID().uuidString)")
        vaultRoot = tempRoot.appendingPathComponent("vault")
        trashRoot = tempRoot.appendingPathComponent("trash")
        try FileManager.default.createDirectory(at: vaultRoot, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: trashRoot, withIntermediateDirectories: true)

        defaultsSuiteName = "app.slate.tests.\(UUID().uuidString)"
        testDefaults = UserDefaults(suiteName: defaultsSuiteName)!
    }

    override func tearDown() async throws {
        if let suite = defaultsSuiteName {
            UserDefaults.standard.removePersistentDomain(forName: suite)
        }
        if let tempRoot {
            try? FileManager.default.removeItem(at: tempRoot)
        }
    }

    @discardableResult
    private func writeNote(_ relPath: String, content: String = "# Note\n", in root: URL? = nil) throws -> URL {
        let base = root ?? vaultRoot!
        let url = base.appendingPathComponent(relPath)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try content.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    private func makeStore(
        vault: URL? = nil,
        flushTimeout: Duration = .seconds(2),
        flushEditor: ((@escaping @MainActor (Bool) -> Void) -> Void)? = nil
    ) -> VaultStore {
        let trashDir = trashRoot!
        return VaultStore(
            initialVaultURL: vault ?? vaultRoot,
            defaults: testDefaults,
            startWatching: false,
            flushTimeout: flushTimeout,
            flushEditor: flushEditor,
            trashItem: { url in
                let dest = FolderMover.uniqueURL(
                    for: trashDir.appendingPathComponent(url.lastPathComponent),
                    isDirectory: FolderMover.isRealDirectory(at: url)
                )
                try FileManager.default.moveItem(at: url, to: dest)
                return dest
            }
        )
    }

    func testArchiveFolderAndUndoFlushesPendingEditsAndPreservesSiblingPrefix() throws {
        try writeNote("Projects/Alpha/Spec.md", content: "# Spec\n")
        try writeNote("Projects/Alpha/Sub/Deep.md", content: "# Deep\n")
        try writeNote("Projects/Alpha 2/Other.md", content: "# Other\n")

        let store = makeStore()
        store.useThreePaneLayout = true
        store.expandedFolders = ["Projects", "Projects/Alpha", "Projects/Alpha 2"]
        store.selectedFolderPath = "Projects/Alpha"

        let spec = try XCTUnwrap(store.allNotes.first(where: { $0.id == "Projects/Alpha/Spec.md" }))
        store.selectNote(spec)
        // Unsaved pending edit in open note inside folder being archived.
        store.updateEditorText("# Spec\nUnsaved edits\n")

        store.archiveFolder("Projects/Alpha")

        // Pending edit must have flushed before moving to _archive/.
        let archivedSpecURL = vaultRoot.appendingPathComponent("_archive/Projects/Alpha/Spec.md")
        XCTAssertEqual(try String(contentsOf: archivedSpecURL, encoding: .utf8), "# Spec\nUnsaved edits\n")
        XCTAssertFalse(FolderMover.itemExists(at: vaultRoot.appendingPathComponent("Projects/Alpha")))

        // Folder tree & state updated; shared-prefix sibling "Projects/Alpha 2" expansion untouched.
        XCTAssertNil(store.selectedFolderPath)
        XCTAssertFalse(store.expandedFolders.contains("Projects/Alpha"))
        XCTAssertTrue(store.expandedFolders.contains("Projects/Alpha 2"))
        XCTAssertEqual(store.archivedRootFolders.map(\.id), ["_archive/Projects"])
        XCTAssertEqual(store.archivedRootFolders.first?.subfolders.map(\.id), ["_archive/Projects/Alpha"])
        XCTAssertEqual(store.selectedNoteID, "Projects/Alpha 2/Other.md")

        // Edit the replacement note, then click Undo -> replacement edit must flush too!
        store.updateEditorText("# Other\nKeep this edit\n")
        let undo = try XCTUnwrap(store.toast?.undoAction)
        undo()

        XCTAssertEqual(
            try String(contentsOf: vaultRoot.appendingPathComponent("Projects/Alpha 2/Other.md"), encoding: .utf8),
            "# Other\nKeep this edit\n"
        )
        XCTAssertTrue(FolderMover.itemExists(at: vaultRoot.appendingPathComponent("Projects/Alpha/Spec.md")))
        XCTAssertTrue(FolderMover.itemExists(at: vaultRoot.appendingPathComponent("Projects/Alpha/Sub/Deep.md")))
        XCTAssertEqual(store.selectedFolderPath, "Projects/Alpha")
        XCTAssertTrue(store.archivedRootFolders.isEmpty)
    }

    func testUnarchiveFolderFollowsSelectedNoteAndSwitchesToActiveFolder() throws {
        try writeNote("_archive/Projects/Old/Plan.md", content: "# Plan\n")
        try writeNote("Inbox/Active.md", content: "# Active\n")

        let store = makeStore()
        store.useThreePaneLayout = true
        store.sidebarSection = .archive
        store.selectedFolderPath = "_archive/Projects/Old"

        let archivedPlan = try XCTUnwrap(store.allNotes.first(where: { $0.id == "_archive/Projects/Old/Plan.md" }))
        store.selectNote(archivedPlan)

        store.unarchiveFolder("_archive/Projects/Old")

        XCTAssertTrue(FolderMover.itemExists(at: vaultRoot.appendingPathComponent("Projects/Old/Plan.md")))
        XCTAssertFalse(FolderMover.itemExists(at: vaultRoot.appendingPathComponent("_archive/Projects/Old")))
        XCTAssertEqual(store.selectedNoteID, "Projects/Old/Plan.md")
        XCTAssertEqual(store.sidebarSection, .notes)
        XCTAssertEqual(store.selectedFolderPath, "Projects/Old")

        // Undo re-archives cleanly.
        let undo = try XCTUnwrap(store.toast?.undoAction)
        undo()
        XCTAssertTrue(FolderMover.itemExists(at: vaultRoot.appendingPathComponent("_archive/Projects/Old/Plan.md")))
        XCTAssertEqual(store.sidebarSection, .archive)
        XCTAssertEqual(store.selectedFolderPath, "_archive/Projects/Old")
    }

    func testDeleteActiveAndArchivedFoldersToTrashWithUndoAndMerge() throws {
        try writeNote("Projects/Temp/One.md", content: "# One\n")
        try writeNote("_archive/Legacy/Old.md", content: "# Old\n")
        try writeNote("Inbox/Keep.md", content: "# Keep\n")

        let store = makeStore()
        store.useThreePaneLayout = true
        store.selectedFolderPath = "Projects/Temp"

        store.deleteFolder("Projects/Temp")
        XCTAssertFalse(FolderMover.itemExists(at: vaultRoot.appendingPathComponent("Projects/Temp")))
        XCTAssertNil(store.selectedFolderPath)

        // Recreate Projects/Temp with a brand new note before hitting Undo.
        try writeNote("Projects/Temp/New.md", content: "# New\n")
        let undoActive = try XCTUnwrap(store.toast?.undoAction)
        undoActive()

        XCTAssertTrue(FolderMover.itemExists(at: vaultRoot.appendingPathComponent("Projects/Temp/One.md")))
        XCTAssertTrue(FolderMover.itemExists(at: vaultRoot.appendingPathComponent("Projects/Temp/New.md")))
        XCTAssertEqual(store.selectedFolderPath, "Projects/Temp")

        // Delete archived folder to Trash and Undo.
        store.sidebarSection = .archive
        store.selectedFolderPath = "_archive/Legacy"
        store.deleteFolder("_archive/Legacy")
        XCTAssertFalse(FolderMover.itemExists(at: vaultRoot.appendingPathComponent("_archive/Legacy")))
        XCTAssertTrue(store.archivedRootFolders.isEmpty)

        let undoArchived = try XCTUnwrap(store.toast?.undoAction)
        undoArchived()
        XCTAssertTrue(FolderMover.itemExists(at: vaultRoot.appendingPathComponent("_archive/Legacy/Old.md")))
        XCTAssertEqual(store.sidebarSection, .archive)
        XCTAssertEqual(store.selectedFolderPath, "_archive/Legacy")
    }

    func testFlushFailureTimeoutAndLateCallbackPreventFolderMutation() async throws {
        try writeNote("Projects/Alpha/Note.md", content: "# Note\n")

        // 1. Explicit flush failure aborts mutation.
        let failingStore = makeStore(flushEditor: { completion in
            completion(false)
        })
        failingStore.archiveFolder("Projects/Alpha")
        XCTAssertTrue(FolderMover.itemExists(at: vaultRoot.appendingPathComponent("Projects/Alpha/Note.md")))
        XCTAssertNotNil(failingStore.errorBanner)

        // 2. Flush timeout aborts mutation and ignores a late completion(true).
        var capturedCompletion: (@MainActor (Bool) -> Void)?
        let timeoutStore = makeStore(
            flushTimeout: .milliseconds(40),
            flushEditor: { completion in
                capturedCompletion = completion
            }
        )
        timeoutStore.archiveFolder("Projects/Alpha")
        try await Task.sleep(for: .milliseconds(100))

        XCTAssertNotNil(timeoutStore.errorBanner)
        XCTAssertTrue(FolderMover.itemExists(at: vaultRoot.appendingPathComponent("Projects/Alpha/Note.md")))

        // Firing the stale completion after timeout must be a no-op.
        capturedCompletion?(true)
        XCTAssertTrue(FolderMover.itemExists(at: vaultRoot.appendingPathComponent("Projects/Alpha/Note.md")))
    }

    func testVaultSwitchDuringAsyncFlushCancelsFolderOperation() throws {
        try writeNote("Projects/Alpha/Note.md", content: "# Note\n")
        let otherVault = tempRoot.appendingPathComponent("other-vault")
        try FileManager.default.createDirectory(at: otherVault, withIntermediateDirectories: true)
        try writeNote("Projects/Alpha/OtherNote.md", content: "# Other\n", in: otherVault)

        var pendingFlush: (@MainActor (Bool) -> Void)?
        let store = makeStore(flushEditor: { completion in
            pendingFlush = completion
        })
        store.archiveFolder("Projects/Alpha")

        // Simulate vault switching before async flush finishes.
        store.vaultURL = otherVault
        store.reloadVault()
        pendingFlush?(true)

        XCTAssertTrue(FolderMover.itemExists(at: vaultRoot.appendingPathComponent("Projects/Alpha/Note.md")))
        XCTAssertTrue(FolderMover.itemExists(at: otherVault.appendingPathComponent("Projects/Alpha/OtherNote.md")))
    }

    func testArchiveFilteringCrossSectionNavigationAndAncestorExpansion() throws {
        try writeNote("Projects/Active/A.md", content: "# A\n")
        try writeNote("_archive/Work/Q1/Report.md", content: "# Report\n")
        try writeNote("_archive/Work/Q2/Summary.md", content: "# Summary\n")
        try writeNote("_archive/Loose.md", content: "# Loose\n")

        let store = makeStore()
        store.useThreePaneLayout = true
        store.sidebarSection = .notes
        store.selectedFolderPath = "Projects/Active"

        // Switching to .archive clears incompatible active selectedFolderPath.
        store.sidebarSection = .archive
        XCTAssertNil(store.selectedFolderPath)
        XCTAssertEqual(store.notesForMiddlePane.count, 3)

        // Filtering .archive by archived folder returns only that folder's notes.
        store.selectedFolderPath = "_archive/Work/Q1"
        XCTAssertEqual(store.notesForMiddlePane.map(\.id), ["_archive/Work/Q1/Report.md"])

        // Selecting an archived note in another folder expands its archived ancestors and updates filter.
        let q2Note = try XCTUnwrap(store.allNotes.first(where: { $0.id == "_archive/Work/Q2/Summary.md" }))
        store.selectNote(q2Note)
        XCTAssertTrue(store.expandedFolders.contains("_archive/Work"))
        XCTAssertTrue(store.expandedFolders.contains("_archive/Work/Q2"))
        XCTAssertEqual(store.selectedFolderPath, "_archive/Work/Q2")

        // Loose archived notes live in archivedLooseNotes without creating an "_archive" folder node.
        XCTAssertEqual(store.archivedLooseNotes.map(\.id), ["_archive/Loose.md"])
        XCTAssertEqual(store.archivedRootFolders.map(\.id), ["_archive/Work"])
    }

    func testAsyncFlushSuccessCompletesArchiveAndUndo() throws {
        try writeNote("Projects/Alpha/Spec.md", content: "# Spec\n")
        var pendingCallbacks: [@MainActor (Bool) -> Void] = []
        let store = makeStore(flushEditor: { completion in
            pendingCallbacks.append(completion)
        })

        store.archiveFolder("Projects/Alpha")
        XCTAssertEqual(pendingCallbacks.count, 1)
        // Must not move until flush completes.
        XCTAssertTrue(FolderMover.itemExists(at: vaultRoot.appendingPathComponent("Projects/Alpha/Spec.md")))

        pendingCallbacks.removeFirst()(true)
        XCTAssertTrue(FolderMover.itemExists(at: vaultRoot.appendingPathComponent("_archive/Projects/Alpha/Spec.md")))
        let undo = try XCTUnwrap(store.toast?.undoAction)

        undo()
        XCTAssertEqual(pendingCallbacks.count, 1)
        XCTAssertTrue(FolderMover.itemExists(at: vaultRoot.appendingPathComponent("_archive/Projects/Alpha/Spec.md")))

        pendingCallbacks.removeFirst()(true)
        XCTAssertTrue(FolderMover.itemExists(at: vaultRoot.appendingPathComponent("Projects/Alpha/Spec.md")))
    }

    func testDeleteArchivedFolderInArchiveSectionSelectsArchivedFallback() throws {
        try writeNote("Inbox/Active.md", content: "# Active\n")
        try writeNote("_archive/OldA/One.md", content: "# One\n")
        try writeNote("_archive/OldB/Two.md", content: "# Two\n")

        let store = makeStore()
        store.useThreePaneLayout = true
        store.sidebarSection = .archive
        store.selectedFolderPath = "_archive/OldA"
        let openArchived = try XCTUnwrap(store.allNotes.first(where: { $0.id == "_archive/OldA/One.md" }))
        store.selectNote(openArchived)

        store.deleteFolder("_archive/OldA")
        // Stays within Archive rather than jumping to active Inbox/Active.md.
        XCTAssertEqual(store.selectedNoteID, "_archive/OldB/Two.md")

        // Deleting the last archived folder clears selection rather than selecting an active note.
        store.deleteFolder("_archive/OldB")
        XCTAssertNil(store.selectedNoteID)
    }
}
