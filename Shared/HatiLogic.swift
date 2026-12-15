import Foundation
import CryptoKit

// MARK: - Date helpers

enum HatiDate {
    static let utc = TimeZone(identifier: "UTC")!
    static let manila = TimeZone(identifier: "Asia/Manila")!

    private static func formatter(_ format: String, timeZone: TimeZone) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = format
        f.timeZone = timeZone
        return f
    }

    static var calendarUTC: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = utc
        return cal
    }

    static var calendarManila: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = manila
        return cal
    }

    static func today() -> String {
        formatter("yyyy-MM-dd", timeZone: manila).string(from: Date())
    }

    static func string(from date: Date, timeZone: TimeZone = manila) -> String {
        formatter("yyyy-MM-dd", timeZone: timeZone).string(from: date)
    }

    static func date(from value: String) -> Date? {
        formatter("yyyy-MM-dd", timeZone: utc).date(from: value)
    }

    static func addDays(_ value: String, _ days: Int) -> String {
        guard let date = date(from: value) else { return value }
        guard let next = calendarUTC.date(byAdding: .day, value: days, to: date) else { return value }
        return formatter("yyyy-MM-dd", timeZone: utc).string(from: next)
    }

    /// JavaScript getUTCDay(): 0 = Sunday ... 6 = Saturday.
    static func weekdayJS(_ value: String) -> Int {
        guard let date = date(from: value) else { return 0 }
        return calendarUTC.component(.weekday, from: date) - 1
    }

    static func day(_ value: String) -> Int {
        guard let date = date(from: value) else { return 0 }
        return calendarUTC.component(.day, from: date)
    }

    static func yearMonth(_ value: String) -> (year: Int, month: Int) {
        let parts = value.split(separator: "-").compactMap { Int($0) }
        guard parts.count >= 2 else { return (1970, 1) }
        return (parts[0], parts[1])
    }

    static func monthKey(_ date: Date = Date()) -> String {
        formatter("yyyy-MM", timeZone: manila).string(from: date)
    }

    static func shiftMonth(_ key: String, by delta: Int) -> String {
        let ym = yearMonth(key)
        guard let first = calendarUTC.date(from: DateComponents(year: ym.year, month: ym.month, day: 1)),
              let shifted = calendarUTC.date(byAdding: .month, value: delta, to: first) else { return key }
        return formatter("yyyy-MM", timeZone: utc).string(from: shifted)
    }

    static func daysInMonth(year: Int, month: Int) -> Int {
        guard let first = calendarUTC.date(from: DateComponents(year: year, month: month, day: 1)),
              let range = calendarUTC.range(of: .day, in: .month, for: first) else { return 30 }
        return range.count
    }

    /// Adds whole months to a "yyyy-MM-dd" date, clamping the day to the target month's length
    /// (e.g. 2026-01-31 + 1 month → 2026-02-28).
    static func addMonths(_ value: String, _ months: Int) -> String {
        guard let date = date(from: value) else { return value }
        let day = calendarUTC.component(.day, from: date)
        let ym = yearMonth(value)
        guard let first = calendarUTC.date(from: DateComponents(year: ym.year, month: ym.month, day: 1)),
              let shifted = calendarUTC.date(byAdding: .month, value: months, to: first) else { return value }
        let parts = calendarUTC.dateComponents([.year, .month], from: shifted)
        let year = parts.year ?? ym.year
        let month = parts.month ?? ym.month
        let clamped = min(day, daysInMonth(year: year, month: month))
        return String(format: "%04d-%02d-%02d", year, month, clamped)
    }
}

// MARK: - Deterministic UUIDs (v5, same as the web app's occurrenceId)

enum HatiUUID {
    static let occurrenceNamespace = "b9d0d0f2-7a6f-5f0e-9a1e-6d3c0b2a4f11"

    private static func hexBytes(_ uuid: String) -> [UInt8] {
        let hex = uuid.replacingOccurrences(of: "-", with: "")
        var out: [UInt8] = []
        var index = hex.startIndex
        while index < hex.endIndex, let next = hex.index(index, offsetBy: 2, limitedBy: hex.endIndex) {
            if let byte = UInt8(hex[index..<next], radix: 16) { out.append(byte) }
            index = next
        }
        return out
    }

    static func v5(_ name: String, namespace: String = occurrenceNamespace) -> String {
        var input = Data(hexBytes(namespace))
        input.append(contentsOf: Array(name.utf8))
        var digest = Array(Insecure.SHA1.hash(data: input)).prefix(16).map { $0 }
        digest[6] = (digest[6] & 0x0f) | 0x50
        digest[8] = (digest[8] & 0x3f) | 0x80
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        func slice(_ start: Int, _ end: Int) -> String {
            let a = hex.index(hex.startIndex, offsetBy: start)
            let b = hex.index(hex.startIndex, offsetBy: end)
            return String(hex[a..<b])
        }
        return "\(slice(0, 8))-\(slice(8, 12))-\(slice(12, 16))-\(slice(16, 20))-\(slice(20, 32))"
    }

    static func random() -> String { UUID().uuidString.lowercased() }
}

// MARK: - Recurrence (port of lib/recurrence.js)

struct PlanSchedule {
    let frequency: String
    let dayOne: Int
    let dayTwo: Int
    let weekday: Int?
    let startDate: String
    let endDate: String?

    init(frequency: String, dayOne: Int, dayTwo: Int, weekday: Int?, startDate: String, endDate: String?) {
        self.frequency = frequency
        self.dayOne = dayOne
        self.dayTwo = dayTwo
        self.weekday = weekday
        self.startDate = startDate
        self.endDate = endDate
    }

    init(plan: PlanRow) {
        self.init(
            frequency: plan.frequency,
            dayOne: plan.day_one,
            dayTwo: plan.day_two,
            weekday: plan.weekday,
            startDate: plan.start_date,
            endDate: plan.end_date
        )
    }
}

