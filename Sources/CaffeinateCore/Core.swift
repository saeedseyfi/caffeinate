import Foundation

// MARK: - What stays awake

public enum Mode: String, CaseIterable, Identifiable, Codable, Sendable {
    case display, system, sleep

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .display: "Display"
        case .system: "System"
        case .sleep: "Sleep"
        }
    }

    public var detail: String {
        switch self {
        case .display: "Keep the screen on"
        case .system: "Stop idle sleep"
        case .sleep: "Block all sleep · on power adapter only"
        }
    }

    /// IOKit power assertion type held for this mode (same ones caffeinate -d / -i / -s use).
    public var assertionType: String {
        switch self {
        case .display: "PreventUserIdleDisplaySleep"
        case .system: "PreventUserIdleSystemSleep"
        case .sleep: "PreventSystemSleep"
        }
    }

    public init?(assertionType t: String) {
        switch t {
        case "PreventUserIdleDisplaySleep", "NoDisplaySleepAssertion": self = .display
        case "PreventUserIdleSystemSleep", "NoIdleSleepAssertion": self = .system
        case "PreventSystemSleep": self = .sleep
        default: return nil
        }
    }

    /// "Display, System"
    public static func list(_ modes: Set<Mode>) -> String {
        allCases.filter(modes.contains).map(\.title).joined(separator: ", ")
    }
}

// MARK: - Other processes keeping the Mac awake

public struct Holder: Identifiable, Equatable, Sendable {
    public let pid: Int32
    public let processName: String
    public let displayName: String
    public let modes: Set<Mode>
    /// When macOS will release its assertions. nil = until the process lets go.
    public let endDate: Date?

    public var id: Int32 { pid }
    public var isCaffeinate: Bool { processName == "caffeinate" }

    public init(pid: Int32, processName: String, displayName: String, modes: Set<Mode>, endDate: Date?) {
        self.pid = pid; self.processName = processName; self.displayName = displayName
        self.modes = modes; self.endDate = endDate
    }
}

public enum Holders {
    /// Background daemons (bluetoothd, sharingd, powerd…) take brief assertions all the time; showing them
    /// would just flicker. We list real apps, plus these two that people actually care about.
    static let alwaysShown: Set<String> = ["caffeinate", "coreaudiod"]
    static let friendly: [String: String] = ["coreaudiod": "Audio playback"]

    /// Turns `IOPMCopyAssertionsByProcess` output into one Holder per process.
    public static func parse(
        _ raw: [Int32: [[String: Any]]],
        excluding own: Int32,
        appName: (Int32) -> String? = { _ in nil }
    ) -> [Holder] {
        raw.compactMap { pid, list -> Holder? in
            guard pid != own else { return nil }
            var modes = Set<Mode>(), ends: [Date?] = [], name = ""
            for a in list {
                guard let type = a["AssertType"] as? String, let mode = Mode(assertionType: type) else { continue }
                name = (a["Process Name"] as? String) ?? name
                modes.insert(mode)
                ends.append(endDate(a))
            }
            let app = appName(pid)
            guard !modes.isEmpty, app != nil || alwaysShown.contains(name) else { return nil }
            let end = ends.contains { $0 == nil } ? nil : ends.compactMap { $0 }.max()
            let display = app ?? friendly[name] ?? name
            return Holder(pid: pid, processName: name, displayName: display, modes: modes, endDate: end)
        }
        .sorted {
            let c = $0.displayName.localizedCaseInsensitiveCompare($1.displayName)
            return c == .orderedSame ? $0.pid < $1.pid : c == .orderedAscending
        }
    }

    static func endDate(_ a: [String: Any]) -> Date? {
        guard let left = (a["AssertTimeoutTimeLeft"] as? NSNumber)?.doubleValue,
              left.isFinite, left > 0, left < 1e8,
              let updated = a["AssertTimeoutUpdateTime"] as? Date
        else { return nil }
        // Whole seconds so repeated scans compare equal (no needless redraws, no jitter).
        return Date(timeIntervalSince1970: (updated.timeIntervalSince1970 + left).rounded())
    }

    /// "Zoom", "Zoom and caffeinate", "Zoom and 2 others"
    public static func summary(_ holders: [Holder]) -> String {
        switch holders.count {
        case 0: ""
        case 1: holders[0].displayName
        case 2: "\(holders[0].displayName) and \(holders[1].displayName)"
        default: "\(holders[0].displayName) and \(holders.count - 1) others"
        }
    }
}

