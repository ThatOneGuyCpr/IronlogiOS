import Foundation

// Body weight, steps and walks: the data and the math. Views are in BodyViews.swift.

// MARK: - Weight

struct WeighIn: Codable, Hashable, Identifiable {
    var id = UUID()
    var date: Date
    var pounds: Double

    static let allowed: ClosedRange<Double> = 50...700

    /// Reads what's typed in the weight field. Accepts a comma as the decimal point.
    static func parse(_ text: String) -> Double? {
        let clean = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        guard let w = Double(clean), allowed.contains(w) else { return nil }
        return (w * 10).rounded() / 10
    }
}

enum WeightMath {
    struct Point: Identifiable, Equatable {
        let id: UUID
        let date: Date
        let pounds: Double
        /// Smoothed weight, so one salty dinner doesn't look like a gain.
        let trend: Double
    }

    /// Oldest first. Each weigh-in pulls the trend toward it, more the longer it's been since the last one.
    static func points(_ entries: [WeighIn]) -> [Point] {
        var out: [Point] = []
        for e in entries.sorted(by: { $0.date < $1.date }) {
            var trend = e.pounds
            if let last = out.last {
                let days = max(0, e.date.timeIntervalSince(last.date) / 86_400)
                trend = last.trend + (e.pounds - last.trend) * (1 - exp(-days / 7))
            }
            out.append(Point(id: e.id, date: e.date, pounds: e.pounds, trend: trend))
        }
        return out
    }

    /// Pounds per week over the four weeks up to the latest weigh-in (a best-fit line).
    /// nil until there are three weigh-ins spread over at least a week.
    static func weeklyRate(_ entries: [WeighIn]) -> Double? {
        guard let latest = entries.map({ $0.date }).max() else { return nil }
        let recent = entries.filter { latest.timeIntervalSince($0.date) <= 28 * 86_400 }
        let xs = recent.map { $0.date.timeIntervalSince(latest) / (7 * 86_400) }
        let ys = recent.map { $0.pounds }
        guard recent.count >= 3, let first = xs.min(), first <= -1 else { return nil }
        let n = Double(recent.count)
        let mx = xs.reduce(0, +) / n
        let my = ys.reduce(0, +) / n
        var top = 0.0
        var bottom = 0.0
        for (x, y) in zip(xs, ys) {
            top += (x - mx) * (y - my)
            bottom += (x - mx) * (x - mx)
        }
        return bottom > 0 ? top / bottom : nil
    }
}

// MARK: - Steps and walks

struct Walk: Codable, Hashable {
    var start: Date
    var minutes: Int
    var steps: Int
}

struct DayActivity: Codable, Hashable, Identifiable {
    /// "2026-12-31", in the phone's time zone.
    var day: String
    var steps: Int
    var walks: [Walk]

    var id: String { day }
    var walkMinutes: Int { walks.reduce(0) { $0 + $1.minutes } }

    static func key(_ date: Date, _ calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// Newest first. The oldest day in an update is usually cut off partway, so it can only raise
    /// what's saved. Every other day is replaced, since Watch steps can arrive late.
    static func merge(_ update: [DayActivity], into saved: [DayActivity]) -> [DayActivity] {
        var byDay: [String: DayActivity] = [:]
        for d in saved { byDay[d.day] = d }
        let oldest = update.map { $0.day }.min()
        for d in update {
            if d.day == oldest, let have = byDay[d.day], have.steps > d.steps { continue }
            byDay[d.day] = d
        }
        return byDay.values.sorted { $0.day > $1.day }
    }
}

/// Turns the Shortcut's text into days of steps and walks.
///
/// Shortcuts can't hand over recorded walks, only step samples, so walks are found from the
/// stepping itself. It also lists iPhone and Watch steps separately, which would count twice.
enum StepImport {
    struct Sample: Equatable {
        var start: Date
        var end: Date
        var steps: Double
        var source: String
    }

    enum Problem: Error, Equatable {
        case empty
        case sections(Int)
        case uneven(starts: Int, ends: Int, values: Int, sources: Int)
        case unreadable(String)