enum HatiRecurrence {
    static let weekdays = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]

    private static func dateString(year: Int, month: Int, day: Int) -> String {
        String(format: "%04d-%02d-%02d", year, month, day)
    }

    static func monthlyDates(_ schedule: PlanSchedule, year: Int, month: Int) -> [String] {
        let last = HatiDate.daysInMonth(year: year, month: month)
        var days: [Int] = [schedule.dayOne]
        if schedule.frequency == "semimonthly" && schedule.dayTwo > 0 { days.append(schedule.dayTwo) }
        let clamped = Set(days.filter { $0 >= 1 && $0 <= 31 }.map { min($0, last) })
        return clamped.sorted().map { dateString(year: year, month: month, day: $0) }
    }

    private static func withinEnd(_ date: String, _ endDate: String?) -> Bool {
        guard let endDate, !endDate.isEmpty else { return true }
        return date <= endDate
    }

    static func nextOnOrAfter(_ schedule: PlanSchedule, from fromDate: String) -> String? {
        guard !fromDate.isEmpty, !schedule.startDate.isEmpty else { return nil }
        let floor = fromDate < schedule.startDate ? schedule.startDate : fromDate
        if schedule.frequency == "weekly" {
            guard let weekday = schedule.weekday, weekday >= 0, weekday <= 6 else { return nil }
            let diff = ((weekday - HatiDate.weekdayJS(floor)) % 7 + 7) % 7
            let candidate = HatiDate.addDays(floor, diff)
            return withinEnd(candidate, schedule.endDate) ? candidate : nil
        }
        let ym = HatiDate.yearMonth(floor)
        for offset in 0..<60 {
            guard let monthDate = HatiDate.calendarUTC.date(from: DateComponents(year: ym.year, month: ym.month, day: 1)),
                  let shifted = HatiDate.calendarUTC.date(byAdding: .month, value: offset, to: monthDate) else { continue }
            let parts = HatiDate.calendarUTC.dateComponents([.year, .month], from: shifted)
            let dates = monthlyDates(schedule, year: parts.year ?? ym.year, month: parts.month ?? ym.month)
            if let candidate = dates.first(where: { $0 >= floor && $0 >= schedule.startDate }) {
                return withinEnd(candidate, schedule.endDate) ? candidate : nil
            }
        }
        return nil
    }

    static func dueOccurrences(_ schedule: PlanSchedule, nextDate: String, throughDate: String, limit: Int = 12) -> [String] {
        var dates: [String] = []
        var cursor = nextDate
        if cursor.isEmpty { return dates }
        if let end = schedule.endDate, !end.isEmpty, cursor > end { return dates }
        while cursor <= throughDate && dates.count < limit {
            dates.append(cursor)
            guard let next = nextOnOrAfter(schedule, from: HatiDate.addDays(cursor, 1)), next > cursor else { break }
            cursor = next
        }
        return dates
    }

    static func forecastOccurrences(_ schedule: PlanSchedule, from fromDate: String, throughDate: String, limit: Int = 60) -> [String] {
        var dates: [String] = []
        let start = fromDate > schedule.startDate ? fromDate : schedule.startDate
        guard var cursor = nextOnOrAfter(schedule, from: start) else { return dates }
        while cursor <= throughDate && dates.count < limit {
            dates.append(cursor)
            guard let next = nextOnOrAfter(schedule, from: HatiDate.addDays(cursor, 1)), next > cursor else { break }
            cursor = next
        }
        return dates
    }

    static func scheduleLabel(frequency: String, dayOne: Int, dayTwo: Int, weekday: Int?) -> String {
        if frequency == "weekly" {
            let name = weekday.flatMap { $0 >= 0 && $0 < weekdays.count ? weekdays[$0] : nil } ?? "week"
            return "Every \(name)"
        }
        let first = dayOne == 31 ? "last day" : String(dayOne)
        if frequency == "semimonthly" {
            let second = dayTwo == 31 ? "last day" : String(dayTwo)
            return "Every \(first) and \(second)"
        }
        return "Every \(first)"
    }
}

// MARK: - Time helpers for notifications and reminder send times

extension HatiDate {
    private static let isoFormatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    private static let isoFractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    static func parseISO(_ text: String?) -> Date? {
        guard let text, !text.isEmpty else { return nil }
        return isoFormatter.date(from: text) ?? isoFractional.date(from: text)
    }

    static func isoString(_ date: Date) -> String {
        isoFormatter.string(from: date)
    }

    /// Builds a Date from a "yyyy-MM-dd" date and "HH:mm" time interpreted in Asia/Manila.
    static func manilaDateTime(date: String, time: String) -> Date? {
        let dateParts = date.split(separator: "-").compactMap { Int($0) }
        let timeParts = time.split(separator: ":").compactMap { Int($0) }
        guard dateParts.count == 3, timeParts.count == 2 else { return nil }
        var components = DateComponents()
        components.year = dateParts[0]
        components.month = dateParts[1]
        components.day = dateParts[2]
        components.hour = timeParts[0]
        components.minute = timeParts[1]
        components.second = 0
        components.timeZone = manila
        return calendarManila.date(from: components)
    }

    static func manilaTime24(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "HH:mm"
        f.timeZone = manila
        return f.string(from: date)
    }

    static func manilaTimeLabel(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_PH")
        f.dateFormat = "h:mm a"
        f.timeZone = manila
        return f.string(from: date)
    }

    static func manilaDayLabel(_ iso: String) -> String {
        if let date = parseISO(iso) {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_PH")
            f.dateFormat = "MMM d"
            f.timeZone = manila
            return f.string(from: date)
        }
        return iso
    }
}
