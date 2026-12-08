import Foundation
import Observation

@MainActor @Observable
final class NutritionProfileStore {
    private(set) var profile: NutritionProfile?
    private(set) var mealPlan: PersonalMealPlan?

    @ObservationIgnored private let defaults: UserDefaults
    private static let key = "nutritionProfile.v1"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.key),
           let profile = try? JSONDecoder().decode(NutritionProfile.self, from: data),
           let plan = try? PersonalMealPlan(profile: profile) {
            self.profile = profile
            mealPlan = plan
        }
    }

    func save(_ profile: NutritionProfile) throws {
        let plan = try PersonalMealPlan(profile: profile)
        let data = try JSONEncoder().encode(profile)
        defaults.set(data, forKey: Self.key)
        self.profile = profile
        mealPlan = plan
    }

    func clear() {
        defaults.removeObject(forKey: Self.key)
        profile = nil
        mealPlan = nil
    }
}
