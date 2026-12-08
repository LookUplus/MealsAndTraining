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
        let today = PlanDay(now)
        return (0..<7).compactMap { offset in
            let day = today.addingDays(offset)
            let plan = training.week(containing: day)[day.weekdayIndex]
            guard let reminder = reminder(for: plan, calendar: calendar), reminder.at > now else { return nil }
            return reminder
        }
    }

    static func lateChange(for training: TrainingPlan, now: Date,
                           calendar: Calendar = PlanDay.calendar) -> WorkoutReminder? {
        let day = PlanDay(now)
        let plan = training.week(containing: day)[day.weekdayIndex]
        guard let reminder = reminder(for: plan, calendar: calendar), reminder.automaticIndoor,
              let workout = WorkoutSchedule.interval(on: day, calendar: calendar),
              now >= reminder.at, now < workout.start else { return nil }
        return reminder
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
        return WorkoutReminder(day: day.day, at: workout.start.addingTimeInterval(-15 * 60),
                               title: automatic ? "今晚改为室内训练" : "运动时间快到了",
                               body: body, automaticIndoor: automatic)
    }
}
