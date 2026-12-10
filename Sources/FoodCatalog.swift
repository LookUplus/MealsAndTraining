import Foundation

enum FoodWeight: String, Codable, CaseIterable {
    case raw, prepared

    var title: String { self == .raw ? "生重" : "熟重" }
}

enum FoodGroup: Equatable {
    case protein, egg, starch, vegetable, fruit, yogurt, milk, nuts, shake, oil

    var defaultStockLimit: Int {
        switch self {
        case .protein: 280
        case .egg: 100
        case .starch: 380
        case .vegetable: 260
        case .fruit: 240
        case .yogurt: 320
        case .milk: 300
        case .nuts: 30
        case .shake: RuofanShake.grams
        case .oil: 0
        }
    }
}

struct FoodNutrition: Equatable {
    let energy: Double
    let protein: Double

    var roundedCalories: Int { Int(energy.rounded()) }
    var roundedProtein: Int { Int(protein.rounded()) }

    init(_ energy: Double, _ protein: Double) {
        self.energy = energy
        self.protein = protein
    }
}

struct PantryFood: Equatable {
    let name: String
    let group: FoodGroup
    let prepared: FoodNutrition
    let raw: FoodNutrition?
    let aliases: [String]
    let dailyStockLimit: Int

    init(_ name: String, _ group: FoodGroup, _ energy: Double, _ protein: Double,
         raw: FoodNutrition? = nil, aliases: [String] = [], dailyStockLimit: Int? = nil) {
        self.name = name
        self.group = group
        prepared = FoodNutrition(energy, protein)
        self.raw = raw
        self.aliases = aliases
        self.dailyStockLimit = dailyStockLimit ?? group.defaultStockLimit
    }

    func nutrition(for weight: FoodWeight) -> FoodNutrition {
        weight == .raw ? raw ?? prepared : prepared
    }

    var isDairyMilk: Bool { name == "纯牛奶" || name == "全脂牛奶" }
}

enum FoodAssessment: Equatable {
    case suitable(PantryFood, FoodWeight)
    case excluded(String)
    case unknown

    var message: String {
        switch self {
        case .suitable(let food, _) where food.group == .shake: "按干粉克数记录。库存够一份时，可优先安排在家日的第一餐。"
        case .suitable(let food, _) where food.name == FoodCatalog.wholeWheatToast.name:
            "全麦吐司在第一餐按 \(FoodCatalog.toastPortionGrams) 或 \(food.dailyStockLimit) 克安排。"
        case .suitable(let food, _): "优先用于适合的在家餐。\(food.name)会按份量替换。"
        case .excluded(let reason): reason
        case .unknown: "食材或做法不够明确，暂不排入。可以改成更具体的名称。"
        }
    }
}

enum FoodCatalog {
    static let standardMilk = PantryFood("纯牛奶", .milk, 50, 3.3, aliases: ["牛奶", "低脂奶", "低脂牛奶", "低脂纯牛奶"])
    static let toastPortionGrams = 50
    static let wholeWheatToast = PantryFood("全麦吐司", .starch, 252, 12.5,
                                          aliases: ["全麦面包", "全麦切片", "whole wheat bread"],
                                          dailyStockLimit: 2 * toastPortionGrams)

