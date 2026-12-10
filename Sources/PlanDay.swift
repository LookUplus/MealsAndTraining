import Foundation

struct PlanDay: Hashable, Comparable, Identifiable {
    let year: Int
    let month: Int
    let day: Int

    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .autoupdatingCurrent
        calendar.firstWeekday = 2
        return calendar
    }

    static var today: Self { Self(Date()) }

    init(_ date: Date, calendar: Calendar = Self.calendar) {
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        year = components.year!
        month = components.month!
        day = components.day!
    }

    init?(key: String) {
        let parts = key.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3,
              let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]),
              let date = Self.calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))
        else { return nil }

        self.init(date)
        guard self.year == year, self.month == month, self.day == day else { return nil }
    }

    var id: Self { self }
    var key: String { String(format: "%04d-%02d-%02d", year, month, day) }
    var date: Date { Self.calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))! }
    var monthTitle: String { "\(year) 年 \(month) 月" }
    var dateTitle: String { "\(month)月\(day)日" }
    var weekdayIndex: Int { (Self.calendar.component(.weekday, from: date) + 5) % 7 }
    var weekdayTitle: String { "星期\(Self.weekdays[weekdayIndex])" }
    var shortWeekdayTitle: String { "周\(Self.weekdays[weekdayIndex])" }
    var accessibilityTitle: String { "\(year)年\(dateTitle)，\(weekdayTitle)" }

    static let weekdays = ["一", "二", "三", "四", "五", "六", "日"]

    var weekStart: Self { addingDays(-weekdayIndex) }
    var weekDays: [Self] { (0..<7).map(weekStart.addingDays) }
    var monthStart: Self { addingDays(1 - day) }

    var monthGrid: [Self] {
        let first = monthStart.weekStart
        return (0..<42).map(first.addingDays)
    }

    func addingDays(_ offset: Int) -> Self {
        Self(Self.calendar.date(byAdding: .day, value: offset, to: date)!)
    }

    func addingMonths(_ offset: Int) -> Self {
        Self(Self.calendar.date(byAdding: .month, value: offset, to: monthStart.date)!)
    }

    static func < (lhs: Self, rhs: Self) -> Bool {
        (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
    }
}
