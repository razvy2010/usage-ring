import SwiftUI

enum UsageLevel {
    case comfortable
    case low
    case critical

    init(remainingPercent: Int) {
        switch remainingPercent {
        case ..<15: self = .critical
        case ..<40: self = .low
        default: self = .comfortable
        }
    }

    var color: Color {
        switch self {
        case .comfortable: return Color(red: 0.16, green: 0.62, blue: 0.52)
        case .low: return Color(red: 0.88, green: 0.58, blue: 0.12)
        case .critical: return Color(red: 0.85, green: 0.27, blue: 0.23)
        }
    }
}

enum UsageText {
    private static let locale = Locale(identifier: "en_US_POSIX")

    static func title(for limit: UsageLimit) -> String {
        switch limit.kind {
        case .session: return "Session"
        case .weeklyAll: return "Week"
        case .weeklyModel: return "Week \(limit.modelName ?? "model")"
        }
    }

    static func clock(_ date: Date) -> String {
        format(date, "HH:mm")
    }

    /// Reads as a sentence after the number: "72%" + "left until Monday at 11:00".
    static func caption(for limit: UsageLimit, in snapshot: UsageSnapshot, at date: Date, staleHint: String = "") -> String {
        if limit.hasReset(at: date) { return "has reset" }
        if snapshot.isStale(at: date) { return "as of \(moment(snapshot.fetchedAt, relativeTo: date))" + staleHint }
        guard let resetsAt = limit.resetsAt else { return "left" }
        return "left until \(moment(resetsAt, relativeTo: date))"
    }

    static func moment(_ target: Date, relativeTo date: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = locale
        let days = calendar.dateComponents(
            [.day],
            from: calendar.startOfDay(for: date),
            to: calendar.startOfDay(for: target)
        ).day ?? 0

        switch days {
        case 0: return "\(clock(target))"
        case 1: return "tomorrow at \(clock(target))"
        case -1: return "yesterday at \(clock(target))"
        case 2...7: return format(target, "EEEE 'at' HH:mm")
        default: return format(target, "d MMM 'at' HH:mm")
        }
    }

    private static func format(_ date: Date, _ pattern: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.dateFormat = pattern
        return formatter.string(from: date)
    }
}

/// Bar that empties as the limit is used up.
struct RemainingBar: View {
    let percent: Int
    var height: CGFloat = 6

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.12))
                if percent > 0 {
                    Capsule()
                        .fill(UsageLevel(remainingPercent: percent).color)
                        .frame(width: max(height, geometry.size.width * CGFloat(percent) / 100))
                }
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

/// Title and number on one line, then the bar and the caption.
struct LimitRow: View {
    let limit: UsageLimit
    let snapshot: UsageSnapshot
    let date: Date
    var numberSize: CGFloat = 26
    var staleHint = ""

    var body: some View {
        let percent = limit.remainingPercent(at: date)
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(UsageText.title(for: limit))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 4)
                Text("\(percent)%")
                    .font(.system(size: numberSize, weight: .semibold, design: .rounded))
                    .monospacedDigit()
            }
            .lineLimit(1)
            RemainingBar(percent: percent)
            Text(UsageText.caption(for: limit, in: snapshot, at: date, staleHint: staleHint))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .accessibilityElement(children: .combine)
    }
}
