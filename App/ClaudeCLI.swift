import Foundation

enum UsageProblem: Error, Equatable {
    case notInstalled
    case notSignedIn
    case timedOut
    case noLimits(details: String)
    case failed(details: String)

    /// Problems the setup window can solve by itself.
    var needsSetup: Bool { self == .notInstalled || self == .notSignedIn }
}

/// Runs the official Claude Code command line tool. Claude Code signs in and talks to Anthropic itself:
/// this app never reads, stores or sends any password or token.
enum ClaudeCLI {
    struct Output {
        let text: String
        let exitCode: Int32
        let wasKilled: Bool
    }

    static func fetchLimits() async throws -> [UsageLimit] {
        guard let executable = locate() else { throw UsageProblem.notInstalled }

        // `/usage` is handled locally by Claude Code, so no model is called.
        let baseArguments = ["-p", "/usage", "--no-session-persistence"]
        var output = try await run(executable, baseArguments + ["--safe-mode"], timeout: 60)
        if output.text.lowercased().contains("unknown option") {
            output = try await run(executable, baseArguments, timeout: 60)
        }
        if output.wasKilled { throw UsageProblem.timedOut }

        let limits = UsageParser.parse(output.text)
        if !limits.isEmpty { return limits }

        if try await !isSignedIn() { throw UsageProblem.notSignedIn }
        let details = firstLine(of: output.text)
        throw output.exitCode == 0 ? UsageProblem.noLimits(details: details) : UsageProblem.failed(details: details)
    }

    static func isSignedIn() async throws -> Bool {
        guard let executable = locate() else { return false }
        let status = try await run(executable, ["auth", "status"], timeout: 30)
        // Only a clean "not signed in" answer counts; a timeout says nothing about the account.
        return status.wasKilled || status.exitCode != 1
    }

    /// Runs Anthropic's own installer, the command given in the Claude Code documentation.
    static func install() async throws {
        let command = "set -o pipefail; curl -fsSL https://claude.ai/install.sh | bash"
        let output = try await run(URL(fileURLWithPath: "/bin/bash"), ["-c", command], timeout: 15 * 60)
        try Task.checkCancellation()
        if locate() == nil { throw UsageProblem.failed(details: lastLine(of: output.text)) }
    }

    /// Claude Code opens the sign-in page in the browser and receives the answer from it directly.
    static func signIn() async throws {
        guard let executable = locate() else { throw UsageProblem.notInstalled }

        // The program normally ends by itself; asking for the status too avoids waiting on one that does not.
        let message = try await withThrowingTaskGroup(of: String.self) { group in
            group.addTask {
                let output = try await run(executable, ["auth", "login"], timeout: 10 * 60, keepsInputOpen: true)
                try Task.checkCancellation()
                if output.wasKilled { throw UsageProblem.timedOut }
                return lastLine(of: output.text)
            }
            group.addTask {
                repeat {
                    try await Task.sleep(for: .seconds(4))
                } while try await !isSignedIn()
                try await Task.sleep(for: .seconds(2))
                return ""
            }
            let first = try await group.next() ?? ""
            group.cancelAll()
            return first
        }
        try Task.checkCancellation()
        if try await !isSignedIn() { throw UsageProblem.failed(details: message) }
    }

    private static let pathKey = "claudePath"

    /// Remembers a copy found by the shell or chosen by the person.
    static func remember(_ url: URL) {
        UserDefaults.standard.set(url.path, forKey: pathKey)
    }

    /// Checks the usual folders, then asks the person's own shell, which knows about custom ones.
    static func find() async -> URL? {
        if let known = locate() { return known }
        let shell = URL(fileURLWithPath: "/bin/zsh")
        guard let output = try? await run(shell, ["-lic", "whence -p claude"], timeout: 10) else { return nil }
        let path = output.text
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .last { $0.hasPrefix("/") && FileManager.default.isExecutableFile(atPath: $0) }
        guard let path else { return nil }
        let url = URL(fileURLWithPath: path)
        remember(url)
        return url
    }