    // Approximate values per 100 g of the edible portion, based on USDA FoodData Central.
    private static let foods: [PantryFood] = [
        PantryFood("鸡胸肉", .protein, 165, 31, raw: .init(120, 22.5), aliases: ["鸡胸", "鸡里脊", "鸡柳", "去皮鸡胸肉", "chicken breast"]),
        PantryFood("去皮鸡腿肉", .protein, 179, 24.8, raw: .init(121, 19.7), aliases: ["去皮鸡腿", "脱皮鸡腿肉"]),
        PantryFood("三文鱼", .protein, 206, 22.1, raw: .init(208, 20.4), aliases: ["鲑鱼", "salmon"]),
        PantryFood("鳕鱼", .protein, 89, 19.9, raw: .init(82, 17.8), aliases: ["真鳕鱼", "鳕鱼柳"]),
        PantryFood("鲈鱼", .protein, 124, 23.6, raw: .init(97, 18.4)),
        PantryFood("虾仁", .protein, 99, 24, raw: .init(85, 20.1), aliases: ["去壳虾", "鲜虾仁", "shrimp"]),
        PantryFood("瘦牛肉", .protein, 190, 29, raw: .init(145, 22), aliases: ["牛里脊", "牛腱", "牛腱子", "牛后腿肉", "瘦牛排"]),
        PantryFood("猪里脊", .protein, 143, 26, raw: .init(120, 20.7), aliases: ["瘦猪肉", "瘦肉", "猪瘦肉", "小里脊"]),
        PantryFood("北豆腐", .protein, 116, 12, aliases: ["豆腐", "老豆腐", "硬豆腐", "板豆腐", "firm tofu", "tofu"]),
        PantryFood("嫩豆腐", .protein, 62, 6.6, aliases: ["内酯豆腐", "软豆腐"]),
        PantryFood("毛豆仁", .protein, 121, 11.9, aliases: ["毛豆", "青毛豆仁", "edamame"]),
        PantryFood("水浸金枪鱼", .protein, 116, 25.5, aliases: ["水浸金枪鱼罐头", "水煮金枪鱼罐头", "水浸吞拿鱼"]),
        PantryFood("鸡蛋", .egg, 155, 12.6, aliases: ["全蛋", "水煮蛋", "白煮蛋", "白蛋", "egg", "eggs"]),
        PantryFood("土豆", .starch, 87, 1.9, raw: .init(77, 2.1), aliases: ["马铃薯", "洋芋", "potato"]),
        PantryFood("红薯", .starch, 90, 2, raw: .init(86, 1.6), aliases: ["地瓜", "番薯", "紫薯", "甘薯", "甜薯", "sweet potato"]),
        PantryFood("玉米粒", .starch, 96, 3.4, raw: .init(86, 3.3), aliases: ["玉米", "甜玉米", "玉米仁"]),
        PantryFood("山药", .starch, 67, 1.5, raw: .init(57, 1.9), aliases: ["铁棍山药", "淮山"]),
        PantryFood("南瓜", .starch, 34, 1, raw: .init(34, 1), aliases: ["贝贝南瓜", "板栗南瓜", "老南瓜"]),
        PantryFood("燕麦", .starch, 379, 13.2, aliases: ["燕麦片", "原味燕麦片", "无糖燕麦", "oats"]),
        wholeWheatToast,
        PantryFood("荞麦面", .starch, 99, 5.1, raw: .init(344, 14), aliases: ["荞麦面条", "原味荞麦面"]),
        PantryFood("西兰花", .vegetable, 35, 2.4, raw: .init(34, 2.8), aliases: ["西蓝花", "绿花椰菜", "broccoli"]),
        PantryFood("番茄", .vegetable, 18, 0.9, aliases: ["西红柿", "小番茄", "圣女果", "樱桃番茄", "tomato"]),
        PantryFood("生菜", .vegetable, 15, 1.4, aliases: ["罗马生菜", "结球生菜", "球生菜", "lettuce"]),
        PantryFood("黄瓜", .vegetable, 15, 0.7, aliases: ["青瓜", "小黄瓜", "cucumber"]),
        PantryFood("大白菜", .vegetable, 16, 1.2, raw: .init(16, 1.2), aliases: ["白菜", "娃娃菜"]),
        PantryFood("小白菜", .vegetable, 12, 1.5, raw: .init(13, 1.5), aliases: ["青菜", "上海青", "小油菜", "油菜心", "菜心"]),
        PantryFood("菠菜", .vegetable, 23, 3, raw: .init(23, 2.9)),
        PantryFood("卷心菜", .vegetable, 23, 1.3, raw: .init(25, 1.3), aliases: ["包菜", "圆白菜", "甘蓝", "高丽菜"]),
        PantryFood("白花菜", .vegetable, 23, 1.8, raw: .init(25, 1.9), aliases: ["花椰菜", "白花椰菜", "花菜", "菜花"]),
        PantryFood("胡萝卜", .vegetable, 35, 0.8, raw: .init(41, 0.9), aliases: ["红萝卜", "carrot"]),
        PantryFood("西葫芦", .vegetable, 15, 1.1, raw: .init(17, 1.2), aliases: ["节瓜", "zucchini"]),
        PantryFood("芦笋", .vegetable, 22, 2.4, raw: .init(20, 2.2)),
        PantryFood("蘑菇", .vegetable, 28, 2.2, raw: .init(22, 3.1), aliases: ["口蘑", "白蘑菇", "鲜蘑菇"]),
        PantryFood("香菇", .vegetable, 56, 1.6, raw: .init(34, 2.2), aliases: ["鲜香菇"]),
        PantryFood("彩椒", .vegetable, 28, 1, raw: .init(31, 1), aliases: ["甜椒", "灯笼椒", "青椒"]),
        PantryFood("苹果", .fruit, 52, 0.3, aliases: ["apple"]),
        PantryFood("香蕉", .fruit, 89, 1.1, aliases: ["banana"]),
        PantryFood("橙子", .fruit, 47, 0.9, aliases: ["橙", "脐橙", "甜橙", "orange"]),
        PantryFood("橘子", .fruit, 53, 0.8, aliases: ["桔子", "柑橘", "橘"]),
        PantryFood("梨", .fruit, 57, 0.4, aliases: ["雪梨", "梨子"]),
        PantryFood("草莓", .fruit, 32, 0.7),
        PantryFood("蓝莓", .fruit, 57, 0.7),
        PantryFood("猕猴桃", .fruit, 61, 1.1, aliases: ["奇异果"]),
        PantryFood("葡萄", .fruit, 69, 0.7, aliases: ["提子"]),
        PantryFood("芒果", .fruit, 60, 0.8),
        PantryFood("西瓜", .fruit, 30, 0.6),
        PantryFood("无糖高蛋白酸奶", .yogurt, 73, 10, aliases: ["高蛋白酸奶", "无糖希腊酸奶", "无糖高蛋白希腊酸奶"]),
        PantryFood("无糖酸奶", .yogurt, 63, 4.5, aliases: ["无糖普通酸奶", "原味无糖酸奶"]),
        standardMilk,
        PantryFood("全脂牛奶", .milk, 61, 3.2, aliases: ["全脂纯牛奶"]),
        PantryFood("无糖豆浆", .milk, 38, 3.2, aliases: ["无糖豆奶", "原味无糖豆浆"]),
        PantryFood("原味坚果", .nuts, 600, 20, aliases: ["坚果", "无盐坚果"]),
        PantryFood("核桃仁", .nuts, 654, 15.2, aliases: ["核桃", "原味核桃", "原味核桃仁"]),
        PantryFood("杏仁", .nuts, 579, 21.2, aliases: ["巴旦木", "原味杏仁", "原味巴旦木"]),
        PantryFood("原味花生", .nuts, 567, 25.8, aliases: ["花生", "生花生", "花生米"]),
        RuofanShake.food,
        PantryFood("烹调油", .oil, 900, 0)
    ]

