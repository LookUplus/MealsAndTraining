import Foundation

struct LateSnack: Codable, Equatable, Identifiable {
    let title: String
    let foods: [FoodPortion]

    var id: String { "\(title)/\(usesStock ? "stock" : "regular")" }
    var usesStock: Bool { foods.contains { $0.pantryID != nil } }

    var stockUsageText: String? {
        let portions = foods.filter { $0.pantryID != nil }.map { "\($0.name) \($0.amount)" }
        return portions.isEmpty ? nil : "使用库存 " + portions.joined(separator: "、")
    }

    var portions: String {
        if foods.count == 1, let food = foods.first, food.name == title { return food.amount }
        return foods.map { "\($0.name) \($0.amount)" }.joined(separator: " ＋ ")
    }

    var nutrition: FoodNutrition { PantryPlanner.nutrition(of: foods) }

    var nutritionLabel: String {
        let nutrients = nutrition
        let energy = "约 \(nutrients.roundedCalories) 大卡"
        if nutrients.roundedProtein == 0 { return energy }
        return "\(energy) · 蛋白质约 \(nutrients.roundedProtein) 克"
    }
}

struct SnackBudget: Codable, Equatable {
    let targets: MealTargets?
    let referenceEnergy: Double
    let minimumProtein: Double

    init(reference: DailyMeals, targets: MealTargets?) {
        let nutrition = PantryPlanner.nutrition(of: reference.first.foods + reference.second.foods)
        self.targets = targets
        referenceEnergy = nutrition.energy
        minimumProtein = min(nutrition.protein, targets.map { Double($0.proteinGrams) } ?? PantryPlanner.proteinReference)
    }
}

struct LateSnackPlan {
    static let timeLabel = "23:30"

    let confirmedCount: Int
    let recorded: LateSnack?
    let intake: FoodNutrition?
    let choices: [LateSnack]
    let message: String
    private let includesCoffee: Bool

    var mealsAreComplete: Bool { confirmedCount == MealSlot.allCases.count }

    var intakeLabel: String? {
        guard let intake else { return nil }
        let source = includesCoffee ? "两餐及已选咖啡" : "两餐"
        return "\(source)约 \(intake.roundedCalories) 大卡 · 蛋白质约 \(intake.roundedProtein) 克"
    }

    var totalLabel: String? {
        guard let intake, let recorded else { return nil }
        return "计入这份加餐后，合计约 \(Int((intake.energy + recorded.nutrition.energy).rounded())) 大卡。"
    }

