import Foundation

struct WorkoutWeather: Equatable {
    let isRaining: Bool
    let temperature: Double?

    init(isRaining: Bool, temperature: Double?) {
        self.isRaining = isRaining
        self.temperature = temperature.flatMap { $0.isFinite ? $0 : nil }
    }

    var isCold: Bool { temperature.map { $0 < 10 } ?? false }
    var needsIndoors: Bool { isRaining || isCold }

    var temperatureText: String? {
        temperature.map { value in
            let text = String(value)
            return text.hasSuffix(".0") ? String(text.dropLast(2)) : text
        }
    }

    var indoorReason: String? {
        let reasons = [isRaining ? "下雨" : nil, isCold ? temperatureText.map { "\($0)°C" } : nil].compactMap { $0 }
        return reasons.isEmpty ? nil : reasons.joined(separator: " · ")
    }
}

struct Workout: Equatable {
    enum Kind: Equatable {
        case strength, core, run, hiit, walk, away, rest
    }

    let kind: Kind
    let title: String
    let minutes: String?
    let detail: String
    let lessonURL: URL?

    init(_ kind: Kind, _ title: String, _ minutes: String?, _ detail: String, lesson: String? = nil) {
        self.kind = kind
        self.title = title
        self.minutes = minutes
        self.detail = detail
        lessonURL = lesson.flatMap(URL.init(string:))
    }

    var icon: String {
        switch kind {
        case .strength: "dumbbell.fill"
        case .core: "figure.core.training"
        case .run: "figure.run"
        case .hiit: "bolt.fill"
        case .walk: "figure.walk"
        case .away: "suitcase.rolling.fill"
        case .rest: "moon.zzz.fill"
        }
    }

    static let strength = Self(.strength, "全身力量", "30", "选一节 Apple Fitness+ 全身力量课。只有 20 分钟时，可以换一节 20 分钟的全身课。",
                               lesson: "https://fitness.apple.com/us/workout-type/strength/1478042983")
    static let core = Self(.core, "核心训练", "10–20", "选一节 Apple Fitness+ Core。可以从 10 分钟练起，按教练提示选择合适的动作。",
                           lesson: "https://fitness.apple.com/us/workout-type/core/1478042986")
    static let run = Self(.run, "轻松跑", "45–60", "保持能说完整句子的速度，累了可以改为快走。")
    static let shortRun = Self(.run, "轻松跑或快走", "30–45", "用能说完整句子的速度跑或快走，按当天腿部疲劳调整。")
    static let hiit = Self(.hiit, "低冲击 HIIT", "10–20", "跟 Apple Fitness+ 左侧教练做低冲击版本。前两周选短课，恢复顺利后可以试 30 分钟。",
                           lesson: "https://fitness.apple.com/us/studio-collection/hiit-workouts-you-can-make-low-impact/1691767740")
    static let thursdayWalk = Self(.walk, "快走", "25–35", "以能说完整句子的速度走，腿累时可以休息。")
    static let saturdayWalk = Self(.walk, "快走", "30–45", "出门走一圈，以能说完整句子的速度走。")
    static let away = Self(.away, "休息或饭后走走", "10–15", "按行程休息。天气合适、有空时可以饭后散步。")
    static let rest = Self(.rest, "休息", nil, "按当天状态放松，想活动时可以散步。")
    static let sickRest = Self(.rest, "生病休息", nil, "这天暂停训练和训练提醒。")
}

struct DayPlan: Identifiable {
    let day: PlanDay
    let isAway: Bool
    let isSick: Bool
    let meals: DailyMeals
    let workout: Workout
    let hasIndoorOption: Bool
    let weather: WorkoutWeather
    let forecast: EveningForecast?

    var weeklyWorkoutTitle: String { isAway && !isSick ? "出门在外" : workout.title }
    var isIndoor: Bool { hasIndoorOption && weather.needsIndoors }
    var weatherNote: String? {
        guard isIndoor, let reason = weather.indoorReason else { return nil }
        return "\(reason) · Apple Fitness+ 室内替代"
    }

    var id: PlanDay { day }
}

struct TrainingPlan: Equatable {
    let awayDays: Set<PlanDay>
    let indoorDays: Set<PlanDay>
    var temperatures: [String: Double] = [:]
    var forecasts: [String: EveningForecast] = [:]
    var sickDays: Set<PlanDay> = []

