import Foundation

/// Converts between typed text and seconds.
public enum TimeText {
    public static let longest = 24 * 3600

    /// Accepts "25" (minutes), "1.5", "25:30", "1:30:00", "1h 20m" and "90s".
    /// Returns nil for anything else, for zero, and for more than 24 hours.
    public static func parse(_ text: String) -> Int? {
        let t = text.trimmingCharacters(in: .whitespaces).lowercased().replacingOccurrences(of: ",", with: ".")
        guard !t.isEmpty else { return nil }
        let seconds: Double?
        if t.contains(":") {
            seconds = parseClock(t)
        } else if t.contains(where: { $0.isLetter }) {
            seconds = parseUnits(t)
        } else {
            seconds = number(t).map { $0 * 60 }
        }
        guard let seconds, seconds.isFinite, seconds >= 1, seconds <= Double(longest) else { return nil }
        return Int(seconds.rounded())
    }

    /// Rounds up, so a timer shows its full length at the start and 0:00 only at the end.
    public static func format(_ seconds: TimeInterval) -> String {
        let s = max(0, Int((seconds - 0.001).rounded(.up)))
        let h = s / 3600, m = s / 60 % 60, r = s % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, r) : String(format: "%d:%02d", m, r)
    }

    /// "2h 40m", "25m" or "0m", for time already spent.
    public static func short(_ seconds: TimeInterval) -> String {
        let minutes = Int((max(0, seconds) + 0.001) / 60)
        if minutes == 0 && seconds >= 1 { return "<1m" }
        let h = minutes / 60, m = minutes % 60
        return h == 0 ? "\(m)m" : m == 0 ? "\(h)h" : "\(h)h \(m)m"
    }

    private static func number(_ s: String) -> Double? {
        guard s.allSatisfy({ ("0"..."9").contains($0) || $0 == "." }) else { return nil }
        return Double(s)
    }

    private static func parseClock(_ s: String) -> Double? {
        let raw = s.split(separator: ":", omittingEmptySubsequences: false)
        let parts = raw.compactMap { p in p.allSatisfy { ("0"..."9").contains($0) } ? Int(p) : nil }
        guard parts.count == raw.count, parts.count == 2 || parts.count == 3 else { return nil }
        guard parts.dropFirst().allSatisfy({ $0 < 60 }), parts[0] <= 24 * 60 else { return nil }
        return Double(parts.reduce(0) { $0 * 60 + $1 })
    }

    private static func parseUnits(_ s: String) -> Double? {
        var total = 0.0, digits = "", unit = ""
        var seen = Set<Character>()
        func close() -> Bool {
            guard let n = number(digits) else { return false }
            let key: Character
            switch unit {
            case "h", "hr", "hrs", "hour", "hours": key = "h"; total += n * 3600
            case "m", "min", "mins", "minute", "minutes": key = "m"; total += n * 60
            case "s", "sec", "secs", "second", "seconds": key = "s"; total += n
            default: return false
            }
            digits = ""; unit = ""
            return seen.insert(key).inserted
        }
        for c in s where !c.isWhitespace {
            if c.isLetter {
                unit.append(c)
            } else {
                if !unit.isEmpty, !close() { return nil }
                digits.append(c)
            }
        }
        return close() ? total : nil
    }
}