    private static let aliases = Dictionary(uniqueKeysWithValues: foods.flatMap { food in
        ([food.name] + food.aliases).map { (key($0), food) }
    })

    private struct SearchEntry {
        let food: PantryFood
        let names: [String]
        let pinyin: [String]
    }

    private static let searchIndex: [SearchEntry] = foods.filter { $0.group != .oil }.map { food in
        let additional = food.group == .shake ? ["代餐", "代餐粉", "代餐奶昔", "奶昔"] : []
        let terms = ([food.name] + food.aliases + additional).map(searchKey)
        let transliterations = terms.compactMap { term in
            guard !term.isEmpty, !term.utf8.allSatisfy({ $0 < 128 }),
                  let romanized = term.applyingTransform(.toLatin, reverse: false)
            else { return nil as String? }
            return searchKey(romanized)
        }
        return SearchEntry(food: food, names: terms, pinyin: transliterations)
    }

    private static let preparedPrefixes = ["水煮", "白煮", "清蒸", "焯水", "烤熟", "蒸熟", "煮熟", "煮", "蒸", "烤", "熟"]

    static func key(_ name: String) -> String {
        name.folding(options: [.caseInsensitive, .widthInsensitive], locale: Locale(identifier: "zh_CN"))
            .filter { !$0.isWhitespace }
    }