    func week(containing day: PlanDay) -> [DayPlan] {
        let targetWeek = day.weekStart
        var week = targetWeek

        // Walk forward from the last week without travel so a Sunday workout can shift Monday.
        while week.addingDays(-7).weekDays.contains(where: awayDays.contains) {
            week = week.addingDays(-7)
        }
        var sundayWasStrength = false
        while week < targetWeek {
            let previous = workouts(for: week.weekDays, afterSundayStrength: sundayWasStrength)
            sundayWasStrength = previous.sessions.last?.kind == .strength
            week = week.addingDays(7)
        }

        let days = targetWeek.weekDays
        let scheduled = workouts(for: days, afterSundayStrength: sundayWasStrength)

        return days.indices.map { index in
            let day = days[index]
            let isAway = awayDays.contains(day)
            let isSick = sickDays.contains(day)
            return DayPlan(day: day, isAway: isAway, isSick: isSick,
                           meals: isAway ? .away(on: day, awayDays: awayDays) : .atHome(on: day),
                           workout: isSick ? .sickRest : scheduled.sessions[index],
                           hasIndoorOption: !isSick && scheduled.outdoor[index],
                           weather: scheduled.weather[index], forecast: scheduled.forecasts[index])
        }
    }

    private func workouts(for days: [PlanDay], afterSundayStrength: Bool)
        -> (sessions: [Workout], outdoor: [Bool], weather: [WorkoutWeather], forecasts: [EveningForecast?]) {
        var sessions = schedule(days, afterSundayStrength: afterSundayStrength)
        let outdoor = sessions.map { $0.kind == .run || $0.kind == .walk }
        let manual = days.map { WorkoutWeather(isRaining: indoorDays.contains($0), temperature: temperatures[$0.key]) }
        let automatic: [EveningForecast?] = zip(days, manual).map { day, conditions in
            conditions.isRaining || conditions.temperature != nil ? nil : forecasts[day.key]
        }
        let weather = zip(automatic, manual).map { $0?.weather ?? $1 }
        for index in days.indices where outdoor[index] && weather[index].needsIndoors {
            sessions[index] = indoorReplacement(for: index, in: sessions, afterSundayStrength: afterSundayStrength)
        }
        return (sessions, outdoor, weather, automatic)
    }

    private func indoorReplacement(for index: Int, in workouts: [Workout], afterSundayStrength: Bool) -> Workout {
        let hasHardNeighbor = [index - 1, index + 1].contains { neighbor in
            workouts.indices.contains(neighbor) && [.strength, .hiit].contains(workouts[neighbor].kind)
        }
        if hasHardNeighbor || (index == 0 && afterSundayStrength) { return .core }
        let strengthCount = workouts.filter { $0.kind == .strength }.count
        if workouts[index].kind == .run && strengthCount >= 2 && !workouts.contains(where: { $0.kind == .hiit }) {
            return .hiit
        }
        if strengthCount < 3 { return .strength }
        return .core
    }

    private func schedule(_ days: [PlanDay], afterSundayStrength: Bool) -> [Workout] {
        let home = days.indices.filter { !awayDays.contains(days[$0]) }
        let shiftToTuesday = !home.contains(0) || afterSundayStrength ||
            (!home.contains(4) && !home.contains(5))
        let preference = shiftToTuesday ? [1, 3, 0, 2, 4, 5, 6] : [0, 2, 1, 3, 4, 5, 6]
        let candidates = preference.filter { home.contains($0) && ($0 != 0 || !afterSundayStrength) }
        let strengthDays = spacedStrengthDays(in: candidates)

        var workouts = days.map { awayDays.contains($0) ? Workout.away : Workout.rest }
        if home.contains(3) { workouts[3] = .thursdayWalk }
        if home.contains(5) { workouts[5] = .saturdayWalk }
        for index in strengthDays { workouts[index] = .strength }

        let betweenStrengthDays: [Int]
        if strengthDays.count == 2 {
            betweenStrengthDays = home.filter { $0 > strengthDays[0] && $0 < strengthDays[1] }
        } else {
            betweenStrengthDays = []
        }
        let aerobicPreference = betweenStrengthDays + [1, 2, 3, 4, 5, 6, 0]
        let aerobicDay = aerobicPreference.first { home.contains($0) && !strengthDays.contains($0) }
        let weekdayTravel = !days.prefix(5).allSatisfy { !awayDays.contains($0) }
        if let aerobicDay {
            workouts[aerobicDay] = weekdayTravel ? .shortRun : .run
        }

        if !weekdayTravel, strengthDays.count == 2, let aerobicDay,
           let hiitDay = [4, 5].first(where: { index in
               home.contains(index) && index != aerobicDay && strengthDays.allSatisfy { abs(index - $0) >= 2 }
           }) {
            workouts[hiitDay] = .hiit
        }
        return workouts
    }

    private func spacedStrengthDays(in candidates: [Int]) -> [Int] {
        for first in candidates {
            if let second = candidates.first(where: { abs($0 - first) >= 2 }) {
                return [first, second].sorted()
            }
        }
        return Array(candidates.prefix(1))
    }
}
