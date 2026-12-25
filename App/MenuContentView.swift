import AppKit
import SwiftUI

struct MenuContentView: View {
    @ObservedObject var monitor: UsageMonitor
    @State private var opensAtLogin = LoginItem.isEnabled

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let snapshot = monitor.snapshot {
                TimelineView(.everyMinute) { context in
                    VStack(alignment: .leading, spacing: 14) {
                        ForEach(snapshot.limits) { limit in
                            LimitRow(limit: limit, snapshot: snapshot, date: context.date, numberSize: 22)
                        }
                    }
                }
            } else if monitor.problem == nil {
                Text("Reading usage from Claude Code…")
                    .foregroundStyle(.secondary)
            }

            if let problem = monitor.problem {
                ProblemView(problem: problem)
            }

            Divider()
            settings
            Divider()
            footer
        }
        .padding(16)
        .frame(width: 300)
        .onAppear {
            opensAtLogin = LoginItem.isEnabled
            monitor.refreshIfOlder(than: 60)
        }
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle("Open at login", isOn: Binding(
                get: { opensAtLogin },
                set: { setOpensAtLogin($0) }
            ))
            .toggleStyle(.checkbox)

            Picker("Refresh every", selection: $monitor.refreshMinutes) {
                ForEach(UsageMonitor.refreshChoices, id: \.self) { minutes in
                    Text("\(minutes) min").tag(minutes)
                }
            }
            .pickerStyle(.menu)
        }
    }

    private var footer: some View {
        HStack {
            if let fetchedAt = monitor.snapshot?.fetchedAt {
                Text("Updated at \(UsageText.clock(fetchedAt))")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button(monitor.isRefreshing ? "Refreshing…" : "Refresh") {
                Task { await monitor.refresh() }
            }
            .disabled(monitor.isRefreshing)
            Button("Quit") { NSApplication.shared.terminate(nil) }
        }
        .controlSize(.small)
    }

    private func setOpensAtLogin(_ enabled: Bool) {
        LoginItem.set(enabled)
        opensAtLogin = LoginItem.isEnabled
    }
}

private struct ProblemView: View {
    let problem: UsageProblem

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.system(size: 13, weight: .semibold))
            Text(explanation)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if problem.needsSetup {
                Button("Set up Claude") { SetupWindow.shared.show() }
                    .buttonStyle(.borderedProminent)
            }
        }
    }

    private var title: String {
        switch problem {
        case .notInstalled, .notSignedIn: return "Not connected to Claude"
        case .timedOut: return "Claude did not answer"
        case .noLimits: return "No limits received"
        case .failed: return "Could not read usage"
        }
    }

    private var explanation: String {
        switch problem {
        case .notInstalled, .notSignedIn:
            return "Connect once to see how much you have left."
        case .timedOut:
            return "Check your internet connection. It will try again at the next refresh."
        case .noLimits(let details):
            return "This account has no plan limits, or Claude did not send them this time. \(details)"
        case .failed(let details):
            return "It will try again at the next refresh. \(details)"
        }
    }
}
