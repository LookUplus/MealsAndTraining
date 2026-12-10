import Foundation

struct WorkoutReminder: Equatable {
    static let prefix = "training.reminder."

    let day: PlanDay
    let at: Date
    let title: String
    let body: String
    let automaticIndoor: Bool

    var id: String { Self.prefix + day.key }

    static func schedule(for training: TrainingPlan, now: Date,
                         calendar: Calendar = PlanDay.calendar) -> [WorkoutReminder] {
        let today = PlanDay(now, calendar: calendar)
        let lastDay = today.addingDays(6)
        var days = training.week(containing: today)
        if lastDay.weekStart != today.weekStart { days += training.week(containing: lastDay) }
        return days.compactMap { plan in
            guard (today...lastDay).contains(plan.day),
                  let reminder = reminder(for: plan, calendar: calendar), reminder.at > now else { return nil }
            return reminder
        }
    }

    static func lateChange(for training: TrainingPlan, now: Date,
                           calendar: Calendar = PlanDay.calendar) -> WorkoutReminder? {
        let day = PlanDay(now, calendar: calendar)
        guard let workout = WorkoutSchedule.interval(on: day, calendar: calendar),
              now >= workout.start.addingTimeInterval(-WorkoutSchedule.reminderLead), now < workout.start else { return nil }
        let plan = training.week(containing: day)[day.weekdayIndex]
        guard let reminder = reminder(for: plan, calendar: calendar), reminder.automaticIndoor else { return nil }
        return reminder
    }

    /// An unchanged plan needs rechecking at reminder time, workout start, or the next local day.
    static func evaluationWindow(at now: Date, calendar: Calendar) -> DateInterval? {
        let day = PlanDay(now, calendar: calendar)
        guard let date = calendar.dateInterval(of: .day, for: now),
              let workout = WorkoutSchedule.interval(on: day, calendar: calendar) else { return nil }
        let reminder = workout.start.addingTimeInterval(-WorkoutSchedule.reminderLead)
        if now < reminder { return DateInterval(start: date.start, end: reminder) }
        if now < workout.start { return DateInterval(start: reminder, end: workout.start) }
        return DateInterval(start: workout.start, end: date.end)
    }

    private static func reminder(for day: DayPlan, calendar: Calendar) -> WorkoutReminder? {
        guard !day.isAway, day.workout.kind != .rest,
              let workout = WorkoutSchedule.interval(on: day.day, calendar: calendar) else { return nil }
        let automatic = day.isIndoor && day.forecast != nil
        let duration = day.workout.minutes.map { " · \($0) 分钟" } ?? ""
        var body = "\(WorkoutSchedule.hours) · \(day.workout.title)\(duration)"
        if let note = day.weatherNote {
            body += "\n\(note)"
        } else if day.hasIndoorOption && day.forecast == nil && day.weather.temperature == nil {
            body += "\n晚间预报待更新，出门前可查看天气。"
        }
        return WorkoutReminder(day: day.day, at: workout.start.addingTimeInterval(-WorkoutSchedule.reminderLead),
                               title: automatic ? "今晚改为室内训练" : "运动时间快到了",
                               body: body, automaticIndoor: automatic)
    }
}
