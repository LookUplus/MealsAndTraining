import Foundation

struct MealAlternative: Identifiable {
    let portion: FoodPortion
    let meal: Meal
    let recentDays: Int
    let unweighedStock: Bool

    var id: String { portion.name }
}

struct MealAlternatives {
    static let historyWindow = 7

    let choices: [MealAlternative]
    let recordedDays: Int

    static func ingredients(in meal: Meal) -> [String] {
        meal.foods.reduce(into: []) { names, portion in
            guard let grams = portion.grams, grams > 0, let food = FoodCatalog.food(named: portion.name),
                  food.group != .oil, food.group != .shake, !names.contains(portion.name) else { return }
            names.append(portion.name)
        }
    }

    static func options(for name: String, in slot: MealSlot, details: DayDetails, pantry: PantryState) -> Self {
        let day = details.plan.day
        let menu = details.menu
        let meal = menu.meals[slot]
        guard day == details.today, details.locations[slot] == .home, !menu.confirmed.contains(slot),
              ingredients(in: meal).contains(name), let original = FoodCatalog.food(named: name)
        else { return Self(choices: [], recordedDays: 0) }

        let history = foodHistory(before: day, pantry: pantry)
        let sources = meal.foods.filter { $0.name == name }
        let sourceGrams = sources.reduce(0) { $0 + ($1.grams ?? 0) }
        let removed = PantryPlanner.nutrition(of: sources)
        let kept = MealSlot.allCases.flatMap { entry in
            entry == slot ? menu.meals[entry].foods.filter { $0.name != name } : menu.meals[entry].foods
        }
        let remaining = PantryPlanner.nutrition(of: kept)
        let milkForCoffee = sources.reduce(0) { $0 + (details.coffee.milkFromMeals[slot]?[$1.id] ?? 0) }
        let referenceMeals = details.referenceMeals
        let reference = PantryPlanner.nutrition(of: referenceMeals.first.foods + referenceMeals.second.foods)
        let energyLimit = max(remaining.energy + removed.energy, reference.energy + PantryPlanner.energyTolerance)
        let energyFloor = min(remaining.energy + removed.energy, reference.energy - 2 * PantryPlanner.energyTolerance)
        let proteinFloor = min(remaining.protein + removed.protein, reference.protein, details.proteinGoal)

        let pantryUse = MealSlot.allCases.filter { !menu.confirmed.contains($0) }.flatMap { entry in
            entry == slot ? menu.meals[entry].foods.filter { $0.name != name } : menu.meals[entry].foods
        }.reduce(into: [UUID: Int]()) { used, portion in
            if let id = portion.pantryID { used[id, default: 0] += portion.grams ?? 0 }
        }
        let stock = pantry.availableItems(on: day)
        let offered = candidates(for: original).compactMap { candidate -> RankedAlternative? in
            guard candidate.name != name,
                  milkForCoffee == 0 || candidate.isDairyMilk,
                  candidate.name != FoodCatalog.wholeWheatToast.name || slot == .first else { return nil }
            let alreadyPlanned = kept.filter { $0.name == candidate.name }
            let limit = candidate.dailyStockLimit - alreadyPlanned.reduce(0) { $0 + ($1.grams ?? 0) }
            let step = candidate.group == .egg || candidate.name == FoodCatalog.wholeWheatToast.name
                ? FoodCatalog.toastPortionGrams : 5

            // Try available inventory first using the weight basis it was entered with.
            let variants: [PantryItem?] = stock.filter { item in
                guard case .suitable(let food, _) = item.assessment else { return false }
                return food.name == candidate.name
            }.map(Optional.some) + [nil]
            let portions = variants.compactMap { item -> Serving? in
                let weight = item?.weight ?? .prepared
                let nutrition = candidate.nutrition(for: weight)
                let reserved = item.map { pantryUse[$0.id, default: 0] } ?? 0
                let stockLeft = item?.grams.map { $0 - reserved } ?? (reserved == 0 ? limit : 0)
                let target = original.group == .vegetable ? Double(sourceGrams) : removed.energy * 100 / nutrition.energy
                let minimum = max(milkForCoffee, Int((target * 0.65).rounded(.up)))
                let best = stride(from: step, through: min(limit, stockLeft), by: step).filter { grams in
                    let energy = Double(grams) * nutrition.energy / 100
                    let protein = Double(grams) * nutrition.protein / 100
                    return grams >= minimum && remaining.energy + energy <= energyLimit + 0.001 &&
                        remaining.energy + energy >= energyFloor - 0.001 && remaining.protein + protein >= proteinFloor - 0.001
                }.min { abs(Double($0) - target) < abs(Double($1) - target) }
                guard let best else { return nil }
                let portion = FoodPortion(candidate.name, grams: best, weight: weight, pantryID: item?.id)
                let energyDifference = abs(PantryPlanner.nutrition(of: [portion]).energy - removed.energy)
                return Serving(portion: portion, unweighedStock: item != nil && item?.grams == nil, difference: energyDifference)
            }
            guard let selected = portions.min(by: { $0.rank < $1.rank }) else { return nil }

            let dates = history.compactMap { $0.value.contains(candidate.name) ? $0.key : nil }
            let changedMeal = replacing(name, with: selected.portion, in: meal)
            let option = MealAlternative(portion: selected.portion, meal: changedMeal,
                                         recentDays: dates.count, unweighedStock: selected.unweighedStock)
            return RankedAlternative(option: option, lastEaten: dates.max() ?? "", onMenu: !alreadyPlanned.isEmpty,
                                     sameGroup: original.group == candidate.group, serving: selected)
        }
        return Self(choices: offered.sorted { $0.rank < $1.rank }.map(\.option), recordedDays: history.count)
    }

