import Foundation

/// A day of the Gregorian calendar, whatever calendar the Mac shows.
public struct Day: Hashable, Comparable, Sendable {
    public let year, month, day: Int
    public init?(_ year: Int, _ month: Int, _ day: Int) {
        guard (1...9999).contains(year), (1...12).contains(month), day >= 1, day <= Self.days(in: month, of: year) else { return nil }
        self.year = year; self.month = month; self.day = day
    }
    public init?(_ text: String) {
        let parts = text.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]) else { return nil }
        self.init(y, m, d)
        guard self.text == text else { return nil }
    }
    public init(_ date: Date, zone: TimeZone = .current) {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = zone
        let p = c.dateComponents([.year, .month, .day], from: date)
        year = p.year ?? 2026; month = p.month ?? 1; day = p.day ?? 1
    }
    /// Noon, so no time zone moves it to another day.
    public var date: Date { var c = Calendar(identifier: .gregorian); c.timeZone = .current; return c.date(from: DateComponents(year: year, month: month, day: day, hour: 12)) ?? Date(timeIntervalSince1970: 0) }
    /// The day after so many others.
    public func adding(_ n: Int) -> Day { var c = Calendar(identifier: .gregorian); c.timeZone = .current; return Day(c.date(byAdding: .day, value: n, to: date) ?? date) }
    public var text: String { String(format: "%04d-%02d-%02d", year, month, day) }
    public static func < (a: Day, b: Day) -> Bool { (a.year, a.month, a.day) < (b.year, b.month, b.day) }
    public static func days(in month: Int, of year: Int) -> Int {
        month == 2 ? (year % 4 == 0 && (year % 100 != 0 || year % 400 == 0) ? 29 : 28) : [4, 6, 9, 11].contains(month) ? 30 : 31
    }
    /// 1 Monday to 7 Sunday.
    public var weekday: Int {
        let m = month < 3 ? month + 12 : month, y = month < 3 ? year - 1 : year
        // Zeller: 0 is Saturday
        let h = (day + 13 * (m + 1) / 5 + y + y / 4 - y / 100 + y / 400) % 7
        return (h + 5) % 7 + 1
    }
    static let monthNames = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]
    public var monthName: String { "\(Self.monthNames[month - 1]) \(year)" }
    public var name: String { "\(day) \(monthName)" }
}
