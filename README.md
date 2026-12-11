# Slate

A fast, native macOS SwiftUI + AppKit Markdown notes app for a Git-backed plain-Markdown vault.

## Architecture

- **Native macOS shell (SwiftUI + AppKit):** Collapsible Outline-style folder sidebar (`⌘0`) with optional 3-pane folder/note view (`⌃⌘3`), instant full-text + filename Quick Switcher (`⌘K` / `⇧⌘O`), first-class `_archive/` moves (`⌘⇧A`), Move to Trash (`⌘⇧⌫`), folder archive/restore and Move Folder to Trash (preserving nested subfolders and attachments) and in-place rename (`⌘⇧R`) with 1-click Undo, live FSEvents disk watcher, persisted theme/layout preferences, and a Brisk-inspired right Inspector (`⌥⌘0`) with clickable heading outline, backlinks, file stats, and per-note Git history/diffs (`⌘⇧H`).
- **WYSIWYG + `/` editor (`WKWebView` + TipTap 3 + vendored MIT `@lydie/markdown`):** Bundled locally via Vite into app resources (zero network calls at runtime). Uses `@lydie/markdown`'s splice-preserving serializer so untouched Markdown lines stay byte-for-byte identical in Git diffs and no YAML frontmatter is ever injected. Includes `/` slash commands, in-editor Find (`⌘F`), code-block language headers with 1-click Copy, interactive checklists, Markdown callout alerts, tables, clickable `[[wikilinks]]`, and raw Markdown toggle (`⌥⌘M`).
- **Themes:** Shared semantic tokens synced across SwiftUI and the editor (Quiet Studio Light / Ocean Dark, Structured Workbench, and Soft Wells).

## Development

```bash
# Install editor JS dependencies (once)
cd editor && bun install && cd ..

# Build editor bundle + Swift app and launch
make run

# Build standalone macOS app bundle (build/Slate.app) or refresh /Applications/Slate.app
make app
make install
make reinstall  # Install and launch /Applications/Slate.app

# Run editor round-trip tests, Swift build, and Swift unit tests
make test
```

## License

MIT. Includes vendored MIT-licensed `@lydie/markdown` from [lydiehq/lydie](https://github.com/lydiehq/lydie) (see `editor/vendor/lydie-markdown/UPSTREAM.md`).
