import Foundation

struct PlannerFailure: Error {
    let message: String
    init(_ message: String) { self.message = message }
}

func validatedDay(_ key: String) throws -> PlanDay {
    guard key.utf8.count == 10, key.utf8.allSatisfy({ $0 == 45 || (48...57).contains($0) }),
          let value = PlanDay(key: key), (1900...2200).contains(value.year), key == value.key else {
        throw PlannerFailure("日期无效，请重新选择。")
    }
    return value
}

struct MobileAction: Decodable {
    let type: String
    let slot: MealSlot?
    let location: MealLocation?
    let name, replacement, id: String?
    let enabled: Bool?
    let through: String?
    let choice: String?
    let milk: Int?
    let makeUsual: Bool?
    let rain: Bool?
    let temperature: Double?
    let grams: Int?
    let weight: FoodWeight?
    let profile: NutritionProfile?

    // Actions carry intent only. The server always recomputes meals, alternatives,
    // snack budgets and inventory use against the current revision.
    func apply(to document: SyncDocument, day: PlanDay, today: PlanDay) throws -> SyncDocument {
        var result = document
        let invalid = PlannerFailure("请检查提交的内容。")
        let stale = PlannerFailure("记录已变化，请刷新后再操作。")
        let global = ["saveItem", "used", "removeItem", "defer", "profile", "clearProfile"].contains(type)
        guard global || day >= today else { throw PlannerFailure("历史餐单只供查看。") }
        if ["confirm", "undo", "swap", "restore", "snack", "undoSnack"].contains(type), day != today {
            throw PlannerFailure("请切回今天后操作。")
        }
        switch type {
        case "away", "sick":
            guard let enabled else { throw invalid }
            let last = try through.map(validatedDay) ?? day
            guard day <= last && last <= day.addingDays(365) else {
                throw PlannerFailure("结束日期不能早于开始日期，最多一次标记 366 天。")
            }
            var days = Set(type == "away" ? document.awayDays : document.sickDays)
            var current = day
            while current <= last {
                if days.contains(current.key) != enabled {
                    if enabled { days.insert(current.key) } else { days.remove(current.key) }
                    if type == "away" { result.mealLocations[current.key] = nil }
                }
                current = current.addingDays(1)
            }
            if type == "away" { result.awayDays = days.sorted() }
            else { result.sickDays = days.sorted() }
        case "weather":
            guard let rain, temperature.map({ (-100...80).contains($0) }) ?? true else { throw invalid }
            var days = Set(document.indoorDays)
            if rain { days.insert(day.key) } else { days.remove(day.key) }
            result.indoorDays = days.sorted()
            result.temperatures[day.key] = temperature
        case "saveItem":
            guard let rawName = name else { throw invalid }
            let trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, trimmed.utf8.count <= 240,
                  trimmed.rangeOfCharacter(from: .controlCharacters) == nil,
                  grams.map({ (0...1_000_000).contains($0) }) ?? true else {
                throw PlannerFailure("请检查食材名称和克数。")
            }
            let editing = id.flatMap(UUID.init(uuidString:))
            guard id == nil || editing != nil else { throw invalid }
            let assessment = FoodCatalog.assess(trimmed)
            let basis: FoodWeight
            if case .suitable(let food, let suggested) = assessment, food.raw != nil {
                basis = weight ?? suggested
            } else {
                if assessment == .unknown && !FoodCatalog.search(trimmed).isEmpty {
                    throw PlannerFailure("请选择列表中的具体食材，避免误排。")
                }
                basis = .prepared
            }
            guard result.pantry.saveItem(name: trimmed, grams: grams, weight: basis, editing: editing, on: today) else {
                throw PlannerFailure("请检查是否已有相同食材。未称重的库存可直接编辑剩余总量。")
            }
        case "used", "defer", "removeItem":
            guard let id = id.flatMap(UUID.init(uuidString:)),
                  let index = document.pantry.items.firstIndex(where: { $0.id == id }) else { throw stale }
            if type == "used" {
                guard result.pantry.markUsedUp(id, on: today) else { throw stale }
            } else if type == "defer" {
                guard let enabled, result.pantry.setDeferred(enabled, for: id, on: today) else { throw stale }
            } else {
                result.pantry.items.remove(at: index)
            }
        case "profile":
            guard let profile else { throw invalid }
            _ = try PersonalMealPlan(profile: profile)
            result.profile = profile
        case "clearProfile":
            result.profile = nil
        case "coffee":
            if choice == "usual" {
                guard let usual = document.coffee.usual else { throw PlannerFailure("还没有设置每日默认咖啡。") }
                let hasMeal = document.pantry.records.contains { $0.day == day.key }
                result.coffee.byDate[day.key] = hasMeal ? usual : nil
            } else {
                guard let choice = choice.flatMap(CoffeeChoice.init(rawValue:)) else { throw invalid }
                result.coffee.choose(choice, on: day, today: today)
                if choice == .latte, let milk {
                    guard CoffeeServing.milkRange.contains(milk) else { throw PlannerFailure("牛奶用量应在 25 到 600 克之间。") }
                    result.coffee.changeMilk(to: milk, on: day, today: today)
                }
                if makeUsual == true { result.coffee.usual = result.coffee.byDate[day.key] }
            }
        case "location":
            guard let slot, let location else { throw invalid }
            guard !document.pantry.records.contains(where: { $0.day == day.key && $0.slot == slot }) else {
                throw PlannerFailure("请先撤销这餐的用餐记录。")
            }
            let baseline = MealLocations(isAway: document.awayDays.contains(day.key))
            var value = document.mealLocations[day.key] ?? baseline
            value[slot] = location
            result.mealLocations[day.key] = value == baseline ? nil : value
        case "undo":
            guard let slot, result.pantry.undo(slot: slot, day: day) else { throw stale }
        case "undoSnack":
            guard result.pantry.undoLateSnack(on: day) else { throw stale }
        case "ruofan", "confirm", "restore", "swap", "snack":
            let details = try PlannedDay(document: document, day: day, today: today).details
            switch type {
            case "ruofan":
                guard let enabled, details.locations[.first] == .home,
                      !details.menu.confirmed.contains(.first) else { throw stale }
                if details.menu.customized.contains(.first) {
                    guard result.pantry.customize(nil, slot: .first, on: day) else { throw stale }
                }
                result.ruofanByDate[day.key] = enabled
            case "confirm":
                guard let slot else { throw invalid }
                let budget = details.menu.confirmed.count == 1 ? details.snackBudget : nil
                guard result.pantry.confirm(details.menu.meals[slot], slot: slot, day: day, snackBudget: budget) else {
                    throw stale
                }
                if result.coffee.byDate[day.key] == nil { result.coffee.byDate[day.key] = result.coffee.usual }
            case "restore":
                guard let slot, details.menu.customized.contains(slot),
                      result.pantry.customize(nil, slot: slot, on: day) else { throw stale }
            case "swap":
                guard let slot, let name, let replacement else { throw invalid }
                let candidates = MealAlternatives.options(for: name, in: slot, details: details, pantry: document.pantry)
                guard let selected = candidates.choices.first(where: { $0.portion.name == replacement }),
                      result.pantry.customize(selected.meal, slot: slot, on: day) else { throw stale }
            case "snack":
                guard let id, let snack = details.lateSnack?.choices.first(where: { $0.id == id }),
                      result.pantry.recordLateSnack(snack, on: day) else { throw stale }
            default:
                throw invalid
            }
        default:
            throw invalid
        }
        return result
    }
}
