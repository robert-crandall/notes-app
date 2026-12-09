import Foundation

struct ShellResult: Sendable {
    let exitCode: Int32
    let stdout: String
    let stderr: String
}

enum GitServiceError: LocalizedError {
    case commandFailed(command: String, exitCode: Int32, stderr: String)

    var errorDescription: String? {
        switch self {
        case .commandFailed(let command, let exitCode, let stderr):
            let trimmed = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            return "\(command) failed (exit \(exitCode))\(trimmed.isEmpty ? "" : ": \(trimmed)")"
        }
    }
}

actor GitService {
    func runProcess(executable: String, arguments: [String], workingDirectory: URL?, environment: [String: String]? = nil) async -> ShellResult {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let result = Self.runProcessSync(
                    executable: executable,
                    arguments: arguments,
                    workingDirectory: workingDirectory,
                    environment: environment
                )
                continuation.resume(returning: result)
            }
        }
    }

    private static func runProcessSync(executable: String, arguments: [String], workingDirectory: URL?, environment: [String: String]?) -> ShellResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        if let workingDirectory {
            process.currentDirectoryURL = workingDirectory
        }
        if let environment {
            var merged = ProcessInfo.processInfo.environment
            for (k, v) in environment { merged[k] = v }
            process.environment = merged
        }

        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe

        do {
            try process.run()
        } catch {
            return ShellResult(exitCode: -1, stdout: "", stderr: error.localizedDescription)
        }

        final class Box: @unchecked Sendable {
            var data = Data()
        }
        let outBox = Box()
        let errBox = Box()
        let group = DispatchGroup()

        group.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            outBox.data = outPipe.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }

        group.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            errBox.data = errPipe.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }

        group.wait()
        process.waitUntilExit()

        return ShellResult(
            exitCode: process.terminationStatus,
            stdout: String(data: outBox.data, encoding: .utf8) ?? "",
            stderr: String(data: errBox.data, encoding: .utf8) ?? ""
        )
    }

    func status(in repoURL: URL) async -> GitStatusSummary {
        let gitDir = repoURL.appendingPathComponent(".git")
        guard FileManager.default.fileExists(atPath: gitDir.path) else {
            return .empty
        }

        let statusRes = await runProcess(
            executable: "/usr/bin/git",
            arguments: ["status", "--porcelain=v1", "-b"],
            workingDirectory: repoURL
        )

        var branch = "main"
        var ahead = 0
        var behind = 0
        var modified = 0
        var untracked = 0
        var dirtyPaths = Set<String>()

        if statusRes.exitCode == 0 {
            let lines = statusRes.stdout.components(separatedBy: .newlines)
            for line in lines where !line.isEmpty {
                if line.hasPrefix("## ") {
                    let header = String(line.dropFirst(3))
                    if let dotsRange = header.range(of: "...") {
                        branch = String(header[..<dotsRange.lowerBound])
                    } else if let spaceIdx = header.firstIndex(of: " ") {
                        branch = String(header[..<spaceIdx])
                    } else {
                        branch = header
                    }
                    if let bracketStart = header.firstIndex(of: "["),
                       let bracketEnd = header.firstIndex(of: "]") {
                        let bracket = String(header[header.index(after: bracketStart)..<bracketEnd])
                        for part in bracket.split(separator: ",") {
                            let trimmed = part.trimmingCharacters(in: .whitespaces)
                            if trimmed.hasPrefix("ahead "), let n = Int(trimmed.dropFirst(6)) {
                                ahead = n
                            } else if trimmed.hasPrefix("behind "), let n = Int(trimmed.dropFirst(7)) {
                                behind = n
                            }
                        }
                    }
                } else if line.count >= 3 {
                    let statusCode = String(line.prefix(2))
                    var pathPart = String(line.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                    if pathPart.hasPrefix("\"") && pathPart.hasSuffix("\"") {
                        pathPart = String(pathPart.dropFirst().dropLast())
                    }
                    if let arrowRange = pathPart.range(of: " -> ") {
                        pathPart = String(pathPart[arrowRange.upperBound...])
                        if pathPart.hasPrefix("\"") && pathPart.hasSuffix("\"") {
                            pathPart = String(pathPart.dropFirst().dropLast())
                        }
                    }
                    dirtyPaths.insert(pathPart)
                    if statusCode == "??" {
                        untracked += 1
                    } else {
                        modified += 1
                    }
                }
            }
        }

        let logRes = await runProcess(
            executable: "/usr/bin/git",
            arguments: ["log", "-1", "--format=%cr\u{001F}%s"],
            workingDirectory: repoURL
        )

        var lastRel = ""
        var lastMsg = ""
        if logRes.exitCode == 0 {
            let parts = logRes.stdout.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: "\u{001F}")
            if parts.count >= 1 { lastRel = parts[0] }
            if parts.count >= 2 { lastMsg = parts[1] }
        }

        return GitStatusSummary(
            isGitRepo: true,
            branch: branch,
            modifiedCount: modified,
            untrackedCount: untracked,
            aheadCount: ahead,
            behindCount: behind,
            lastCommitRelative: lastRel,
            lastCommitMessage: lastMsg,
            dirtyPaths: dirtyPaths
        )
    }

    func history(for relativePath: String, in repoURL: URL) async -> [GitCommitDiff] {
        var results: [GitCommitDiff] = []

        // 1. Check working tree diff for this file
        let diffRes = await runProcess(
            executable: "/usr/bin/git",
            arguments: ["diff", "HEAD", "--", relativePath],
            workingDirectory: repoURL
        )
        let workingDiff = diffRes.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        if diffRes.exitCode == 0 && !workingDiff.isEmpty {
            results.append(GitCommitDiff(
                id: "working-tree",
                shortHash: "DRAFT",
                message: "Uncommitted local changes",
                author: "Working tree",
                relativeDate: "now",
                diffText: diffRes.stdout,
                isWorkingTree: true
            ))
        } else {
            // Check if untracked
            let untrackedRes = await runProcess(
                executable: "/usr/bin/git",
                arguments: ["ls-files", "--others", "--exclude-standard", "--", relativePath],
                workingDirectory: repoURL
            )
            if !untrackedRes.stdout.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let fileURL = repoURL.appendingPathComponent(relativePath)
                let content = (try? String(contentsOf: fileURL, encoding: .utf8)) ?? ""
                let addedLines = content.components(separatedBy: .newlines).map { "+\($0)" }.joined(separator: "\n")
                results.append(GitCommitDiff(
                    id: "working-tree",
                    shortHash: "NEW",
                    message: "Untracked new note",
                    author: "Working tree",
                    relativeDate: "now",
                    diffText: "--- /dev/null\n+++ b/\(relativePath)\n@@ -0,0 +1 @@\n\(addedLines)",
                    isWorkingTree: true
                ))
            }
        }

        // 2. Commit history with patches (--follow tracks renames / archives!)
        let marker = "<<<COMMIT_RECORD>>>"
        let bodyMarker = "<<<DIFF_BODY>>>"
        let logRes = await runProcess(
            executable: "/usr/bin/git",
            arguments: [
                "log", "-n", "30", "--follow",
                "--format=\(marker)%h\u{001F}%s\u{001F}%an\u{001F}%cr\(bodyMarker)",
                "-p", "--", relativePath
            ],
            workingDirectory: repoURL
        )

        if logRes.exitCode == 0 && !logRes.stdout.isEmpty {
            let chunks = logRes.stdout.components(separatedBy: marker).dropFirst()
            for chunk in chunks {
                let parts = chunk.components(separatedBy: bodyMarker)
                guard parts.count >= 1 else { continue }
                let headerFields = parts[0].components(separatedBy: "\u{001F}")
                guard headerFields.count >= 4 else { continue }
                let shortHash = headerFields[0].trimmingCharacters(in: .whitespacesAndNewlines)
                let message = headerFields[1].trimmingCharacters(in: .whitespacesAndNewlines)
                let author = headerFields[2].trimmingCharacters(in: .whitespacesAndNewlines)
                let relDate = headerFields[3].trimmingCharacters(in: .whitespacesAndNewlines)
                let diffText = parts.count > 1
                    ? parts[1].trimmingCharacters(in: .whitespacesAndNewlines)
                    : ""

                results.append(GitCommitDiff(
                    id: shortHash,
                    shortHash: shortHash,
                    message: message,
                    author: author,
                    relativeDate: relDate,
                    diffText: diffText,
                    isWorkingTree: false
                ))
            }
        }

        return results
    }

    func createSandboxClone(from sourceURL: URL, to destinationURL: URL, forceReset: Bool = false) async throws {
        let fm = FileManager.default
        if fm.fileExists(atPath: destinationURL.path) {
            if forceReset {
                try fm.removeItem(at: destinationURL)
            } else {
                return
            }
        }

        let cloneRes = await runProcess(
            executable: "/usr/bin/git",
            arguments: ["clone", "--no-hardlinks", sourceURL.path, destinationURL.path],
            workingDirectory: nil
        )
        guard cloneRes.exitCode == 0 else {
            throw GitServiceError.commandFailed(command: "git clone", exitCode: cloneRes.exitCode, stderr: cloneRes.stderr)
        }

        // Disconnect origin so sandbox can never push to a remote
        _ = await runProcess(
            executable: "/usr/bin/git",
            arguments: ["remote", "remove", "origin"],
            workingDirectory: destinationURL
        )
    }

    func sync(in repoURL: URL, isSandbox: Bool) async throws -> String {
        if !isSandbox,
           let customSync = ProcessInfo.processInfo.environment["NOTES_SYNC_CMD"],
           !customSync.isEmpty,
           FileManager.default.isExecutableFile(atPath: customSync) {
            let res = await runProcess(
                executable: customSync,
                arguments: [],
                workingDirectory: repoURL,
                environment: ["NOTES_REPO": repoURL.path]
            )
            guard res.exitCode == 0 else {
                throw GitServiceError.commandFailed(command: customSync, exitCode: res.exitCode, stderr: res.stderr)
            }
            let out = res.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
            return out.isEmpty ? "Vault synced" : out.components(separatedBy: .newlines).last ?? "Vault synced"
        }

        let statusRes = await runProcess(
            executable: "/usr/bin/git",
            arguments: ["status", "--porcelain"],
            workingDirectory: repoURL
        )
        let dirty = statusRes.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        var committedCount = 0

        if !dirty.isEmpty {
            let addRes = await runProcess(
                executable: "/usr/bin/git",
                arguments: ["add", "-A"],
                workingDirectory: repoURL
            )
            guard addRes.exitCode == 0 else {
                throw GitServiceError.commandFailed(command: "git add -A", exitCode: addRes.exitCode, stderr: addRes.stderr)
            }
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
            let prefix = isSandbox ? "sandbox sync" : "notes sync"
            let commitRes = await runProcess(
                executable: "/usr/bin/git",
                arguments: ["commit", "-m", "\(prefix): \(formatter.string(from: Date()))"],
                workingDirectory: repoURL
            )
            guard commitRes.exitCode == 0 else {
                throw GitServiceError.commandFailed(command: "git commit", exitCode: commitRes.exitCode, stderr: commitRes.stderr)
            }
            committedCount = dirty.components(separatedBy: .newlines).count
        }

        if isSandbox {
            return committedCount == 0
                ? "Sandbox is already clean"
                : "Committed \(committedCount) change\(committedCount == 1 ? "" : "s") in sandbox"
        }

        // Pull and push if an origin remote is configured
        let remoteRes = await runProcess(
            executable: "/usr/bin/git",
            arguments: ["remote", "get-url", "origin"],
            workingDirectory: repoURL
        )
        if remoteRes.exitCode == 0 {
            let pullRes = await runProcess(
                executable: "/usr/bin/git",
                arguments: ["pull", "--rebase", "--autostash"],
                workingDirectory: repoURL
            )
            guard pullRes.exitCode == 0 else {
                throw GitServiceError.commandFailed(command: "git pull --rebase", exitCode: pullRes.exitCode, stderr: pullRes.stderr)
            }
            let pushRes = await runProcess(
                executable: "/usr/bin/git",
                arguments: ["push"],
                workingDirectory: repoURL
            )
            guard pushRes.exitCode == 0 else {
                throw GitServiceError.commandFailed(command: "git push", exitCode: pushRes.exitCode, stderr: pushRes.stderr)
            }
            return committedCount == 0
                ? "Synced with origin"
                : "Committed & pushed \(committedCount) change\(committedCount == 1 ? "" : "s")"
        }

        return committedCount == 0
            ? "Vault is already clean"
            : "Committed \(committedCount) local change\(committedCount == 1 ? "" : "s")"
    }
}