    static func food(named name: String) -> PantryFood? { aliases[name] ?? aliases[key(name)] }

    static func ingredients(in group: FoodGroup) -> [PantryFood] {
        foods.filter { $0.group == group }
    }

    static func search(_ input: String) -> [PantryFood] {
        let assessment = assess(input)
        if case .excluded = assessment { return [] }
        let query = searchKey(input)
        if query.isEmpty {
            let common = ["土豆", "鸡蛋", "鸡胸肉", "三文鱼", "红薯", "无糖酸奶", "无糖高蛋白酸奶", "西兰花"]
            return common.compactMap(food(named:)) + foods.filter { $0.group != .oil && !common.contains($0.name) }
        }

        let wordParts = input.split(whereSeparator: \.isWhitespace).map { searchKey(String($0)) }.filter { !$0.isEmpty }
        let usesPinyin = query.count >= 2 && query.utf8.allSatisfy { (97...122).contains($0) }
        let directMatch: PantryFood?
        if case .suitable(let food, _) = assessment { directMatch = food } else { directMatch = nil }
        let matches = searchIndex.enumerated().compactMap { index, entry -> (food: PantryFood, rank: Int, extra: Int, index: Int)? in
            if entry.food == directMatch { return (entry.food, 0, 0, index) }
            var best: (rank: Int, extra: Int)?
            for (names, baseRank) in [(entry.names, 1), (usesPinyin ? entry.pinyin : [], 5)] {
                for name in names {
                    let rank: Int
                    if name == query {
                        rank = baseRank
                    } else if name.hasPrefix(query) {
                        rank = baseRank + 1
                    } else if name.contains(query) {
                        rank = baseRank + 2
                    } else if wordParts.count > 1 && wordParts.allSatisfy(name.contains) {
                        rank = baseRank + 3
                    } else {
                        continue
                    }
                    let score = (rank, max(0, name.count - query.count))
                    if best.map({ score < $0 }) ?? true { best = score }
                }
            }
            return best.map { (entry.food, $0.rank, $0.extra, index) }
        }
        if !matches.isEmpty {
            return matches.sorted { ($0.rank, $0.extra, $0.index) < ($1.rank, $1.extra, $1.index) }.map(\.food)
        }
        // Only try a small keyboard slip when stronger matches returned nothing.
        guard query.count >= 3 else { return [] }
        return searchIndex.filter { entry in
            entry.names.contains { oneEditApart(left: query, right: $0) }
        }.map(\.food)
    }

    private static func searchKey(_ value: String) -> String {
        let plain = value.folding(options: [.caseInsensitive, .widthInsensitive, .diacriticInsensitive],
                                  locale: Locale(identifier: "zh_CN"))
        let simplified = plain.applyingTransform(StringTransform(rawValue: "Traditional-Simplified"), reverse: false) ?? plain
        return simplified.filter { $0.isLetter || $0.isNumber }
    }

    private static func oneEditApart(left: String, right: String) -> Bool {
        let a = Array(left)
        let b = Array(right)
        guard abs(a.count - b.count) <= 1 else { return false }
        var i = 0
        while i < min(a.count, b.count), a[i] == b[i] { i += 1 }
        if a.count == b.count {
            guard i < a.count else { return false }
            if a.dropFirst(i + 1).elementsEqual(b.dropFirst(i + 1)) { return true }
            return i + 1 < a.count && a[i] == b[i + 1] && a[i + 1] == b[i] &&
                a.dropFirst(i + 2).elementsEqual(b.dropFirst(i + 2))
        }
        return a.count > b.count
            ? a.dropFirst(i + 1).elementsEqual(b.dropFirst(i))
            : a.dropFirst(i).elementsEqual(b.dropFirst(i + 1))
    }

