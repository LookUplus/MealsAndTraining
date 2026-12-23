import Foundation
import Observation

@MainActor @Observable
final class CoffeeStore {
    private(set) var preferences: CoffeePreferences
    @ObservationIgnored private let defaults: UserDefaults
    private static let key = "coffee.v1"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.key),
           let saved = try? JSONDecoder().decode(CoffeePreferences.self, from: data) {
            preferences = saved
        } else {
            preferences = CoffeePreferences()
        }
    }

    func choose(_ choice: CoffeeChoice, on day: PlanDay, today: PlanDay) {
        var updated = preferences
        updated.choose(choice, on: day, today: today)
        save(updated)
    }

    func changeMilk(to grams: Int, on day: PlanDay, today: PlanDay) {
        var updated = preferences
        updated.changeMilk(to: grams, on: day, today: today)
        save(updated)
    }

    func setUsual(_ serving: CoffeeServing) {
        var updated = preferences
        updated.usual = serving
        save(updated)
    }

    func keepUsualWithMeal(on day: PlanDay) {
        guard preferences.byDate[day.key] == nil, let usual = preferences.usual else { return }
        var updated = preferences
        updated.byDate[day.key] = usual
        save(updated)
    }

    func useUsual(on day: PlanDay, withRecordedMeal: Bool) {
        var updated = preferences
        updated.byDate[day.key] = withRecordedMeal ? updated.usual : nil
        save(updated)
    }

    private func save(_ value: CoffeePreferences) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        replacePlan(value, encoded: data)
    }

    func replacePlan(_ value: CoffeePreferences, encoded data: Data) {
        defaults.set(data, forKey: Self.key)
        preferences = value
    }
}