    init(menu: PantryMenu, budget: SnackBudget, coffee: CoffeePlan, recorded: LateSnack?,
         inventory: [PantryItem] = [], isPast: Bool = false) {
        confirmedCount = menu.confirmed.count
        self.recorded = recorded
        includesCoffee = coffee.serving.map { $0.choice != .skip } ?? false
        guard menu.confirmed.count == MealSlot.allCases.count else {
            intake = nil
            choices = []
            message = isPast ? "当天共确认了 \(confirmedCount) 餐，记录不足以估算加餐。" : "两餐都确认吃完后，会按当天记录给加餐建议。"
            return
        }

        let eaten = menu.meals.first.foods + menu.meals.second.foods
        guard eaten.allSatisfy({ food in
            food.grams != nil && FoodCatalog.food(named: food.name) != nil
        }) else {
            intake = nil
            choices = Self.prioritizingStock(in: [Self.yogurt, Self.eggAndCucumber], from: inventory, maximumEnergy: 100)
            message = "餐食按份数记录。还饿的话，可以从下面任选一小份。"
            return
        }

        let extraMilk = FoodPortion(FoodCatalog.standardMilk.name, grams: coffee.extraMilk)
        let consumed = PantryPlanner.nutrition(of: eaten + [extraMilk])
        intake = consumed

        let recipes: [LateSnack]
        let maximumEnergy: Double
        let needsProtein = consumed.protein < budget.minimumProtein
        var needsFruit = false
        let advice: String
        if needsProtein {
            recipes = [Self.proteinYogurt, Self.eggAndSoyMilk]
            maximumEnergy = 160
            advice = "按已确认的份量估算，蛋白质低于原餐单参考。还饿的话，可以优先选一份带蛋白质的。"
        } else if consumed.energy > budget.referenceEnergy + PantryPlanner.energyTolerance {
            recipes = [Self.eggAndCucumber, Self.apple]
            maximumEnergy = 100
            advice = "已记录的摄入高于原餐单估算。还饿的话，可以先选一小份。"
        } else if !eaten.contains(where: { FoodCatalog.food(named: $0.name)?.group == .fruit }) {
            recipes = [Self.yogurtAndBanana, Self.apple]
            maximumEnergy = 150
            needsFruit = true
            advice = "两餐记录里没有水果。想垫一点的话，可以加一小份水果。"
        } else if eaten.contains(where: { FoodCatalog.food(named: $0.name)?.group == .yogurt }) {
            recipes = [Self.eggAndCucumber, Self.soyMilk]
            maximumEnergy = 150
            advice = "两餐记录里已有酸奶和水果。还饿的话，下面任选一小份。"
        } else {
            recipes = [Self.proteinYogurt, Self.eggAndCucumber]
            maximumEnergy = 150
            advice = "两餐的蛋白质已达到原餐单参考。还饿的话，下面挑一小份就好。"
        }
        let remaining = budget.targets.map { max(0, Double($0.calories) - consumed.energy) }
        let limit = min(maximumEnergy, remaining ?? maximumEnergy)
        let options = Self.prioritizingStock(in: recipes, from: inventory, maximumEnergy: limit,
                                             minimumProtein: needsProtein ? 12 : 0, includesFruit: needsFruit)
        if let remaining, options.isEmpty {
            let available = Int(remaining)
            choices = Self.prioritizingStock(in: [Self.cucumber, Self.tomato], from: inventory, maximumEnergy: limit)
            if choices.isEmpty {
                let source = includesCoffee ? "两餐及咖啡" : "两餐"
                message = "按\(source)估算，当天已接近或达到个人能量目标，未安排额外加餐。"
            } else {
                message = "距离个人能量目标约有 \(available) 大卡，还饿的话可以选一小份。"
            }
        } else {
            choices = options
            message = advice
        }
    }

    private static func prioritizingStock(in recipes: [LateSnack], from inventory: [PantryItem], maximumEnergy: Double,
                                           minimumProtein: Double = 0, includesFruit: Bool = false) -> [LateSnack] {
        func fits(_ candidate: LateSnack) -> Bool {
            let nutrition = candidate.nutrition
            return nutrition.energy <= maximumEnergy && nutrition.protein >= minimumProtein &&
                (!includesFruit || candidate.foods.contains { FoodCatalog.food(named: $0.name)?.group == .fruit })
        }
        let plainOptions = recipes.filter(fits)
        guard !inventory.isEmpty else { return plainOptions }
        let standalone = inventory.compactMap { stockServing($0, maximumEnergy: maximumEnergy) }
        let withStock = recipes.map { recipe in
            let foods = recipe.foods.map { portion -> FoodPortion in
                guard let grams = portion.grams,
                      let item = inventory.first(where: { item in
                          guard case .suitable(let food, _) = item.assessment else { return false }
                          return food.name == portion.name && item.weight == portion.weight && (item.grams ?? grams) >= grams
                      }) else { return portion }
                return FoodPortion(portion.name, grams: grams, weight: portion.weight, pantryID: item.id)
            }
            return LateSnack(title: recipe.title, foods: foods)
        }

        let direct = (standalone + withStock).first { $0.usesStock && fits($0) }
        let stockChoice = direct ?? standalone.lazy.compactMap { stock in
            withStock.lazy.compactMap { recipe -> LateSnack? in
                guard !recipe.foods.contains(where: { part in stock.foods.contains { $0.name == part.name } }) else {
                    return nil
                }
                return LateSnack(title: stock.title + " ＋ " + recipe.title, foods: stock.foods + recipe.foods)
            }.first(where: fits)
        }.first

        guard let stockChoice else { return plainOptions }
        if let plain = plainOptions.first(where: { $0.title != stockChoice.title }) ?? plainOptions.first {
            return [stockChoice, plain]
        }
        if let alternate = [Self.cucumber, Self.tomato, Self.apple, Self.proteinYogurt]
            .first(where: { $0.title != stockChoice.title && fits($0) }) {
            return [stockChoice, alternate]
        }
        let standardFoods = stockChoice.foods.map { portion in
            guard let grams = portion.grams else { return portion }
            return FoodPortion(portion.name, grams: grams, weight: portion.weight)
        }
        return [stockChoice, LateSnack(title: stockChoice.title, foods: standardFoods)]
    }