    private struct Serving {
        let portion: FoodPortion
        let unweighedStock: Bool
        let difference: Double

        var rank: (Int, Double) { (portion.pantryID == nil ? 2 : (unweighedStock ? 1 : 0), difference) }
    }

    private struct RankedAlternative {
        let option: MealAlternative
        let lastEaten: String
        let onMenu: Bool
        let sameGroup: Bool
        let serving: Serving

        var rank: (Int, String, Int, Int, Int, Double) {
            (option.recentDays, lastEaten, onMenu ? 1 : 0, serving.rank.0, sameGroup ? 0 : 1, serving.difference)
        }
    }

    private static func candidates(for original: PantryFood) -> [PantryFood] {
        let sameGroup = FoodCatalog.ingredients(in: original.group)
        switch original.group {
        case .egg:
            return sameGroup + FoodCatalog.ingredients(in: .protein)
        case .yogurt:
            return sameGroup + ["北豆腐", "嫩豆腐", "毛豆仁", "无糖豆浆"].compactMap(FoodCatalog.food(named:))
        default:
            return sameGroup
        }
    }

    private static func foodHistory(before day: PlanDay, pantry: PantryState) -> [String: Set<String>] {
        let dates = Set((1...historyWindow).map { day.addingDays(-$0).key })
        var history: [String: Set<String>] = [:]

        func add(_ portions: [FoodPortion], date: String) {
            let names = portions.compactMap { portion -> String? in
                guard case .suitable(let food, _) = FoodCatalog.assess(portion.name) else { return nil }
                return food.name
            }
            history[date, default: []].formUnion(names)
        }

        for record in pantry.records where dates.contains(record.day) { add(record.meal.foods, date: record.day) }
        for (date, snack) in pantry.lateSnacks ?? [:] where dates.contains(date) { add(snack.foods, date: date) }
        return history
    }

    private static func replacing(_ name: String, with portion: FoodPortion, in meal: Meal) -> Meal {
        var inserted = false
        let foods = meal.foods.compactMap { food -> FoodPortion? in
            guard food.name == name else { return food }
            guard !inserted else { return nil }
            inserted = true
            return portion
        }
        let mainFoods = foods.filter { food in
            guard let group = FoodCatalog.food(named: food.name)?.group else { return false }
            return [.protein, .egg, .starch, .yogurt, .shake].contains(group)
        }
        let names = mainFoods.prefix(2).map { $0.name == RuofanShake.name ? "若饭奶昔" : $0.name }
        let title = names.isEmpty ? portion.name : names.joined(separator: "配")
        return Meal(title: title, foods: PantryPlanner.merging(foods))
    }
}
