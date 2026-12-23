import Foundation

/// The only data shared with a paired NAS. No location, credentials, URLs, or device settings.
struct SyncDocument: Codable {
    var schema: Int = 1
    var pantry = PantryState()
    var coffee = CoffeePreferences()
    var profile: NutritionProfile?
    var awayDays: [String] = []
    var sickDays: [String] = []
    var indoorDays: [String] = []
    var temperatures: [String: Double] = [:]
    var ruofanByDate: [String: Bool] = [:]
    var mealLocations: [String: MealLocations] = [:]
    var forecasts: [String: EveningForecast] = [:]
    var forecastTime: Double?

    enum Invalid: LocalizedError {
        case version, tooLarge, data
        var errorDescription: String? {
            switch self {
            case .version: "两端的数据版本不一致，请先更新应用。"
            case .tooLarge: "同步资料超过 8 MB，已保留原数据。"
            case .data: "同步资料不完整或数值异常，已保留原数据。"
            }
        }
    }

    func validate() throws {
        guard schema == 1 else { throw Invalid.version }
        func verify(_ valid: Bool) throws { if !valid { throw Invalid.data } }
        func date(_ key: String) throws {
            // Reject noncanonical and extreme dates before Calendar arithmetic.
            try verify(key.utf8.count == 10 && key >= "0001-01-01" && key <= "9999-12-31" &&
                       PlanDay(key: key)?.key == key)
        }
        func item(_ value: PantryItem) throws {
            try verify(!value.name.isEmpty && value.name.utf8.count <= 1024 &&
                       (0...100_000_000).contains(value.grams ?? 0))
            if let held = value.deferredStock {
                try date(held.fromDay)
                try verify((0...100_000_000).contains(held.grams ?? 0))
            }
        }
        func portions(_ foods: [FoodPortion]) throws {
            try verify((1...64).contains(foods.count))
            for food in foods {
                try verify(!food.name.isEmpty && food.name.utf8.count <= 1024 &&
                           food.amount.utf8.count <= 1024 && (0...100_000).contains(food.grams ?? 0))
            }
        }
        func deductions(_ list: [PantryState.Deduction]) throws {
            try verify(list.count <= 64)
            for use in list {
                try item(use.item)
                try verify((0...100_000_000).contains(use.grams))
            }
        }
        if let profile { _ = try PersonalMealPlan(profile: profile) }
        for list in [awayDays, sickDays, indoorDays] {
            try verify(Set(list).count == list.count)
            for key in list { try date(key) }
        }
        for (key, value) in temperatures { try date(key); try verify(value.isFinite && abs(value) < 1000) }
        for key in mealLocations.keys { try date(key) }
        for key in ruofanByDate.keys { try date(key) }
        for (key, forecast) in forecasts {
            try date(key)
            if let t = forecast.minimumTemperature { try verify(t.isFinite && abs(t) < 1000) }
        }
        if let forecastTime { try verify(forecastTime.isFinite && forecastTime >= 0) }
        for key in coffee.byDate.keys { try date(key) }
        for cup in Array(coffee.byDate.values) + [coffee.usual].compactMap({ $0 }) {
            try verify(CoffeeServing.milkRange.contains(cup.latteMilkGrams))
        }
        try verify(pantry.items.count <= 10000 && Set(pantry.items.map(\.id)).count == pantry.items.count)
        for row in pantry.items { try item(row) }
        if let key = pantry.markedUsedDay { try date(key) }
        var seen: Set<String> = []
        for record in pantry.records {
            try date(record.day)
            try verify(seen.insert(record.day + record.slot.rawValue).inserted)
            try portions(record.meal.foods)
            try deductions(record.deductions)
            if let budget = record.snackBudget {
                try verify((0...100000).contains(budget.referenceEnergy) && (0...10000).contains(budget.minimumProtein))
                if let targets = budget.targets {
                    try verify((1...100_000).contains(targets.calories) && (1...10_000).contains(targets.proteinGrams))
                }
            }
        }
        for (key, snack) in pantry.lateSnacks ?? [:] {
            try date(key)
            try portions(snack.foods)
        }
        for (key, list) in pantry.lateSnackDeductions ?? [:] {
            try date(key)
            try deductions(list)
        }
        for (key, swaps) in pantry.mealOverrides ?? [:] {
            try date(key)
            for meal in swaps.values { try portions(meal.foods) }
        }
        guard try canonicalData().count <= 8 * 1024 * 1024 else { throw Invalid.tooLarge }
    }

    /// Stable even when Swift chooses a different hash seed after restart.
    func canonicalData() throws -> Data {
        var normalized = self
        normalized.awayDays.sort()
        normalized.sickDays.sort()
        normalized.indoorDays.sort()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(normalized)
        guard pantry.mealOverrides?.isEmpty == false else { return data }
        // Codable encodes [MealSlot: Meal] as alternating key and value entries, not a JSON object.
        guard var root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              var store = root["pantry"] as? [String: Any],
              var overrides = store["mealOverrides"] as? [String: [Any]] else { throw Invalid.data }
        for (date, entries) in overrides where entries.count == 4 {
            if entries[0] as? String == MealSlot.second.rawValue {
                overrides[date] = [entries[2], entries[3], entries[0], entries[1]]
            }
        }
        store["mealOverrides"] = overrides
        root["pantry"] = store
        return try JSONSerialization.data(withJSONObject: root, options: [.sortedKeys, .withoutEscapingSlashes])
    }
}
