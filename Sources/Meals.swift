import Foundation

enum RuofanShake {
    static let name = "若饭代餐粉"
    static let variant = "定制版 2:3:5 · 醇香原味"
    static let grams = 90
    static let waterML = 270
    static let kilojoules = 1761
    static let calories = Double(kilojoules) / 4.184
    static let protein = 30.6
    static let fat = 23.8
    static let carbohydrate = 16.7
    static let fiber = 9.5
    static let sodiumMG = 464
    static let calciumMG = 300

    static let food = PantryFood(name, .shake, calories * 100 / Double(grams), protein * 100 / Double(grams),
                                 aliases: ["若饭", "若饭代餐", "若饭代餐奶昔", "若饭2:3:5", "若饭定制版2:3:5"])

    static var preparation: String {
        "用 \(grams) 克干粉加约 \(waterML) 毫升水冲调，水温低于 40°C。"
    }

    static var nutrition: String {
        "每份约 \(Int(calories.rounded())) 大卡 · 蛋白质 \(protein) 克 · 脂肪 \(fat) 克 · 碳水 \(carbohydrate) 克"
    }

    static var otherNutrition: String {
        "膳食纤维 \(fiber) 克 · 钠 \(sodiumMG) 毫克 · 钙 \(calciumMG) 毫克"
    }
}

struct FoodPortion: Codable, Equatable, Identifiable {
    let name: String
    let amount: String
    let grams: Int?
    let weight: FoodWeight
    let pantryID: UUID?

    var id: String { "\(name)/\(weight.rawValue)/\(pantryID?.uuidString ?? "regular")" }

    init(_ name: String, _ amount: String) {
        self.name = name
        self.amount = amount
        grams = nil
        weight = .prepared
        pantryID = nil
    }

    init(_ name: String, grams: Int, weight: FoodWeight = .prepared, pantryID: UUID? = nil) {
        self.name = name
        self.grams = grams
        self.weight = weight
        self.pantryID = pantryID
        if name == "鸡蛋", grams.isMultiple(of: 50) {
            amount = "\(grams / 50) 个（约 \(grams) 克）"
        } else if name == RuofanShake.name {
            amount = "\(grams) 克（干粉）"
        } else {
            let rawLabel = name == "荞麦面" ? "干重" : "生重"
            amount = "\(grams) 克" + (weight == .raw ? "（\(rawLabel)）" : "")
        }
    }
}

struct Meal: Codable, Equatable {
    let title: String
    let foods: [FoodPortion]

    var usesRuofan: Bool { foods.contains { $0.name == RuofanShake.name } }
    var usesStock: Bool { foods.contains { $0.pantryID != nil } }
    var measuredNutrition: FoodNutrition? {
        guard !foods.isEmpty, foods.allSatisfy({ $0.grams != nil && FoodCatalog.food(named: $0.name) != nil })
        else { return nil }
        return PantryPlanner.nutrition(of: foods)
    }
}

enum MealSlot: String, Codable, CaseIterable, Identifiable {
    case first, second

    var id: Self { self }
    var title: String { self == .first ? "第一餐" : "第二餐" }
}

enum MealLocation: String, Codable, Hashable, CaseIterable, Identifiable {
    case home, out

    var id: Self { self }
    var title: String { self == .home ? "在家" : "外食" }
    var icon: String { self == .home ? "house" : "fork.knife" }
}

struct MealLocations: Codable, Hashable {
    var first: MealLocation
    var second: MealLocation

    init(first: MealLocation, second: MealLocation) {
        self.first = first
        self.second = second
    }

    init(isAway: Bool) {
        let location: MealLocation = isAway ? .out : .home
        self.init(first: location, second: location)
    }

    subscript(_ slot: MealSlot) -> MealLocation {
        get { slot == .first ? first : second }
        set {
            if slot == .first { first = newValue } else { second = newValue }
        }
    }

    var isMixed: Bool { first != second }
    var allOut: Bool { first == .out && second == .out }
    var summary: String {
        isMixed ? "第一餐\(first.title) · 第二餐\(second.title)" : "两餐\(first.title)"
    }
}

struct DailyMeals: Equatable {
    let first: Meal
    let second: Meal

    subscript(slot: MealSlot) -> Meal {
        switch slot {
        case .first: first
        case .second: second
        }
    }

    func usingRuofan() -> Self {
        let foods = first.foods.compactMap { portion -> FoodPortion? in
            switch portion.name {
            case "无糖高蛋白酸奶", "原味坚果": nil
            case FoodCatalog.wholeWheatToast.name: FoodPortion(portion.name, grams: FoodCatalog.toastPortionGrams)
            case "土豆": FoodPortion(portion.name, grams: 190)
            case "燕麦": FoodPortion(portion.name, grams: 85)
            default: portion
            }
        }
        let title = foods.contains { $0.name == "土豆" } ? "若饭奶昔配土豆鸡蛋" : "若饭奶昔配燕麦鸡蛋"
        let shake = FoodPortion(RuofanShake.name, grams: RuofanShake.grams)
        return Self(first: Meal(title: title, foods: [shake] + foods), second: second)
    }

    static func atHome(on day: PlanDay) -> Self {
        atHome(weekdayIndex: day.weekdayIndex)
    }

    static func atHome(weekdayIndex: Int) -> Self {
        let potatoBreakfast = [1, 3, 5].contains(weekdayIndex)
        let salmonDinner = [1, 4, 5].contains(weekdayIndex)
        return Self(first: potatoBreakfast ? potatoAndEggs : oatsAndEgg,
                    second: salmonDinner ? salmonAndPotatoes : chickenAndPotatoes)
    }

