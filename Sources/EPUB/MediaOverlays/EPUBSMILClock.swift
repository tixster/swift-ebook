import Foundation

enum EPUBSMILClock {
    static func parse(_ value: String) -> Double? {
        let value = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let fields = value.split(separator: ":", omittingEmptySubsequences: false)
        if fields.count == 2 || fields.count == 3 {
            let minutes = fields[fields.count - 2]
            let seconds = fields[fields.count - 1]
            let secondsInteger = seconds.prefix { $0 != "." }
            guard minutes.utf8.count == 2, secondsInteger.utf8.count == 2,
                let minute = number(minutes, fractional: false), minute < 60,
                let second = number(seconds), second < 60
            else { return nil }
            let hour = fields.count == 3 ? number(fields[0], fractional: false) : 0
            return hour.flatMap { valid($0 * 3600 + minute * 60 + second) }
        }
        for (suffix, scale) in [("min", 60.0), ("ms", 0.001), ("h", 3600.0), ("s", 1.0)] where value.hasSuffix(suffix) {
            return number(value.dropLast(suffix.count)).flatMap { valid($0 * scale) }
        }
        return number(value[...])
    }

    static func valid(_ value: Double) -> Double? {
        value.isFinite && value >= 0 ? value : nil
    }

    static func format(_ value: Double) -> String {
        guard value != 0 else { return "0s" }
        let parts = String(value).split(separator: "e")
        guard parts.count == 2, let exponent = Int(parts[1]) else { return String(value) + "s" }

        // SMIL timecounts use a decimal fraction without exponent notation.
        let mantissa = parts[0].split(separator: ".")
        let digits = mantissa.joined()
        let position = mantissa[0].count + exponent
        if position <= 0 { return "0." + String(repeating: "0", count: -position) + digits + "s" }
        if position >= digits.count { return digits + String(repeating: "0", count: position - digits.count) + "s" }
        return String(digits.prefix(position)) + "." + digits.dropFirst(position) + "s"
    }

    private static func number(_ value: Substring, fractional: Bool = true) -> Double? {
        let parts = value.split(separator: ".", omittingEmptySubsequences: false)
        guard !parts.isEmpty, parts.count <= (fractional ? 2 : 1),
            parts.allSatisfy({ part in
                !part.isEmpty && part.utf8.allSatisfy { (48...57).contains($0) }
            })
        else { return nil }
        return Double(value).flatMap(valid)
    }
}
