import Foundation

/// One plan limit as reported by Claude Code's `/usage` command.
struct UsageLimit: Codable, Hashable, Identifiable {
    enum Kind: String, Codable {
        case session
        case weeklyAll
        case weeklyModel
    }

    var kind: Kind
    var modelName: String?
    var usedPercent: Double
    var resetsAt: Date?

    var id: String { kind.rawValue + (modelName ?? "") }

    /// Once the reset time has passed the window starts over, even if no newer reading exists yet.
    func hasReset(at date: Date) -> Bool {
        guard let resetsAt else { return false }
        return resetsAt <= date
    }

    func remainingPercent(at date: Date) -> Int {
        if hasReset(at: date) { return 100 }
        return Int((100 - min(max(usedPercent, 0), 100)).rounded())
    }
}

struct UsageSnapshot: Codable, Equatable {
    var limits: [UsageLimit]
    var fetchedAt: Date

    /// Session and overall weekly limit: the two that apply to every model.
    var mainLimits: [UsageLimit] {
        limits.filter { $0.kind != .weeklyModel }
    }

    /// The limit that will run out first, shown in the menu bar.
    func tightestLimit(at date: Date) -> UsageLimit? {
        let candidates = mainLimits.isEmpty ? limits : mainLimits
        return candidates.min { $0.remainingPercent(at: date) < $1.remainingPercent(at: date) }
    }

    func isStale(at date: Date) -> Bool {
        date.timeIntervalSince(fetchedAt) > 60 * 60
    }

    static func sample(now: Date = Date()) -> UsageSnapshot {
        UsageSnapshot(
            limits: [
                UsageLimit(kind: .session, modelName: nil, usedPercent: 28, resetsAt: now.addingTimeInterval(2.5 * 3600)),
                UsageLimit(kind: .weeklyAll, modelName: nil, usedPercent: 55, resetsAt: now.addingTimeInterval(3 * 86400)),
            ],
            fetchedAt: now
        )
    }
}

/// Small JSON file written by the app and read by the sandboxed widget.
enum SnapshotStore {
    static let folderName = "UsageRing"

    /// The real home folder. Inside the widget's sandbox `NSHomeDirectory()` points to its container instead.
    static var directory: URL {
        var home = NSHomeDirectory()
        if let entry = getpwuid(getuid()), let path = entry.pointee.pw_dir {
            home = String(cString: path)
        }
        return URL(fileURLWithPath: home, isDirectory: true)
            .appendingPathComponent("Library/Application Support", isDirectory: true)
            .appendingPathComponent(folderName, isDirectory: true)
    }

    static var fileURL: URL { directory.appendingPathComponent("usage.json") }

    static func load() -> UsageSnapshot? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return try? decoder.decode(UsageSnapshot.self, from: data)
    }

    static func save(_ snapshot: UsageSnapshot) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try encoder.encode(snapshot).write(to: fileURL, options: .atomic)
    }
}
