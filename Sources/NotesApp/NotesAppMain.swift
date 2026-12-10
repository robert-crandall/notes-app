import SwiftUI
import AppKit

@MainActor
final class NotesAppDelegate: NSObject, NSApplicationDelegate {
    weak var store: VaultStore?

    private func confirmQuitDespiteSaveFailure(message: String) -> Bool {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Could not save latest changes"
        alert.informativeText = message
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Quit Anyway")
        return alert.runModal() == .alertSecondButtonReturn
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let store else { return .terminateNow }
        guard store.editorController.canFlush else {
            if store.flushPendingSave() {
                return .terminateNow
            }
            return confirmQuitDespiteSaveFailure(
                message: "Your latest edits could not be written to disk. Quit anyway and discard unsaved changes?"
            ) ? .terminateNow : .terminateCancel
        }
        var didReply = false
        store.editorController.flushSave { [weak self] flushed in
            guard !didReply else { return }
            didReply = true
            let saved = store.flushPendingSave()
            if flushed && saved {
                sender.reply(toApplicationShouldTerminate: true)
            } else {
                let allowQuit = self?.confirmQuitDespiteSaveFailure(
                    message: "Your latest edits could not be saved before quitting. Quit anyway?"
                ) ?? false
                sender.reply(toApplicationShouldTerminate: allowQuit)
            }
        }
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !didReply else { return }
            didReply = true
            _ = store.flushPendingSave()
            let allowQuit = self?.confirmQuitDespiteSaveFailure(
                message: "The editor did not finish flushing pending edits in time. Quit anyway?"
            ) ?? false
            sender.reply(toApplicationShouldTerminate: allowQuit)
        }
        return .terminateLater
    }
}

@main
struct NotesAppMain: App {
    @NSApplicationDelegateAdaptor(NotesAppDelegate.self) private var appDelegate
    @State private var store: VaultStore

    init() {
        let initialMode = Self.parseCommandLineArgs()
        let vaultStore = VaultStore(initialMode: initialMode)
        _store = State(initialValue: vaultStore)
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    var body: some Scene {
        WindowGroup("Notes") {
            ContentView(store: store)
                .frame(minWidth: 960, minHeight: 640)
                .onAppear {
                    appDelegate.store = store
                }
        }
        .windowStyle(.titleBar)
        .defaultSize(width: 1280, height: 840)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Note in Inbox") {
                    store.createNote(title: "Untitled Note", folder: "inbox")
                }
                .keyboardShortcut("n", modifiers: .command)

                Button("Quick Switcher / Open Quickly…") {
                    store.showQuickSwitcher.toggle()
                }
                .keyboardShortcut("k", modifiers: .command)

                Button("Open Vault Folder…") {
                    store.openVaultFolderPanel(writable: true)
                }
                .keyboardShortcut("o", modifiers: .command)

                Button("Open Quickly") {
                    store.showQuickSwitcher.toggle()
                }
                .keyboardShortcut("o", modifiers: [.command, .shift])

                Divider()

                Button("Reload Vault") {
                    store.reloadVault()
                }
                .keyboardShortcut("r", modifiers: .command)

                Button("Sync Vault") {
                    store.triggerSync()
                }
                .keyboardShortcut("s", modifiers: [.command, .shift])
            }

