import SwiftUI
import WidgetKit

/// Old numbers usually mean the app was closed. Clicking the widget opens it.
private let staleHint = ", click to update"

struct UsageEntry: TimelineEntry {
    let date: Date
    let snapshot: UsageSnapshot?
}

struct UsageProvider: TimelineProvider {
    func placeholder(in context: Context) -> UsageEntry {
        UsageEntry(date: Date(), snapshot: .sample())
    }

    func getSnapshot(in context: Context, completion: @escaping (UsageEntry) -> Void) {
        let stored = SnapshotStore.load()
        completion(UsageEntry(date: Date(), snapshot: context.isPreview ? (stored ?? .sample()) : stored))
    }

    /// The app asks for a new timeline whenever the numbers change. The extra entries cover what can
    /// happen without it: a limit resetting, or the reading getting old because the app is closed.
    func getTimeline(in context: Context, completion: @escaping (Timeline<UsageEntry>) -> Void) {
        let now = Date()
        let snapshot = SnapshotStore.load()
        var dates: Set<Date> = [now]
        if let snapshot {
            let resets = snapshot.limits.compactMap(\.resetsAt)
            let staleAt = snapshot.fetchedAt.addingTimeInterval(60 * 60 + 1)
            dates.formUnion((resets + [staleAt]).filter { $0 > now })
        }
        let entries = dates.sorted().map { UsageEntry(date: $0, snapshot: snapshot) }
        completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(30 * 60))))
    }
}

struct UsageWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: UsageEntry

    var body: some View {
        content.containerBackground(.background, for: .widget)
    }

    @ViewBuilder private var content: some View {
        if let snapshot = entry.snapshot, !snapshot.limits.isEmpty {
            if family == .systemMedium {
                MediumLayout(snapshot: snapshot, date: entry.date)
            } else {
                SmallLayout(snapshot: snapshot, date: entry.date)
            }
        } else {
            VStack(alignment: .leading, spacing: 6) {
                Text("No data yet")
                    .font(.system(size: 14, weight: .semibold))
                Text("Open Usage Ring from the menu bar to connect it.")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
}

private struct SmallLayout: View {
    let snapshot: UsageSnapshot
    let date: Date

    var body: some View {
        let limits = snapshot.mainLimits.isEmpty ? snapshot.limits : snapshot.mainLimits
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(limits.prefix(2).enumerated()), id: \.element.id) { index, limit in
                if index > 0 { Spacer(minLength: 6) }
                LimitRow(limit: limit, snapshot: snapshot, date: date, staleHint: staleHint)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

private struct MediumLayout: View {
    let snapshot: UsageSnapshot
    let date: Date

    var body: some View {
        HStack(alignment: .top, spacing: 18) {
            ForEach(snapshot.limits.prefix(3)) { limit in
                column(for: limit)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func column(for limit: UsageLimit) -> some View {
        let percent = limit.remainingPercent(at: date)
        return VStack(alignment: .leading, spacing: 6) {
            Text(UsageText.title(for: limit))
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text("\(percent)%")
                .font(.system(size: 36, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            RemainingBar(percent: percent, height: 8)
            Text(UsageText.caption(for: limit, in: snapshot, at: date, staleHint: staleHint))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

@main
struct UsageWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "UsageWidget", provider: UsageProvider()) { entry in
            UsageWidgetView(entry: entry)
        }
        .configurationDisplayName("Claude usage left")
        .description("How much of your session and weekly limits is left.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}