    static func away(on day: PlanDay, awayDays: Set<PlanDay>) -> Self {
        if !awayDays.contains(day.addingDays(-1)) { return departure }
        if !awayDays.contains(day.addingDays(1)) { return returnTrip }

        var daysSinceDeparture = 0
        var previous = day.addingDays(-1)
        while awayDays.contains(previous) {
            daysSinceDeparture += 1
            previous = previous.addingDays(-1)
        }
        return daysSinceDeparture.isMultiple(of: 2) ? restaurant : hotel
    }

    static func diningOut(on day: PlanDay) -> Self {
        let number = PlanDay.calendar.ordinality(of: .day, in: .era, for: day.date) ?? day.day
        return diningOutMenus[number % diningOutMenus.count]
    }

    private static let diningOutMenus = [
        departure, restaurant, returnTrip,
        Self(first: Meal(title: "自选早餐配酸奶", foods: hotel.first.foods), second: hotel.second)
    ]

    private static let oatsAndEgg = Meal(title: "燕麦酸奶碗配鸡蛋", foods: [
        FoodPortion("燕麦", grams: 90),
        FoodPortion("无糖高蛋白酸奶", grams: 300),
        FoodPortion("鸡蛋", grams: 50),
        FoodPortion("香蕉", grams: 150),
        FoodPortion("原味坚果", grams: 30)
    ])

    private static let potatoAndEggs = Meal(title: "土豆鸡蛋配吐司", foods: [
        FoodPortion("土豆", grams: 220),
        FoodPortion("鸡蛋", grams: 100),
        FoodPortion(FoodCatalog.wholeWheatToast.name, grams: FoodCatalog.wholeWheatToast.dailyStockLimit),
        FoodPortion("无糖高蛋白酸奶", grams: 250),
        FoodPortion("番茄", grams: 150),
        FoodPortion("苹果", grams: 150),
        FoodPortion("原味坚果", grams: 15)
    ])

    private static let chickenAndPotatoes = Meal(title: "鸡胸肉配蒸土豆", foods: [
        FoodPortion("鸡胸肉", grams: 160),
        FoodPortion("土豆", grams: 350),
        FoodPortion("西兰花", grams: 200),
        FoodPortion("番茄", grams: 150),
        FoodPortion("烹调油", grams: 10),
        FoodPortion("苹果", grams: 150),
        FoodPortion("纯牛奶", grams: 250)
    ])

    private static let salmonAndPotatoes = Meal(title: "烤三文鱼配蒸土豆", foods: [
        FoodPortion("三文鱼", grams: 180),
        FoodPortion("土豆", grams: 350),
        FoodPortion("西兰花", grams: 200),
        FoodPortion("生菜", grams: 150),
        FoodPortion("烹调油", grams: 8),
        FoodPortion("橙子", grams: 150),
        FoodPortion("纯牛奶", grams: 250)
    ])

    private static let departure = Self(
        first: Meal(title: "便利店鸡胸和红薯", foods: [
            FoodPortion("即食鸡胸", "1 袋"),
            FoodPortion("茶叶蛋", "1 个"),
            FoodPortion("烤红薯", "1 个"),
            FoodPortion("原味酸奶", "1 盒")
        ]),
        second: Meal(title: "白切鸡（或烤鸡腿）", foods: [
            FoodPortion("白切鸡或烤鸡腿", "1 份"),
            FoodPortion("蔬菜", "2 份"),
            FoodPortion("米饭", "1 小碗")
        ])
    )

    private static let hotel = Self(
        first: Meal(title: "酒店自助早餐搭配", foods: [
            FoodPortion("水煮蛋", "1–2 个"),
            FoodPortion("原味酸奶", "1 份"),
            FoodPortion("燕麦或全麦面包", "1 份"),
            FoodPortion("水果", "1 份")
        ]),
        second: Meal(title: "烤三文鱼定食", foods: [
            FoodPortion("烤三文鱼", "1 份"),
            FoodPortion("蔬菜", "多加一份"),
            FoodPortion("毛豆", "1 份"),
            FoodPortion("米饭", "1 份")
        ])
    )

    private static let restaurant = Self(
        first: Meal(title: "清汤牛肉面或牛肉粉", foods: [
            FoodPortion("清汤牛肉面或粉", "1 碗"),
            FoodPortion("牛肉", "多加一份"),
            FoodPortion("烫青菜", "1 份")
        ]),
        second: Meal(title: "清蒸鱼配青菜豆腐", foods: [
            FoodPortion("清蒸鱼", "1 份"),
            FoodPortion("豆腐", "1 份"),
            FoodPortion("青菜", "1 份"),
            FoodPortion("米饭", "1 小碗")
        ])
    )

    private static let returnTrip = Self(
        first: Meal(title: "鸡肉三明治和牛奶", foods: [
            FoodPortion("鸡肉全麦三明治", "1 份"),
            FoodPortion("茶叶蛋", "1 个"),
            FoodPortion("纯牛奶", "1 份"),
            FoodPortion("水果", "1 份")
        ]),
        second: Meal(title: "鸡肉饭或瘦牛肉饭", foods: [
            FoodPortion("鸡肉或瘦牛肉", "1 份"),
            FoodPortion("蔬菜", "2 份"),
            FoodPortion("米饭", "1 份"),
            FoodPortion("酱汁", "另放")
        ])
    )
}
