import XCTest
@testable import NotesApp

final class FolderMoverTests: XCTestCase {
    private var tempRoot: URL!
    private var vaultRoot: URL!

    override func setUpWithError() throws {
        tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("slate-folder-mover-tests-\(UUID().uuidString)")
        vaultRoot = tempRoot.appendingPathComponent("vault")
        try FileManager.default.createDirectory(at: vaultRoot, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let tempRoot {
            try? FileManager.default.removeItem(at: tempRoot)
        }
    }

    @discardableResult
    private func writeFile(_ relPath: String, content: String = "# Note\n") throws -> URL {
        let url = vaultRoot.appendingPathComponent(relPath)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try content.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    func testUniqueURLHandlesDottedFoldersAndExtensionlessFiles() throws {
        let dottedDir = vaultRoot.appendingPathComponent("v1.2")
        try FileManager.default.createDirectory(at: dottedDir, withIntermediateDirectories: true)
        XCTAssertEqual(FolderMover.uniqueURL(for: dottedDir, isDirectory: true).lastPathComponent, "v1.2 2")

        let extensionlessFile = try writeFile("README", content: "hello")
        XCTAssertEqual(FolderMover.uniqueURL(for: extensionlessFile, isDirectory: false).lastPathComponent, "README 2")

        let mdFile = try writeFile("Guide.md", content: "# Guide\n")
        XCTAssertEqual(FolderMover.uniqueURL(for: mdFile, isDirectory: false).lastPathComponent, "Guide 2.md")
    }

    func testFirstArchiveInFreshVaultCreatesArchiveParentAndReversesCleanly() throws {
        try writeFile("Projects/Alpha/Spec.md", content: "# Spec\n")
        try writeFile("Projects/Alpha/assets/diagram.png", content: "png-bytes")

        let src = vaultRoot.appendingPathComponent("Projects/Alpha")
        let dst = vaultRoot.appendingPathComponent("_archive/Projects/Alpha")

        let ledger = try FolderMover.mergeMove(from: src, to: dst, inside: vaultRoot)

        XCTAssertFalse(FolderMover.itemExists(at: src))
        XCTAssertTrue(FolderMover.itemExists(at: dst.appendingPathComponent("Spec.md")))
        XCTAssertTrue(FolderMover.itemExists(at: dst.appendingPathComponent("assets/diagram.png")))
        XCTAssertEqual(ledger.createdDirectories.count, 2) // _archive and _archive/Projects

        let result = try FolderMover.reverse(ledger, inside: vaultRoot)
        XCTAssertEqual(result.restoredCount, 1)
        XCTAssertEqual(result.skippedMissingCount, 0)
        XCTAssertTrue(FolderMover.itemExists(at: src.appendingPathComponent("Spec.md")))
        XCTAssertTrue(FolderMover.itemExists(at: src.appendingPathComponent("assets/diagram.png")))
        XCTAssertFalse(FolderMover.itemExists(at: vaultRoot.appendingPathComponent("_archive")))
    }

    func testMergeWhenArchiveFolderAlreadyExistsPreservesPriorNotesAndReversesOnlyNewOnes() throws {
        try writeFile("_archive/Projects/Alpha/Old.md", content: "# Old\n")
        try writeFile("_archive/Projects/Alpha/Same.md", content: "# Archived Same\n")
        try writeFile("Projects/Alpha/New.md", content: "# New\n")
        try writeFile("Projects/Alpha/Same.md", content: "# Active Same\n")
        let emptySub = vaultRoot.appendingPathComponent("Projects/Alpha/EmptySub")
        let existingEmptySub = vaultRoot.appendingPathComponent("_archive/Projects/Alpha/EmptySub")
        try FileManager.default.createDirectory(at: emptySub, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: existingEmptySub, withIntermediateDirectories: true)

        let src = vaultRoot.appendingPathComponent("Projects/Alpha")
        let dst = vaultRoot.appendingPathComponent("_archive/Projects/Alpha")

        let ledger = try FolderMover.mergeMove(from: src, to: dst, inside: vaultRoot)

        XCTAssertFalse(FolderMover.itemExists(at: src))
        XCTAssertEqual(try String(contentsOf: dst.appendingPathComponent("Old.md"), encoding: .utf8), "# Old\n")
        XCTAssertEqual(try String(contentsOf: dst.appendingPathComponent("Same.md"), encoding: .utf8), "# Archived Same\n")
        XCTAssertEqual(try String(contentsOf: dst.appendingPathComponent("Same 2.md"), encoding: .utf8), "# Active Same\n")
        XCTAssertEqual(try String(contentsOf: dst.appendingPathComponent("New.md"), encoding: .utf8), "# New\n")

        _ = try FolderMover.reverse(ledger, inside: vaultRoot)

        // Prior archived notes remain archived; newly archived notes and empty subfolder return to original paths.
        XCTAssertTrue(FolderMover.itemExists(at: dst.appendingPathComponent("Old.md")))
        XCTAssertTrue(FolderMover.itemExists(at: dst.appendingPathComponent("Same.md")))
        XCTAssertFalse(FolderMover.itemExists(at: dst.appendingPathComponent("New.md")))
        XCTAssertFalse(FolderMover.itemExists(at: dst.appendingPathComponent("Same 2.md")))
        XCTAssertEqual(try String(contentsOf: src.appendingPathComponent("Same.md"), encoding: .utf8), "# Active Same\n")
        XCTAssertEqual(try String(contentsOf: src.appendingPathComponent("New.md"), encoding: .utf8), "# New\n")
        XCTAssertTrue(FolderMover.isRealDirectory(at: emptySub))
    }

    func testMergeRejectsConflictingNonMarkdownAttachmentWithoutMutating() throws {
        try writeFile("_archive/Projects/Alpha/diagram.png", content: "old-image")
        try writeFile("Projects/Alpha/Spec.md", content: "![](diagram.png)\n")
        try writeFile("Projects/Alpha/diagram.png", content: "new-image")

        let src = vaultRoot.appendingPathComponent("Projects/Alpha")
        let dst = vaultRoot.appendingPathComponent("_archive/Projects/Alpha")

        XCTAssertThrowsError(try FolderMover.mergeMove(from: src, to: dst, inside: vaultRoot)) { error in
            XCTAssertEqual(error as? FolderMoveError, .conflictingAttachment("_archive/Projects/Alpha/diagram.png"))
        }

        // Source remains completely untouched and archive image unchanged.
        XCTAssertTrue(FolderMover.itemExists(at: src.appendingPathComponent("Spec.md")))
        XCTAssertEqual(try String(contentsOf: src.appendingPathComponent("diagram.png"), encoding: .utf8), "new-image")
        XCTAssertEqual(try String(contentsOf: dst.appendingPathComponent("diagram.png"), encoding: .utf8), "old-image")
    }

    func testMergeMovesChildSymlinkAsLinkWithoutFollowing() throws {
        let outsideDir = tempRoot.appendingPathComponent("outside")
        try FileManager.default.createDirectory(at: outsideDir, withIntermediateDirectories: true)
        let outsideSecret = outsideDir.appendingPathComponent("secret.txt")
        try "keep".write(to: outsideSecret, atomically: true, encoding: .utf8)

        try writeFile("Projects/Alpha/Note.md", content: "# Note\n")
        try writeFile("_archive/Projects/Alpha/Existing.md", content: "# Existing\n")
        let linkURL = vaultRoot.appendingPathComponent("Projects/Alpha/ext-link")
        try FileManager.default.createSymbolicLink(at: linkURL, withDestinationURL: outsideDir)

        let src = vaultRoot.appendingPathComponent("Projects/Alpha")
        let dst = vaultRoot.appendingPathComponent("_archive/Projects/Alpha")

        let ledger = try FolderMover.mergeMove(from: src, to: dst, inside: vaultRoot)

        let movedLink = dst.appendingPathComponent("ext-link")
        XCTAssertTrue(FolderMover.isSymbolicLink(at: movedLink))
        XCTAssertTrue(FolderMover.itemExists(at: outsideSecret))

        _ = try FolderMover.reverse(ledger, inside: vaultRoot)
        XCTAssertTrue(FolderMover.isSymbolicLink(at: linkURL))
        XCTAssertFalse(FolderMover.itemExists(at: movedLink))
    }

    func testValidationRejectsUnsafePathsAndSymlinkedArchiveRoot() throws {
        try writeFile("Projects/Note.md")

        XCTAssertThrowsError(try FolderMover.validateFolderPath("", in: vaultRoot))
        XCTAssertThrowsError(try FolderMover.validateFolderPath("_archive", in: vaultRoot))
        XCTAssertThrowsError(try FolderMover.validateFolderPath(".git", in: vaultRoot))
        XCTAssertThrowsError(try FolderMover.validateFolderPath("../escape", in: vaultRoot))
        XCTAssertThrowsError(try FolderMover.validateFolderPath("_archive/Projects", in: vaultRoot, expectingArchived: false))
        XCTAssertThrowsError(try FolderMover.validateFolderPath("Projects", in: vaultRoot, expectingArchived: true))

        // Symlinked _archive root pointing outside the vault must be rejected on destination validation.
        let outsideArchive = tempRoot.appendingPathComponent("external-archive")
        try FileManager.default.createDirectory(at: outsideArchive, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(
            at: vaultRoot.appendingPathComponent("_archive"),
            withDestinationURL: outsideArchive
        )

        let src = vaultRoot.appendingPathComponent("Projects")
        let dst = vaultRoot.appendingPathComponent("_archive/Projects")
        XCTAssertThrowsError(try FolderMover.mergeMove(from: src, to: dst, inside: vaultRoot)) { error in
            XCTAssertEqual(error as? FolderMoveError, .unsafeSymlinkAncestor("_archive"))
        }
        XCTAssertTrue(FolderMover.itemExists(at: src.appendingPathComponent("Note.md")))
    }

    func testReverseMergesWhenOriginalFolderWasRecreatedBeforeUndo() throws {
        try writeFile("Projects/Alpha/Original.md", content: "# Original\n")
        let src = vaultRoot.appendingPathComponent("Projects/Alpha")
        let dst = vaultRoot.appendingPathComponent("_archive/Projects/Alpha")

        let ledger = try FolderMover.mergeMove(from: src, to: dst, inside: vaultRoot)

        // User creates a new note in Projects/Alpha before clicking Undo.
        try writeFile("Projects/Alpha/Fresh.md", content: "# Fresh\n")

        let result = try FolderMover.reverse(ledger, inside: vaultRoot)
        XCTAssertEqual(result.restoredCount, 1)
        XCTAssertTrue(FolderMover.itemExists(at: src.appendingPathComponent("Original.md")))
        XCTAssertTrue(FolderMover.itemExists(at: src.appendingPathComponent("Fresh.md")))
        XCTAssertFalse(FolderMover.itemExists(at: dst))
    }
}
