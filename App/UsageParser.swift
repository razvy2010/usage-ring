import Foundation

/// Parses the text printed by `claude -p "/usage"`, for example:
///
///     Current session: 3% used · 19m of 5h · resets Dec 12, 3:30pm (Europe/Bucharest)
///     Current week (all models): 45% used · day 3 of 7 · resets Dec 16 at 11pm (Europe/Bucharest)
///
/// The wording differs between Claude Code versions, so anything between "used" and "resets" is ignored
/// and the reset time may also be on the following line.
enum UsageParser {
    static let limitPattern = #"^\s*Current (session|week)(?:\s*\(([^)]*)\))?\s*:\s*(\d+(?:\.\d+)?)\s*%\s*used(.*)$"#
    static let resetPattern = #"\bresets\s+(?:at\s+|on\s+)?(.+?)\s*(?:\(([^()]+)\))?\s*$"#
    static let datePattern = #"^(?:([A-Za-z]{3,9})\.?\s+(\d{1,2})(?:,?\s+(\d{4}))?(?:\s*,|\s+at)?\s+)?(\d{1,2})(?::(\d{2}))?\s*(am|pm)?$"#

    static func parse(_ output: String, now: Date = Date()) -> [UsageLimit] {
        let lines = output.components(separatedBy: .newlines)
        var limits: [UsageLimit] = []

        for (index, line) in lines.enumerated() {
            guard let match = firstMatch(limitPattern, in: line),
                  let window = match[1],
                  let used = match[3].flatMap({ Double($0) })
            else { continue }

            var resetSource = match[4] ?? ""
            if firstMatch(resetPattern, in: resetSource) == nil, index + 1 < lines.count {
                let next = lines[index + 1].trimmingCharacters(in: .whitespaces)
                if next.lowercased().hasPrefix("resets") { resetSource = next }
            }

            let (kind, modelName) = classify(window: window, label: match[2])
            let limit = UsageLimit(
                kind: kind,
                modelName: modelName,
                usedPercent: used,
                resetsAt: resetDate(in: resetSource, now: now)
            )
            if !limits.contains(where: { $0.id == limit.id }) { limits.append(limit) }
        }
        return limits
    }

    private static func classify(window: String, label: String?) -> (UsageLimit.Kind, String?) {
        if window.lowercased() == "session" { return (.session, nil) }
        guard var label = label?.trimmingCharacters(in: .whitespaces), !label.isEmpty,
              label.lowercased() != "all models"
        else { return (.weeklyAll, nil) }
        if label.lowercased().hasSuffix(" only") { label = String(label.dropLast(5)) }
        return (.weeklyModel, label)
    }

    static func resetDate(in text: String, now: Date) -> Date? {
        guard let reset = firstMatch(resetPattern, in: text),
              let when = reset[1],
              let parts = firstMatch(datePattern, in: when),
              var hour = parts[4].flatMap({ Int($0) })
        else { return nil }

        let minute = parts[5].flatMap { Int($0) } ?? 0
        if let meridiem = parts[6]?.lowercased() {
            hour = hour % 12 + (meridiem == "pm" ? 12 : 0)
        }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = reset[2].flatMap { TimeZone(identifier: $0) } ?? .current

        // Time only ("9:40pm"): the next time the clock shows it.
        guard let monthName = parts[1], let day = parts[2].flatMap({ Int($0) }) else {
            return calendar.nextDate(
                after: now,
                matching: DateComponents(hour: hour, minute: minute, second: 0),
                matchingPolicy: .nextTime
            )
        }

        let months = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
        guard let monthIndex = months.firstIndex(of: String(monthName.lowercased().prefix(3))) else { return nil }

        func date(inYear year: Int) -> Date? {
            calendar.date(from: DateComponents(year: year, month: monthIndex + 1, day: day, hour: hour, minute: minute))
        }
        if let year = parts[3].flatMap({ Int($0) }) { return date(inYear: year) }

        // The year is usually left out, so around New Year pick the one closest to now.
        let currentYear = calendar.component(.year, from: now)
        return [currentYear - 1, currentYear, currentYear + 1]
            .compactMap(date(inYear:))
            .min { abs($0.timeIntervalSince(now)) < abs($1.timeIntervalSince(now)) }
    }

    private static func firstMatch(_ pattern: String, in text: String) -> [String?]? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text))
        else { return nil }
        return (0..<match.numberOfRanges).map { index in
            Range(match.range(at: index), in: text).map { String(text[$0]) }
        }
    }
}