    static func assess(_ name: String) -> FoodAssessment {
        let input = key(name)
        if let reason = exclusion(for: input) { return .excluded(reason) }

        var qualified = input
        for prefix in ["剩下的", "剩余的", "剩下", "剩余", "剩的", "剩", "新鲜", "冷冻"] where qualified.hasPrefix(prefix) {
            qualified.removeFirst(prefix.count)
        }
        var weight: FoodWeight?
        for (suffix, basis) in [("(生重)", FoodWeight.raw), ("(熟重)", .prepared), ("(生)", .raw), ("(熟)", .prepared), ("生重", .raw), ("熟重", .prepared)] where qualified.hasSuffix(suffix) {
            qualified.removeLast(suffix.count)
            weight = basis
            break
        }
        if let food = aliases[qualified] {
            return .suitable(food, food.raw == nil ? .prepared : weight ?? .raw)
        }
        for prefix in preparedPrefixes where qualified.hasPrefix(prefix) {
            if let food = aliases[String(qualified.dropFirst(prefix.count))] {
                return .suitable(food, .prepared)
            }
        }
        if qualified.hasPrefix("生"), let food = aliases[String(qualified.dropFirst())], food.raw != nil {
            return .suitable(food, .raw)
        }
        return .unknown
    }

    private static let exclusionRules: [([String], String)] = {
        let rules: [([String], String)] = [
            (["油炸", "炸鸡", "炸鱼", "炸虾", "炸猪", "炸排", "炸串", "薯条", "薯片", "油条", "油饼", "锅包肉", "fried", "chips"], "油炸食品和高油点心已排除。"),
            (["奶茶", "含糖饮料", "甜饮料", "果汁", "可乐", "雪碧", "汽水", "水果茶", "果茶", "糖浆", "含糖豆浆", "甜豆浆", "甜酸奶", "含糖酸奶", "乳酸菌饮料", "milk tea", "soda", "juice"], "这些饮料或甜乳品不参与排餐。"),
            (["蛋糕", "曲奇", "饼干", "糖果", "巧克力", "冰淇淋", "冰激凌", "雪糕", "甜点", "甜甜圈", "甜面包", "布丁", "奶油", "炼乳", "月饼", "蛋挞", "蛋黄酥", "爆米花", "白砂糖", "蜂蜜", "cake", "cookies", "chocolate", "icecream"], "甜点、糖和甜味配料已排除。"),
            (["五花肉", "肥牛", "肥羊", "腊肉", "红烧肉", "扣肉", "培根", "腊肠", "香肠", "午餐肉", "火腿肠", "烤肠", "油浸", "bacon", "sausage"], "高脂或加工肉类已排除。"),
            (["披萨", "比萨", "汉堡", "泡面", "方便面", "炒饭", "炒面", "炒菜", "红油拌面", "pizza", "burger", "instantnoodles"], "这类成品和高油做法已排除。"),
            (["米饭", "剩饭", "白饭", "大米", "白米", "糙米", "饭团", "稀饭", "白粥", "rice"], "按原来的在家餐安排，米饭暂不排入。"),
            (["啤酒", "红酒", "白酒", "葡萄酒", "鸡尾酒", "酒精", "威士忌", "清酒", "beer", "wine"], "酒类已排除。"),
            (["烹调油", "橄榄油", "食用油", "猪油", "黄油", "花生油", "炸油", "沙拉酱", "蛋黄酱"], "用油和酱料按原菜单份量。")
        ]
        return rules.map { (terms, reason) in (terms.map(key), reason) }
    }()

    private static func exclusion(for name: String) -> String? {
        for (matches, reason) in exclusionRules where matches.contains(where: { name.contains($0) }) {
            return reason
        }
        return nil
    }
}