        var text: String {
            switch self {
            case .empty:
                return "No step samples came through. Check that Find Health Samples is set to Steps, and that Shortcuts can read Steps in Health."
            case .sections(let n):
                return "Expected Start Date, End Date, Value and Source with a line holding # between each. Found \(n) of the 4."
            case .uneven(let s, let e, let v, let src):
                return "The lists don't line up: \(s) start dates, \(e) end dates, \(v) values, \(src) sources. Check the order in the Text action."
            case .unreadable(let line):
                return "Couldn't read \"\(line)\". Check that the Text action has Start Date, End Date, Value, then Source."
            }
        }
    }

    static func days(from text: String, calendar: Calendar = .current) throws -> [DayActivity] {
        summarize(try parse(text, calendar: calendar), calendar: calendar)
    }

    // MARK: Reading

    /// Four lists separated by a line of #: start dates, end dates, values, sources.
    static func parse(_ text: String, calendar: Calendar = .current) throws -> [Sample] {
        var sections: [[String]] = [[]]
        for raw in text.components(separatedBy: .newlines) {
            let line = raw
                .replacingOccurrences(of: "\u{202F}", with: " ")
                .replacingOccurrences(of: "\u{00A0}", with: " ")
                .trimmingCharacters(in: .whitespaces)
            if !line.isEmpty && line.allSatisfy({ $0 == "#" }) {
                sections.append([])
            } else if !line.isEmpty {
                sections[sections.count - 1].append(line)
            }
        }
        if sections.allSatisfy({ $0.isEmpty }) { throw Problem.empty }
        guard sections.count == 4 else { throw Problem.sections(sections.count) }
        let (starts, ends, values, sources) = (sections[0], sections[1], sections[2], sections[3])
        guard starts.count == ends.count, ends.count == values.count, values.count == sources.count else {
            throw Problem.uneven(starts: starts.count, ends: ends.count, values: values.count, sources: sources.count)
        }

        let dates = DateReader(calendar: calendar)
        return try starts.indices.map { i in
            guard let start = dates.read(starts[i]) else { throw Problem.unreadable(starts[i]) }
            guard let end = dates.read(ends[i]) else { throw Problem.unreadable(ends[i]) }
            guard let steps = number(values[i]) else { throw Problem.unreadable(values[i]) }
            // Dates can arrive rounded to the minute, so give those samples some length.
            return Sample(start: start, end: max(end, start.addingTimeInterval(30)), steps: steps, source: sources[i])
        }
    }

    /// "1,204" or "38 count".
    private static func number(_ text: String) -> Double? {
        let first = text.replacingOccurrences(of: ",", with: "").split(separator: " ").first.map(String.init) ?? ""
        return Double(first)
    }

    /// Shortcuts writes dates in the phone's style unless told otherwise, so try the likely ones.
    private final class DateReader {
        private let formatters: [DateFormatter]
        private let iso = ISO8601DateFormatter()
        private var working: DateFormatter?
        private var seen: [String: Date] = [:]
        private let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue)

        init(calendar: Calendar) {
            let patterns = ["MMM d, yyyy 'at' h:mm a", "MMM d, yyyy 'at' h:mm:ss a", "MMM d, yyyy, h:mm a", "MMM d, yyyy, h:mm:ss a",
                            "MMM d, yyyy 'at' HH:mm", "yyyy-MM-dd HH:mm:ss Z", "yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd HH:mm",
                            "d MMM yyyy 'at' HH:mm", "d MMM yyyy, HH:mm"]
            formatters = patterns.map { p in
                let f = DateFormatter()
                f.locale = Locale(identifier: "en_US_POSIX")
                f.calendar = calendar
                f.timeZone = calendar.timeZone
                f.dateFormat = p
                return f
            }
        }

        func read(_ text: String) -> Date? {
            if let d = seen[text] { return d }
            let found = parse(text)
            if let found { seen[text] = found }
            return found
        }

