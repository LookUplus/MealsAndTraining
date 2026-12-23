import Foundation
import Observation

enum CalendarMark: Hashable {
    case away, sick
}

@MainActor @Observable
final class CalendarStore {
    private(set) var awayDays: Set<PlanDay>
    private(set) var sickDays: Set<PlanDay>
    private(set) var indoorDays: Set<PlanDay>
    private(set) var temperatures: [String: Double]
    private(set) var ruofanByDate: [String: Bool]
    private(set) var mealLocations: [String: MealLocations]

    @ObservationIgnored private let defaults: UserDefaults

    private static let awayKey = "awayDays.v1"
    private static let sickKey = "sickDays.v1"
    private static let legacyIndoorKey = "indoorDays.v1"
    private static let weatherKey = "workoutWeather.v1"
    private static let ruofanKey = "ruofanByDate.v1"
    private static let locationsKey = "mealLocations.v1"

    // Sync has already validated each date and prepared all encoded fields before changing any store.
    func replacePlan(away: Set<PlanDay>, sick: Set<PlanDay>, indoor: Set<PlanDay>,
                     temperatures: [String: Double], ruofan: [String: Bool],
                     locations: [String: MealLocations], locationsData: Data) {
        awayDays = away
        sickDays = sick
        indoorDays = indoor
        self.temperatures = temperatures
        ruofanByDate = ruofan
        mealLocations = locations
        save(away, key: Self.awayKey)
        save(sick, key: Self.sickKey)
        defaults.set(["rainDays": indoor.sorted().map(\.key), "temperatures": temperatures] as [String: Any],
                     forKey: Self.weatherKey)
        defaults.set(ruofan, forKey: Self.ruofanKey)
        defaults.set(locationsData, forKey: Self.locationsKey)
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        awayDays = Self.load(key: Self.awayKey, from: defaults)
        sickDays = Self.load(key: Self.sickKey, from: defaults)
        let weather = defaults.dictionary(forKey: Self.weatherKey)
        if let rainDays = weather?["rainDays"] as? [String] {
            indoorDays = Set(rainDays.compactMap(PlanDay.init(key:)))
        } else {
            indoorDays = Self.load(key: Self.legacyIndoorKey, from: defaults)
        }
        temperatures = weather?["temperatures"] as? [String: Double] ?? [:]
        ruofanByDate = defaults.dictionary(forKey: Self.ruofanKey) as? [String: Bool] ?? [:]
        mealLocations = defaults.data(forKey: Self.locationsKey).flatMap {
            try? JSONDecoder().decode([String: MealLocations].self, from: $0)
        } ?? [:]
    }

    func setMealLocation(_ location: MealLocation, for slot: MealSlot, on day: PlanDay) {
        let baseline = MealLocations(isAway: awayDays.contains(day))
        var value = mealLocations[day.key] ?? baseline
        guard value[slot] != location else { return }
        value[slot] = location
        mealLocations[day.key] = value == baseline ? nil : value
        saveMealLocations()
    }

    private func saveMealLocations() {
        defaults.set(try? JSONEncoder().encode(mealLocations), forKey: Self.locationsKey)
    }

    func setMark(_ mark: CalendarMark, enabled: Bool, from first: PlanDay, through last: PlanDay) {
        guard first <= last else { return }
        let current = mark == .away ? awayDays : sickDays
        var updated = current
        var day = first
        while true {
            if enabled {
                updated.insert(day)
            } else {
                updated.remove(day)
            }
            if day == last { break }
            day = day.addingDays(1)
        }
        guard updated != current else { return }
        switch mark {
        case .away:
            // A change to the whole day resets its defaults. Recorded meals still take precedence.
            let changed = current.symmetricDifference(updated)
            if changed.contains(where: { mealLocations[$0.key] != nil }) {
                for date in changed { mealLocations.removeValue(forKey: date.key) }
                saveMealLocations()
            }
            awayDays = updated
            save(updated, key: Self.awayKey)
        case .sick:
            sickDays = updated
            save(updated, key: Self.sickKey)
        }
    }

    func setWeather(_ weather: WorkoutWeather, on day: PlanDay) {
        if weather.isRaining {
            indoorDays.insert(day)
        } else {
            indoorDays.remove(day)
        }
        temperatures[day.key] = weather.temperature
        let weatherData: [String: Any] = ["rainDays": indoorDays.sorted().map(\.key), "temperatures": temperatures]
        defaults.set(weatherData, forKey: Self.weatherKey)
    }

    func setRuofan(_ usesRuofan: Bool, on day: PlanDay) {
        ruofanByDate[day.key] = usesRuofan
        defaults.set(ruofanByDate, forKey: Self.ruofanKey)
    }

    private static func load(key: String, from defaults: UserDefaults) -> Set<PlanDay> {
        Set(defaults.stringArray(forKey: key)?.compactMap(PlanDay.init(key:)) ?? [])
    }

    private func save(_ days: Set<PlanDay>, key: String) {
        defaults.set(days.sorted().map(\.key), forKey: key)
    }
}
