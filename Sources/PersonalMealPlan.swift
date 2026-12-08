import Foundation

struct HomeMealOptions {
    let regular: DailyMeals
    let ruofan: DailyMeals
}

struct PersonalMealPlan {
    let targets: MealTargets
    private let week: [HomeMealOptions]

    init(profile: NutritionProfile) throws {
        targets = try profile.targets()
        week = try Self.week(for: targets)
    }

    func menus(on day: PlanDay) -> HomeMealOptions { week[day.weekdayIndex] }

    private static func week(for targets: MealTargets) throws -> [HomeMealOptions] {
        try (0..<7).map { index in
            let base = DailyMeals.atHome(weekdayIndex: index)
            guard let regular = RecipePortions.fit(base, to: targets),
                  let ruofan = RecipePortions.fit(base.usingRuofan(), to: targets) else {
                throw NutritionProfileError.menuUnavailable
            }
            return HomeMealOptions(regular: regular, ruofan: ruofan)
        }
    }
}

private enum RecipePortions {
    private struct Serving {
        let original: FoodPortion
        let nutrition: FoodNutrition
        let slot: MealSlot
        let range: ClosedRange<Int>
        let step: Int
        var grams: Int

        init?(_ original: FoodPortion, slot: MealSlot, scale: Double) {
            guard let grams = original.grams, let food = FoodCatalog.food(named: original.name) else { return nil }
            self.original = original
            self.slot = slot
            nutrition = food.nutrition(for: original.weight)

            // Keep fruit, vegetables, and labelled servings fixed while adjusting the rest.
            switch food.group {
            case .fruit, .vegetable, .shake:
                range = grams...grams
                step = 1
            case .egg:
                range = 50...100
                step = 50
            case .starch where food.name == FoodCatalog.wholeWheatToast.name:
                range = FoodCatalog.toastPortionGrams...food.dailyStockLimit
                step = FoodCatalog.toastPortionGrams
            case .starch where food.name == "燕麦":
                range = 40...150
                step = 5
            case .starch:
                range = slot == .first ? 100...450 : 150...650
                step = 5
            case .protein:
                range = 90...300
                step = 5
            case .yogurt:
                range = 140...360
                step = 10
            case .milk:
                range = 200...400
                step = 10
            case .nuts:
                range = 10...45
                step = 5
            case .oil:
                range = 5...20
                step = 1
            }
            let nearest = Int((Double(grams) * scale / Double(step)).rounded()) * step
            self.grams = min(max(nearest, range.lowerBound), range.upperBound)
        }

        var energy: Double { nutrition.energy * Double(grams) / 100 }
        var protein: Double { nutrition.protein * Double(grams) / 100 }
        var energyStep: Double { nutrition.energy * Double(step) / 100 }
        var proteinStep: Double { nutrition.protein * Double(step) / 100 }
        var portion: FoodPortion { FoodPortion(original.name, grams: grams, weight: original.weight) }

        func allows(_ direction: Int) -> Bool { range.contains(grams + direction * step) }
    }

    static func fit(_ meals: DailyMeals, to targets: MealTargets) -> DailyMeals? {
        let allFoods = meals.first.foods + meals.second.foods
        let reference = PantryPlanner.nutrition(of: allFoods)
        let totalGoal = Double(targets.calories)
        let proteinGoal = Double(targets.proteinGrams)
        let scale = totalGoal / reference.energy
        var servings = MealSlot.allCases.flatMap { slot in
            meals[slot].foods.compactMap { Serving($0, slot: slot, scale: scale) }
        }
        guard servings.count == allFoods.count else { return nil }

        var energy = servings.reduce(0) { $0 + $1.energy }
        var protein = servings.reduce(0) { $0 + $1.protein }
        while protein + 0.001 < proteinGoal {
            let candidates = servings.indices.filter { servings[$0].allows(1) && servings[$0].proteinStep > 0 }
            guard let index = candidates.min(by: {
                servings[$0].energyStep / servings[$0].proteinStep <
                    servings[$1].energyStep / servings[$1].proteinStep
            }) else { return nil }
            energy += servings[index].energyStep
            protein += servings[index].proteinStep
            servings[index].grams += servings[index].step
        }

        while abs(energy - totalGoal) > 2 {
            let direction = energy < totalGoal ? 1 : -1
            let increment = Double(direction)
            let candidates = servings.indices.filter { index in
                let serving = servings[index]
                return serving.allows(direction) &&
                    protein + increment * serving.proteinStep >= proteinGoal - 0.001 &&
                    abs(energy + increment * serving.energyStep - totalGoal) < abs(energy - totalGoal) - 0.001
            }
            guard let index = candidates.min(by: {
                abs(energy + increment * servings[$0].energyStep - totalGoal) <
                    abs(energy + increment * servings[$1].energyStep - totalGoal)
            }) else { break }
            energy += increment * servings[index].energyStep
            protein += increment * servings[index].proteinStep
            servings[index].grams += direction * servings[index].step
        }
        guard abs(energy - totalGoal) <= 25, protein + 0.001 >= proteinGoal else { return nil }

        func meal(_ slot: MealSlot) -> Meal {
            Meal(title: meals[slot].title, foods: servings.filter { $0.slot == slot }.map(\.portion))
        }
        return DailyMeals(first: meal(.first), second: meal(.second))
    }
}