// MARK: - Typed duration: "90", "45m", "2h", "2h30", "1.5h", "17:30", "5pm"

public enum DurationInput {
    public static let maxMinutes = 7.0 * 24 * 60

    /// Returns the end date, or nil if the text isn't understood.
    public static func parse(_ raw: String, now: Date = Date(), calendar: Calendar = .current) -> Date? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !s.isEmpty else { return nil }
        if let t = clockTime(s, now: now, calendar: calendar) { return t }
        guard let m = minutes(s), m > 0, m <= maxMinutes else { return nil }
        return now.addingTimeInterval(m * 60)
    }

    static func minutes(_ s: String) -> Double? {
        let re = try! NSRegularExpression(
            pattern: #"^(?:(\d+(?:\.\d+)?)\s*h(?:ours?|rs?)?)?\s*(?:(\d+)\s*(?:m|mins?|minutes?)?)?$"#)
        guard let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { return nil }
        func group(_ i: Int) -> Double? { Range(m.range(at: i), in: s).flatMap { Double(s[$0]) } }
        let h = group(1), mins = group(2)
        guard h != nil || mins != nil else { return nil }
        return (h ?? 0) * 60 + (mins ?? 0)
    }

    static func clockTime(_ s: String, now: Date, calendar: Calendar) -> Date? {
        let re = try! NSRegularExpression(pattern: #"^(\d{1,2})(?::(\d{2}))?\s*(am|pm)?$"#)
        guard let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { return nil }
        func group(_ i: Int) -> String? { Range(m.range(at: i), in: s).map { String(s[$0]) } }
        let ampm = group(3)
        guard group(2) != nil || ampm != nil else { return nil }   // bare "90" means minutes
        guard var hour = group(1).flatMap(Int.init) else { return nil }
        let minute = group(2).flatMap(Int.init) ?? 0
        guard minute < 60 else { return nil }
        if let ampm {
            guard (1...12).contains(hour) else { return nil }
            hour = hour % 12 + (ampm == "pm" ? 12 : 0)
        }
        guard hour < 24 else { return nil }
        var c = calendar.dateComponents([.year, .month, .day], from: now)
        c.hour = hour; c.minute = minute; c.second = 0
        guard let today = calendar.date(from: c) else { return nil }
        return today > now ? today : calendar.date(byAdding: .day, value: 1, to: today)
    }
}

// MARK: - Formatting

public enum Format {
    static func wholeSeconds(_ t: TimeInterval) -> Int? {
        guard t.isFinite, t >= 0, t < 1e8 else { return nil }
        return Int(t.rounded(.up))
    }

    /// Panel hero: "1:05:09" / "4:59"
    public static func clock(_ t: TimeInterval) -> String {
        guard let s = wholeSeconds(t) else { return "--:--" }
        let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
    }

    /// Menu bar: calm minutes, seconds only in the last 10 minutes. "1:05" (h:mm), "42m", "9:59"
    public static func menu(_ t: TimeInterval) -> String {
        guard let s = wholeSeconds(t) else { return "--" }
        let mins = (s + 59) / 60
        if mins >= 60 { return String(format: "%d:%02d", mins / 60, mins % 60) }
        if s >= 600 { return "\(mins)m" }
        return clock(t)
    }

    /// Rows: "1h 5m", "42m", "<1m"
    public static func short(_ t: TimeInterval) -> String {
        guard let s = wholeSeconds(t) else { return "--" }
        if s < 60 { return "<1m" }
        let mins = (s + 59) / 60
        return mins >= 60 ? (mins % 60 == 0 ? "\(mins / 60)h" : "\(mins / 60)h \(mins % 60)m") : "\(mins)m"
    }

    /// VoiceOver: "1 hour 5 minutes", "1 minute". Rounds up, never says "0 minutes".
    public static func spoken(_ t: TimeInterval) -> String {
        guard let s = wholeSeconds(t) else { return "unknown time" }
        let mins = max(1, (s + 59) / 60), h = mins / 60, m = mins % 60
        var parts: [String] = []
        if h > 0 { parts.append("\(h) hour\(h == 1 ? "" : "s")") }
        if m > 0 { parts.append("\(m) minute\(m == 1 ? "" : "s")") }
        return parts.joined(separator: " ")
    }

    /// Preset chips: 15 -> "15m", 60 -> "1h"
    public static func preset(_ minutes: Int) -> String {
        minutes % 60 == 0 ? "\(minutes / 60)h" : "\(minutes)m"
    }
}
