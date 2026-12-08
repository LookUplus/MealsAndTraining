import Foundation

enum CoffeeChoice: String, Codable, CaseIterable, Identifiable {
    case americano, latte, skip

    var id: Self { self }

    var title: String {
        switch self {
        case .americano: "无糖美式"
        case .latte: "无糖拿铁"
        case .skip: "不喝"
        }
    }
}

struct CoffeeServing: Codable, Equatable {
    static let defaultMilkGrams = 200
    static let milkRange = 25...600

    let choice: CoffeeChoice
    let latteMilkGrams: Int

    init(choice: CoffeeChoice, latteMilkGrams: Int = Self.defaultMilkGrams) {
        self.choice = choice
        self.latteMilkGrams = min(max(latteMilkGrams, Self.milkRange.lowerBound), Self.milkRange.upperBound)
    }

    var requiredMilk: Int { choice == .latte ? latteMilkGrams : 0 }
}

struct CoffeePreferences: Codable {
    var usual: CoffeeServing?
    var byDate: [String: CoffeeServing] = [:]

    func serving(on day: PlanDay, today: PlanDay) -> CoffeeServing? {
        byDate[day.key] ?? (day >= today ? usual : nil)
    }

    mutating func choose(_ choice: CoffeeChoice, on day: PlanDay, today: PlanDay) {
        let milk = serving(on: day, today: today)?.latteMilkGrams ?? usual?.latteMilkGrams ?? CoffeeServing.defaultMilkGrams
        byDate[day.key] = CoffeeServing(choice: choice, latteMilkGrams: milk)
    }

    mutating func changeMilk(to grams: Int, on day: PlanDay, today: PlanDay) {
        guard serving(on: day, today: today)?.choice == .latte else { return }
        byDate[day.key] = CoffeeServing(choice: .latte, latteMilkGrams: grams)
    }
}

struct CoffeePlan {
    let serving: CoffeeServing?
    let milkFromMeals: [MealSlot: [String: Int]]
    let extraMilk: Int
    let milkCalories: Int

    var allocatedMilk: Int { (serving?.requiredMilk ?? 0) - extraMilk }

    func milkDetail(isAway: Bool) -> String {
        let energy = "牛奶约 \(milkCalories) 大卡"
        if isAway && allocatedMilk == 0 { return "外食咖啡单列 · \(energy)" }
        if extraMilk == 0 { return "从餐单的牛奶分出 · \(energy)" }
        if allocatedMilk == 0 { return "另计 \(extraMilk) 克牛奶 · \(energy)" }
        return "餐单内 \(allocatedMilk) 克，另计 \(extraMilk) 克 · \(energy)"
    }

    init(serving: CoffeeServing?, meals: DailyMeals, isAway: Bool) {
        self.serving = serving
        var remainingMilk = serving?.requiredMilk ?? 0
        var portions: [MealSlot: [String: Int]] = [:]
        var calories = 0.0

        if !isAway {
            for slot in MealSlot.allCases {
                for food in meals[slot].foods where remainingMilk > 0 {
                    guard let grams = food.grams, grams > 0,
                          let ingredient = FoodCatalog.food(named: food.name), ingredient.isDairyMilk else { continue }
                    let allocated = min(remainingMilk, grams)
                    portions[slot, default: [:]][food.id] = allocated
                    calories += Double(allocated) * ingredient.prepared.energy / 100
                    remainingMilk -= allocated
                }
            }
        }

        let ordinaryMilk = FoodCatalog.standardMilk.prepared
        milkFromMeals = portions
        extraMilk = remainingMilk
        milkCalories = Int((calories + Double(remainingMilk) * ordinaryMilk.energy / 100).rounded())
    }
}
