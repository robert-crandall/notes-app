import Foundation
import CoreServices

/// Lightweight FSEvents watcher for the vault directory.
/// Notifies the main actor when `.md` files change on disk outside the app.
final class VaultWatcher {
    private var stream: FSEventStreamRef?
    private let queue = DispatchQueue(label: "app.notes.markdown.fsevents", qos: .utility)
    private let onChanged: @Sendable ([String]) -> Void

    init(url: URL, onChanged: @escaping @Sendable ([String]) -> Void) {
        self.onChanged = onChanged
        start(url: url)
    }

    deinit {
        stop()
    }

    private func start(url: URL) {
        let pathsToWatch = [url.path] as CFArray
        var context = FSEventStreamContext(
            version: 0,
            info: Unmanaged.passUnretained(self).toOpaque(),
            retain: nil,
            release: nil,
            copyDescription: nil
        )

        let callback: FSEventStreamCallback = { _, clientCallBackInfo, numEvents, eventPaths, _, _ in
            guard let info = clientCallBackInfo else { return }
            let watcher = Unmanaged<VaultWatcher>.fromOpaque(info).takeUnretainedValue()
            let paths = unsafeBitCast(eventPaths, to: NSArray.self) as? [String] ?? []
            let relevant = paths.prefix(Int(numEvents)).filter { path in
                !path.contains("/.git/") && !path.contains("/.obsidian") && path.hasSuffix(".md")
            }
            if !relevant.isEmpty {
                watcher.onChanged(Array(relevant))
            }
        }

        let flags = FSEventStreamCreateFlags(
            kFSEventStreamCreateFlagUseCFTypes |
            kFSEventStreamCreateFlagFileEvents |
            kFSEventStreamCreateFlagNoDefer
        )

        guard let stream = FSEventStreamCreate(
            nil,
            callback,
            &context,
            pathsToWatch,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
            0.35,
            flags
        ) else { return }

        self.stream = stream
        FSEventStreamSetDispatchQueue(stream, queue)
        FSEventStreamStart(stream)
    }

    func stop() {
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
        self.stream = nil
    }
}
