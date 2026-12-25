import Foundation
import WidgetKit

@MainActor
final class UsageMonitor: ObservableObject {
    static let shared = UsageMonitor()
    static let refreshChoices = [5, 10, 15, 30]

    @Published private(set) var snapshot: UsageSnapshot?
    @Published private(set) var problem: UsageProblem?
    @Published private(set) var isRefreshing = false
    @Published var refreshMinutes: Int {
        didSet {
            UserDefaults.standard.set(refreshMinutes, forKey: Self.refreshKey)
            startLoop()
        }
    }

    private static let refreshKey = "refreshMinutes"
    private var loop: Task<Void, Never>?
    private var lastAttempt: Date?
    private var lastWidgetReload: Date?

    private init() {
        let saved = UserDefaults.standard.integer(forKey: Self.refreshKey)
        refreshMinutes = Self.refreshChoices.contains(saved) ? saved : 10
        snapshot = SnapshotStore.load()
        startLoop()
    }

    private func startLoop() {
        loop?.cancel()
        loop = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refresh()
                let minutes = self?.refreshMinutes ?? 10
                try? await Task.sleep(for: .seconds(minutes * 60))
            }
        }
    }

    /// Used when the person opens the menu or clicks the widget, without hammering the usage service.
    func refreshIfOlder(than seconds: TimeInterval) {
        if let lastAttempt, Date().timeIntervalSince(lastAttempt) < seconds { return }
        Task { await refresh() }
    }

    /// Returns once the reading started at launch has finished, whatever its result.
    func waitForFirstReading() async {
        while lastAttempt == nil || isRefreshing {
            try? await Task.sleep(for: .milliseconds(200))
        }
    }

    /// Waits for a reading already in progress, then takes a new one.
    func refreshNow() async {
        while isRefreshing {
            try? await Task.sleep(for: .milliseconds(200))
        }
        await refresh()
    }

    func refresh() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        lastAttempt = Date()
        defer { isRefreshing = false }

        do {
            let limits = try await ClaudeCLI.fetchLimits()
            let newSnapshot = UsageSnapshot(limits: limits, fetchedAt: Date())
            try SnapshotStore.save(newSnapshot)
            let changed = snapshot?.limits != newSnapshot.limits
            snapshot = newSnapshot
            problem = nil
            reloadWidget(force: changed)
            LoginItem.enableOnce()
        } catch let error as UsageProblem {
            problem = error
        } catch {
            problem = .failed(details: error.localizedDescription)
        }
    }

    /// macOS limits how often widgets may be redrawn, so skip redraws that would show the same numbers.
    private func reloadWidget(force: Bool) {
        let isDue = lastWidgetReload.map { Date().timeIntervalSince($0) > 20 * 60 } ?? true
        guard force || isDue else { return }
        lastWidgetReload = Date()
        WidgetCenter.shared.reloadAllTimelines()
    }
}