            CommandMenu("Note") {
                Button("Find in Note…") {
                    store.editorController.openFind()
                }
                .keyboardShortcut("f", modifiers: .command)

                Button("Rename Note…") {
                    store.showRenamePrompt = true
                }
                .keyboardShortcut("r", modifiers: [.command, .shift])

                Divider()

                Button(store.selectedNote?.isArchived == true ? "Restore from Archive" : "Archive Note") {
                    store.toggleArchiveForSelectedNote()
                }
                .keyboardShortcut("a", modifiers: [.command, .shift])

                Button("Move to Trash", role: .destructive) {
                    store.deleteSelectedNote()
                }
                .keyboardShortcut(.delete, modifiers: [.command, .shift])
                .disabled(store.selectedNote == nil)

                Button("Toggle WYSIWYG / Raw Markdown") {
                    store.toggleEditorSurfaceMode()
                }
                .keyboardShortcut("m", modifiers: [.command, .option])

                Divider()

                Button("Toggle Sidebar") {
                    store.showSidebar.toggle()
                }
                .keyboardShortcut("0", modifiers: .command)

                Button((store.showSidebar && store.useThreePaneLayout) ? "Switch to 2-Pane View" : "Switch to 3-Pane View") {
                    if store.showSidebar {
                        store.useThreePaneLayout.toggle()
                    } else {
                        store.useThreePaneLayout = true
                        store.showSidebar = true
                    }
                }
                .keyboardShortcut("3", modifiers: [.command, .control])

                Button("Toggle Inspector") {
                    store.showInspector.toggle()
                    if store.showInspector && store.inspectorTab == .history {
                        store.refreshSelectedNoteHistory()
                    }
                }
                .keyboardShortcut("0", modifiers: [.command, .option])

                Button("Show Git History") {
                    store.inspectorTab = .history
                    store.showInspector = true
                    store.refreshSelectedNoteHistory()
                }
                .keyboardShortcut("h", modifiers: [.command, .shift])

                Divider()

                Button("Bigger Text") {
                    store.editorZoom = min(1.5, store.editorZoom + 0.1)
                }
                .keyboardShortcut("+", modifiers: .command)

                Button("Smaller Text") {
                    store.editorZoom = max(0.8, store.editorZoom - 0.1)
                }
                .keyboardShortcut("-", modifiers: .command)

                Button("Reset Text Size") {
                    store.editorZoom = 1.0
                }
                .keyboardShortcut("0", modifiers: [.command, .control])
            }

            CommandMenu("Format") {
                Button("Bold") { store.editorController.runFormatCommand("bold") }
                    .keyboardShortcut("b", modifiers: .command)
                Button("Italic") { store.editorController.runFormatCommand("italic") }
                    .keyboardShortcut("i", modifiers: .command)
                Button("Inline Code") { store.editorController.runFormatCommand("code") }
                    .keyboardShortcut("e", modifiers: .command)
                Divider()
                Button("Heading 1") { store.editorController.runFormatCommand("h1") }
                    .keyboardShortcut("1", modifiers: [.command, .option])
                Button("Heading 2") { store.editorController.runFormatCommand("h2") }
                    .keyboardShortcut("2", modifiers: [.command, .option])
                Button("Heading 3") { store.editorController.runFormatCommand("h3") }
                    .keyboardShortcut("3", modifiers: [.command, .option])
                Divider()
                Button("Bullet List") { store.editorController.runFormatCommand("bulletList") }
                Button("Numbered List") { store.editorController.runFormatCommand("orderedList") }
                Button("Checklist") { store.editorController.runFormatCommand("taskList") }
                    .keyboardShortcut("l", modifiers: [.command, .shift])
                Button("Blockquote") { store.editorController.runFormatCommand("blockquote") }
                Button("Code Block") { store.editorController.runFormatCommand("codeBlock") }
                Button("Insert Table") { store.editorController.runFormatCommand("table") }
                Button("Note Alert") { store.editorController.runFormatCommand("callout-note") }
                Button("Divider") { store.editorController.runFormatCommand("hr") }
            }
        }
    }

    private static func parseCommandLineArgs() -> VaultMode {
        let args = CommandLine.arguments
        let readOnly = args.contains("--read-only")
        if args.contains("--sandbox") {
            let dest = VaultStore.defaultSandboxURL
            if FileManager.default.fileExists(atPath: dest.path) {
                return readOnly ? .liveReadOnly(dest) : .sandboxWritable(dest)
            }
            return .liveReadOnly(VaultStore.defaultLiveVaultURL)
        }
        if let vaultIdx = args.firstIndex(of: "--vault"), args.indices.contains(vaultIdx + 1) {
            let url = URL(fileURLWithPath: args[vaultIdx + 1])
            return readOnly ? .liveReadOnly(url) : .liveWritable(url)
        }
        return readOnly ? .liveReadOnly(VaultStore.defaultLiveVaultURL) : .liveWritable(VaultStore.defaultLiveVaultURL)
    }
}