    private static func stockServing(_ item: PantryItem, maximumEnergy: Double) -> LateSnack? {
        guard case .suitable(let food, _) = item.assessment else { return nil }
        let serving: Int
        let minimum: Int
        switch food.group {
        case .egg:
            serving = 50
            minimum = 50
        case .fruit, .yogurt:
            serving = food.group == .yogurt ? 150 : 120
            minimum = 60
        case .milk:
            serving = 200
            minimum = 100
        case .vegetable where ["黄瓜", "番茄", "生菜", "胡萝卜", "彩椒"].contains(food.name):
            serving = 100
            minimum = 40
        case .protein where item.weight == .prepared && ["鸡胸肉", "去皮鸡腿肉", "水浸金枪鱼"].contains(food.name):
            serving = 60
            minimum = 30
        case .starch where item.weight == .prepared && ["土豆", "红薯", "玉米粒", "南瓜"].contains(food.name):
            serving = 100
            minimum = 50
        default:
            return nil
        }
        let available = min(serving, item.grams ?? serving)
        let energyPer100 = food.nutrition(for: item.weight).energy
        let limit = min(Double(serving), maximumEnergy * 100 / energyPer100)
        let grams = Double(available) <= limit ? available : Int(limit / 5) * 5
        guard grams >= minimum else { return nil }
        let title = food.group == .egg ? "水煮蛋" : food.name
        return LateSnack(title: title, foods: [FoodPortion(food.name, grams: grams, weight: item.weight, pantryID: item.id)])
    }

    private static let cucumber = LateSnack(title: "黄瓜", foods: [FoodPortion("黄瓜", grams: 100)])
    private static let tomato = LateSnack(title: "番茄", foods: [FoodPortion("番茄", grams: 100)])
    private static let yogurt = LateSnack(title: "无糖酸奶", foods: [FoodPortion("无糖酸奶", grams: 120)])
    private static let proteinYogurt = LateSnack(title: "无糖高蛋白酸奶", foods: [
        FoodPortion("无糖高蛋白酸奶", grams: 150)
    ])
    private static let eggAndCucumber = LateSnack(title: "水煮蛋配黄瓜", foods: [
        FoodPortion("鸡蛋", grams: 50), FoodPortion("黄瓜", grams: 100)
    ])
    private static let eggAndSoyMilk = LateSnack(title: "水煮蛋配无糖豆浆", foods: [
        FoodPortion("鸡蛋", grams: 50), FoodPortion("无糖豆浆", grams: 200)
    ])
    private static let soyMilk = LateSnack(title: "无糖豆浆", foods: [FoodPortion("无糖豆浆", grams: 200)])
    private static let apple = LateSnack(title: "一小份苹果", foods: [FoodPortion("苹果", grams: 120)])
    private static let yogurtAndBanana = LateSnack(title: "无糖高蛋白酸奶配香蕉", foods: [
        FoodPortion("无糖高蛋白酸奶", grams: 120), FoodPortion("香蕉", grams: 60)
    ])
}