        private func parse(_ text: String) -> Date? {
            if let d = working?.date(from: text) { return d }
            if let d = iso.date(from: text) { return d }
            for f in formatters {
                if let d = f.date(from: text) {
                    working = f
                    return d
                }
            }
            let range = NSRange(text.startIndex..., in: text)
            return detector?.firstMatch(in: text, range: range)?.date
        }
    }

    // MARK: Counting

    static func summarize(_ samples: [Sample], calendar: Calendar = .current) -> [DayActivity] {
        let clean = withoutOverlap(samples)
        var steps: [String: Double] = [:]
        for s in clean { steps[DayActivity.key(s.start, calendar), default: 0] += s.steps }
        let walks = Dictionary(grouping: self.walks(in: clean)) { DayActivity.key($0.start, calendar) }
        return steps.map { day, count in
            DayActivity(day: day, steps: Int(count.rounded()), walks: walks[day] ?? [])
        }
        .sorted { $0.day > $1.day }
    }

    /// Watch first, then iPhone, then anything else. A sample that overlaps a better source is dropped,
    /// so the phone only counts for time the Watch wasn't recording.
    static func withoutOverlap(_ samples: [Sample]) -> [Sample] {
        func rank(_ source: String) -> Int {
            let s = source.lowercased()
            if s.contains("watch") { return 0 }
            return s.contains("iphone") ? 1 : 2
        }
        let groups = Dictionary(grouping: samples) { $0.source }
            .sorted { (rank($0.key), $0.key) < (rank($1.key), $1.key) }
        var kept: [Sample] = []
        var busy: [DateInterval] = []
        for (_, group) in groups {
            let fresh = group.filter { !overlaps($0, busy) }
            kept += fresh
            busy = joined(busy + fresh.map { DateInterval(start: $0.start, end: $0.end) })
        }
        return kept.sorted { $0.start < $1.start }
    }

    /// `busy` is sorted and has no overlaps, so only the last interval starting before the sample ends matters.
    private static func overlaps(_ s: Sample, _ busy: [DateInterval]) -> Bool {
        var low = 0
        var high = busy.count
        while low < high {
            let mid = (low + high) / 2
            if busy[mid].start < s.end { low = mid + 1 } else { high = mid }
        }
        return low > 0 && busy[low - 1].end > s.start
    }

    private static func joined(_ list: [DateInterval]) -> [DateInterval] {
        var out: [DateInterval] = []
        for i in list.sorted(by: { $0.start < $1.start }) {
            if let last = out.last, i.start <= last.end {
                out[out.count - 1] = DateInterval(start: last.start, end: max(last.end, i.end))
            } else {
                out.append(i)
            }
        }
        return out
    }

    static let walkPace = 60.0
    static let walkMinutes = 10
    static let walkPause = 2

    /// A walk is 10 minutes or more at 60+ steps a minute, allowing pauses of up to 2 minutes for crossings.
    static func walks(in samples: [Sample]) -> [Walk] {
        var perMinute: [Int: Double] = [:]
        for s in samples {
            let a = s.start.timeIntervalSince1970 / 60
            let b = s.end.timeIntervalSince1970 / 60
            guard b > a else { continue }
            var m = Int(a.rounded(.down))
            while Double(m) < b {
                let share = (min(b, Double(m + 1)) - max(a, Double(m))) / (b - a)
                perMinute[m, default: 0] += s.steps * share
                m += 1
            }
        }
        let brisk = perMinute.filter { $0.value >= walkPace }.keys.sorted()
        var out: [Walk] = []
        func close(_ first: Int, _ last: Int) {
            let length = last - first + 1
            guard length >= walkMinutes else { return }
            let total = (first...last).reduce(0.0) { $0 + (perMinute[$1] ?? 0) }
            out.append(Walk(start: Date(timeIntervalSince1970: Double(first) * 60), minutes: length, steps: Int(total.rounded())))
        }
        guard var first = brisk.first else { return [] }
        var last = first
        for m in brisk.dropFirst() {
            if m - last - 1 > walkPause {
                close(first, last)
                first = m
            }
            last = m
        }
        close(first, last)
        return out
    }
}