    static func locate() -> URL? {
        let fileManager = FileManager.default
        let home = fileManager.homeDirectoryForCurrentUser.path
        var candidates = [UserDefaults.standard.string(forKey: pathKey)].compactMap { $0 } + [
            "\(home)/.local/bin/claude",
            "/opt/homebrew/bin/claude",
            "/usr/local/bin/claude",
            "\(home)/.claude/local/claude",
            "\(home)/.npm-global/bin/claude",
            "\(home)/.bun/bin/claude",
            "\(home)/.volta/bin/claude",
            "\(home)/.claude/bin/claude",
            "\(home)/bin/claude",
            "\(home)/Library/pnpm/claude",
        ]
        let nvmVersions = "\(home)/.nvm/versions/node"
        if let versions = try? fileManager.contentsOfDirectory(atPath: nvmVersions) {
            candidates += versions.sorted(by: >).map { "\(nvmVersions)/\($0)/bin/claude" }
        }
        return candidates
            .first { fileManager.isExecutableFile(atPath: $0) }
            .map { URL(fileURLWithPath: $0) }
    }

    /// Lets a cancelled task stop the program it is waiting for.
    private final class ProcessBox: @unchecked Sendable {
        let process = Process()
    }

    private static func run(
        _ executable: URL,
        _ arguments: [String],
        timeout: TimeInterval,
        keepsInputOpen: Bool = false
    ) async throws -> Output {
        let box = ProcessBox()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                DispatchQueue.global(qos: .utility).async {
                    continuation.resume(with: Result {
                        try runAndWait(
                            box.process, executable, arguments,
                            timeout: timeout, keepsInputOpen: keepsInputOpen
                        )
                    })
                }
            }
        } onCancel: {
            stop(box.process)
        }
    }

    private static func runAndWait(
        _ process: Process,
        _ executable: URL,
        _ arguments: [String],
        timeout: TimeInterval,
        keepsInputOpen: Bool
    ) throws -> Output {
        process.executableURL = executable
        process.arguments = arguments

        // Signing in waits on its input, so closing it would end the sign-in early.
        let input = Pipe()
        process.standardInput = keepsInputOpen ? input : FileHandle.nullDevice

        // Apps started from Finder get a minimal PATH; npm installs of Claude Code need to find `node`.
        var environment = ProcessInfo.processInfo.environment
        let searchPath = [
            executable.deletingLastPathComponent().path,
            "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin",
        ]
        environment["PATH"] = searchPath.joined(separator: ":")
        process.environment = environment

        // An empty working folder keeps project settings out of the call.
        let workingDirectory = SnapshotStore.directory.appendingPathComponent("run", isDirectory: true)
        try FileManager.default.createDirectory(at: workingDirectory, withIntermediateDirectories: true)
        process.currentDirectoryURL = workingDirectory

        // A file rather than a pipe: a helper left running in the background would keep a pipe open
        // and this call would never return.
        let outputURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        FileManager.default.createFile(atPath: outputURL.path, contents: nil)
        defer { try? FileManager.default.removeItem(at: outputURL) }
        let outputHandle = try FileHandle(forWritingTo: outputURL)
        defer { try? outputHandle.close() }
        process.standardOutput = outputHandle
        process.standardError = outputHandle

        do {
            try process.run()
        } catch {
            throw UsageProblem.failed(details: error.localizedDescription)
        }

        let watchdog = DispatchWorkItem { stop(process) }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: watchdog)

        process.waitUntilExit()
        let data = (try? Data(contentsOf: outputURL)) ?? Data()
        watchdog.cancel()
        try? input.fileHandleForWriting.close()

        return Output(
            text: String(decoding: data, as: UTF8.self),
            exitCode: process.terminationStatus,
            // 143 is how a program that handles SIGTERM usually reports it.
            wasKilled: process.terminationReason == .uncaughtSignal || process.terminationStatus == 143
        )
    }

    /// Asks the program to end, then forces it: interactive shells ignore the polite request.
    private static func stop(_ process: Process) {
        guard process.isRunning else { return }
        process.terminate()
        DispatchQueue.global().asyncAfter(deadline: .now() + 2) {
            if process.isRunning { kill(process.processIdentifier, SIGKILL) }
        }
    }

    private static func lastLine(of text: String) -> String {
        let line = text
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .last { !$0.isEmpty }
        return String((line ?? "").prefix(200))
    }

    private static func firstLine(of text: String) -> String {
        let line = text
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty }
        return String((line ?? "").prefix(200))
    }
}
