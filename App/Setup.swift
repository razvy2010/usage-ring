import AppKit
import SwiftUI

/// Asks whether Claude Code is installed, installs it only if it is not, then signs in through the browser.
@MainActor
final class SetupModel: ObservableObject {
    enum Step: Equatable {
        case question
        case searching
        case notFound
        case installing
        case checkingAccount
        case signingIn
        case reading
        case done
        case failed(String)
    }

    @Published private(set) var step: Step = .question
    @Published private(set) var stepStartedAt = Date()
    private var task: Task<Void, Never>?

    var isWorking: Bool {
        switch step {
        case .searching, .installing, .checkingAccount, .signingIn, .reading: return true
        case .question, .notFound, .done, .failed: return false
        }
    }

    /// "Yes": look for it and never install.
    func useInstalled() {
        begin {
            self.move(to: .searching)
            let found = await ClaudeCLI.find()
            try Task.checkCancellation()
            guard found != nil else {
                self.move(to: .notFound)
                return
            }
            try await self.connect()
        }
    }

    /// "No": install, unless a copy turns up after all.
    func install() {
        begin {
            self.move(to: .searching)
            let found = await ClaudeCLI.find()
            try Task.checkCancellation()
            if found == nil {
                self.move(to: .installing)
                try await ClaudeCLI.install()
            }
            try await self.connect()
        }
    }

    func chooseFile() {
        let panel = NSOpenPanel()
        panel.message = "Choose the file named claude"
        panel.showsHiddenFiles = true
        panel.canChooseDirectories = false
        panel.directoryURL = FileManager.default.homeDirectoryForCurrentUser
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard FileManager.default.isExecutableFile(atPath: url.path), url.lastPathComponent.hasPrefix("claude") else {
            move(to: .failed("That file is not Claude Code. Choose the file named claude."))
            return
        }
        ClaudeCLI.remember(url)
        begin { try await self.connect() }
    }

    func cancel() {
        task?.cancel()
        move(to: .question)
    }

    func reset() {
        if !isWorking { move(to: .question) }
    }

    private func begin(_ work: @escaping @MainActor () async throws -> Void) {
        guard !isWorking else { return }
        task = Task {
            do {
                try await work()
            } catch {
                if Task.isCancelled { return }
                move(to: .failed(Self.message(for: error)))
            }
        }
    }

    private func connect() async throws {
        move(to: .checkingAccount)
        if try await !ClaudeCLI.isSignedIn() {
            try Task.checkCancellation()
            move(to: .signingIn)
            try await ClaudeCLI.signIn()
        }
        try Task.checkCancellation()
        move(to: .reading)
        await UsageMonitor.shared.refreshNow()
        try Task.checkCancellation()
        move(to: UsageMonitor.shared.problem.map { .failed(Self.message(for: $0)) } ?? .done)
    }

    private func move(to newStep: Step) {
        step = newStep
        stepStartedAt = Date()
    }

    private static func message(for error: Error) -> String {
        switch error as? UsageProblem {
        case .notInstalled: return "Claude Code was not found on this Mac."
        case .notSignedIn: return "Sign-in did not finish. Try again."
        case .timedOut: return "Claude Code did not answer in time. Try again."
        case .noLimits(let details):
            return "You are signed in, but Claude sent no limits. They only exist on paid plans. \(details)"
        case .failed(let details): return "Something went wrong. \(details)"
        case nil: return "Something went wrong. \(error.localizedDescription)"
        }
    }
}

struct SetupView: View {
    @ObservedObject var model: SetupModel
    @ObservedObject var monitor: UsageMonitor
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 14) {
                Image(nsImage: NSApplication.shared.applicationIconImage)
                    .resizable()
                    .frame(width: 56, height: 56)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.system(size: 17, weight: .semibold))
                    Text(subtitle)
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if model.step == .done, let snapshot = monitor.snapshot {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(snapshot.limits) { limit in
                        LimitRow(limit: limit, snapshot: snapshot, date: Date(), numberSize: 22)
                    }
                }
            }

            if !AppLocation.isInstalled {
                Text("Move Usage Ring to the Applications folder and open it from there, or the widget may not appear.")
                    .font(.system(size: 12))
                    .foregroundStyle(UsageLevel.low.color)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 10) {
                if model.isWorking {
                    ProgressView().controlSize(.small)
                    Text(progress).font(.system(size: 13))
                    Text(model.stepStartedAt, style: .timer)
                        .font(.system(size: 13))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                Spacer()
                buttons
            }
            .frame(minHeight: 28)
        }
        .padding(24)
        .frame(width: 460)
    }

    @ViewBuilder private var buttons: some View {
        switch model.step {
        case .question:
            Button("No, install it") { model.install() }
                .controlSize(.large)
            Button("Yes, it's installed") { model.useInstalled() }
                .keyboardShortcut(.defaultAction)
                .controlSize(.large)
        case .notFound:
            Button("Choose file…") { model.chooseFile() }
                .controlSize(.large)
            Button("Install it") { model.install() }
                .keyboardShortcut(.defaultAction)
                .controlSize(.large)
        case .failed:
            Button("Start over") { model.reset() }
                .keyboardShortcut(.defaultAction)
                .controlSize(.large)
        case .done:
            Button("Close", action: close)
                .keyboardShortcut(.defaultAction)
                .controlSize(.large)
        case .searching, .installing, .checkingAccount, .signingIn, .reading:
            Button("Cancel") { model.cancel() }
        }
    }

    private var title: String {
        switch model.step {
        case .question: return "Is Claude Code installed on this Mac?"
        case .notFound: return "Claude Code was not found"
        case .done: return "You're connected"
        case .failed: return "Setup did not finish"
        default: return "Setting up Usage Ring"
        }
    }

    private var subtitle: String {
        switch model.step {
        case .question:
            return "Usage Ring reads your remaining limits from it. If it's installed, nothing new is downloaded."
        case .notFound:
            return "The Claude desktop app does not count: this needs the separate claude command. Install it, or choose the file if you know where it is."
        case .installing:
            return "This is a large download and can take a few minutes."
        case .signingIn:
            return "Continue in your browser. This window updates when you're done."
        case .done:
            return "To add the widget, right-click the desktop, choose Edit Widgets and search for Usage Ring."
        case .failed(let message):
            return message
        default:
            return "This should only take a few seconds."
        }
    }

    private var progress: String {
        switch model.step {
        case .searching: return "Looking for Claude Code…"
        case .installing: return "Installing Claude Code…"
        case .checkingAccount: return "Checking your account…"
        case .signingIn: return "Waiting for the browser…"
        case .reading: return "Reading your limits…"
        default: return ""
        }
    }
}

@MainActor
final class SetupWindow {
    static let shared = SetupWindow()
    private let model = SetupModel()
    private var window: NSWindow?

    func show() {
        if window == nil {
            let view = SetupView(model: model, monitor: .shared) { [weak self] in self?.window?.close() }
            let newWindow = NSWindow(contentViewController: NSHostingController(rootView: view))
            newWindow.title = "Usage Ring"
            newWindow.styleMask = [.titled, .closable]
            newWindow.isReleasedWhenClosed = false
            newWindow.center()
            window = newWindow
        }
        model.reset()
        NSApplication.shared.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}
