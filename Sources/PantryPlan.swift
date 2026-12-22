import Foundation

struct PantryItem: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var grams: Int?
    var weight: FoodWeight
    var deferredStock: DeferredStock?

    struct DeferredStock: Codable, Equatable {
        let fromDay: String
        let grams: Int?
    }

    var assessment: FoodAssessment { FoodCatalog.assess(name) }

    var canBePlanned: Bool {
        if case .suitable = assessment { return grams != 0 }
        return false
    }

    var hasRuofanServing: Bool {
        guard case .suitable(let food, _) = assessment, food.group == .shake else { return false }
        return (grams ?? RuofanShake.grams) >= RuofanShake.grams
    }

    func deferral(on day: PlanDay) -> DeferredStock? {
        guard let deferredStock, let from = PlanDay(key: deferredStock.fromDay), day < from else { return nil }
        return deferredStock
    }

    func available(on day: PlanDay) -> Self? {
        guard let deferral = deferral(on: day) else { return self }
        guard let grams, let held = deferral.grams, grams > held else { return nil }
        var available = self
        available.grams = grams - held
        available.deferredStock = nil
        return available
    }

    func deferredLabel(on day: PlanDay) -> String? {
        guard let deferred = deferral(on: day), let from = PlanDay(key: deferred.fromDay) else { return nil }
        let start = from == day.addingDays(1) ? "明天" : from.dateTitle
        if let grams, let held = deferred.grams, held < grams {
            return "\(held) 克从\(start)起排"
        }
        return "\(start)起排"
    }

    var amountText: String {
        guard let grams else { return "未称重" }
        if grams == 0 { return "已用完" }
        if case .suitable(let food, _) = assessment {
            if food.group == .shake { return "\(grams) 克 · 干粉" }
            if food.raw != nil {
                let measure = food.name == "荞麦面" && weight == .raw ? "干重" : weight.title
                return "\(grams) 克 · \(measure)"
            }
        }
        return "\(grams) 克"
    }

    var matchingKey: String {
        let normalizedName: String
        if case .suitable(let food, _) = assessment {
            normalizedName = food.name
        } else {
            normalizedName = FoodCatalog.key(name)
        }
        return "\(normalizedName)/\(weight.rawValue)"
    }
}

struct PantryMenu {
    let meals: DailyMeals
    let confirmed: Set<MealSlot>
    var customized: Set<MealSlot> = []
    var recordedSnackBudget: SnackBudget?

    var usesStock: Bool {
        MealSlot.allCases.contains { meals[$0].usesStock }
    }
}

struct PantryState: Codable {
    var items: [PantryItem] = []
    private(set) var records: [MealRecord] = []
    private(set) var markedUsedDay: String?
    private(set) var lateSnacks: [String: LateSnack]?
    private(set) var lateSnackDeductions: [String: [Deduction]]?
    private(set) var mealOverrides: [String: [MealSlot: Meal]]?

    struct MealRecord: Codable {
        let day: String
        let slot: MealSlot
        let meal: Meal
        let deductions: [Deduction]
        let snackBudget: SnackBudget?

        var location: MealLocation {
            meal.foods.allSatisfy { $0.grams != nil } ? .home : .out
        }
    }

    struct Deduction: Codable {
        let item: PantryItem
        let grams: Int
    }

    func newStockStartsTomorrow(on day: PlanDay) -> Bool {
        let key = day.key
        return markedUsedDay == key || lateSnacks?[key]?.usesStock == true
            || records.contains { $0.day == key && $0.meal.usesStock }
    }

    func lateSnack(on day: PlanDay) -> LateSnack? { lateSnacks?[day.key] }

    func availableItems(on day: PlanDay) -> [PantryItem] {
        let used = consumedStockIDs(on: day)
        return items.compactMap { $0.available(on: day) }.filter { $0.grams != nil || !used.contains($0.id) }
    }

    private func consumedStockIDs(on day: PlanDay) -> Set<UUID> {
        let key = day.key
        let mealFoods = records.filter { $0.day == key }.flatMap(\.meal.foods)
        let snackFoods = lateSnack(on: day)?.foods ?? []
        return Set((mealFoods + snackFoods).compactMap(\.pantryID))
    }

    @discardableResult
    mutating func recordLateSnack(_ snack: LateSnack, on day: PlanDay) -> Bool {
        let key = day.key
        guard !snack.foods.isEmpty, lateSnack(on: day) == nil,
              records.filter({ $0.day == key }).count == MealSlot.allCases.count,
              let use = deducting(snack.foods, on: day) else { return false }
        items = use.items
        var snacks = lateSnacks ?? [:]
        snacks[day.key] = snack
        lateSnacks = snacks
        if !use.deductions.isEmpty {
            var deductions = lateSnackDeductions ?? [:]
            deductions[day.key] = use.deductions
            lateSnackDeductions = deductions
        }
        return true
    }

    mutating func undoLateSnack(on day: PlanDay) -> Bool {
        guard lateSnacks?.removeValue(forKey: day.key) != nil else { return false }
        if let deductions = lateSnackDeductions?.removeValue(forKey: day.key) { restore(deductions) }
        return true
    }

    @discardableResult
    mutating func saveItem(name: String, grams: Int?, weight: FoodWeight, editing id: UUID?,
                           on today: PlanDay) -> Bool {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, grams.map({ $0 >= 0 }) ?? true else { return false }
        var entry = PantryItem(id: id ?? UUID(), name: name, grams: grams, weight: weight)
        let duplicate = items.firstIndex { $0.id != id && $0.matchingKey == entry.matchingKey }
        let edited = items.firstIndex { $0.id == id }
        // An edit replaces the remaining total. An addition records a new quantity.
        // Unknown weights cannot be summed, and renaming must not erase another row.
        if id != nil && (edited == nil || duplicate != nil) { return false }
        let target = edited ?? duplicate
        if let target {
            let previous = items[target]
            if id == nil, previous.grams != 0 {
                guard let existing = previous.grams, let grams, grams > 0 else { return false }
                let sum = existing.addingReportingOverflow(grams)
                guard !sum.overflow else { return false }
                entry.grams = sum.partialValue
            }
            let sameFood = previous.matchingKey == entry.matchingKey
            entry.id = previous.id
            if entry.canBePlanned {
                entry.deferredStock = newDeferral(for: entry, previous: sameFood ? previous : nil,
                                                  isAddition: id == nil, today: today)
            } else if grams == 0, sameFood, previous.canBePlanned {
                markedUsedDay = today.key
            }
            items[target] = entry
        } else {
            if entry.canBePlanned {
                entry.deferredStock = newDeferral(for: entry, previous: nil, isAddition: true, today: today)
            }
            items.append(entry)
        }
        return true
    }

    private func newDeferral(for entry: PantryItem, previous: PantryItem?, isAddition: Bool,
                             today: PlanDay) -> PantryItem.DeferredStock? {
        let pending = previous?.deferral(on: today)
        let defersNewStock = newStockStartsTomorrow(on: today)
        guard pending != nil || defersNewStock else { return nil }
        if let pending, pending.grams == nil { return pending }

        let start = pending?.fromDay ?? today.addingDays(1).key
        let fromUnweighed = previous.map { item in
            item.grams == nil && (isAddition || consumedStockIDs(on: today).contains(item.id))
        } ?? true

        if let grams = entry.grams, let previousGrams = previous?.grams {
            // A quantity edit is the new total. Keep the previous eligible amount at most.
            let increase = max(0, grams - previousGrams)
            let held = min(grams, (pending?.grams ?? 0) + increase)
            return held > 0 ? PantryItem.DeferredStock(fromDay: start, grams: held) : nil
        }
        if pending != nil || (defersNewStock && (fromUnweighed || previous?.grams == 0 || isAddition)) {
            return PantryItem.DeferredStock(fromDay: start, grams: entry.grams)
        }
        return nil
    }

    @discardableResult
    mutating func markUsedUp(_ id: UUID, on today: PlanDay) -> Bool {
        guard let index = items.firstIndex(where: { $0.id == id && $0.canBePlanned }) else { return false }
        items[index].grams = 0
        items[index].deferredStock = nil
        markedUsedDay = today.key
        return true
    }

    @discardableResult
    mutating func setDeferred(_ deferred: Bool, for id: UUID, on today: PlanDay) -> Bool {
        guard let index = items.firstIndex(where: { $0.id == id && $0.canBePlanned }) else { return false }
        // A manual hold covers the entire item, including portions restored by undo.
        items[index].deferredStock = deferred
            ? PantryItem.DeferredStock(fromDay: today.addingDays(1).key, grams: nil)
            : nil
        return true
    }

    func resolvedLocations(on day: PlanDay, scheduled: MealLocations) -> MealLocations {
        let key = day.key
        var result = scheduled
        for record in records where record.day == key { result[record.slot] = record.location }
        return result
    }

    func menu(for defaults: DailyMeals, on day: PlanDay, today: PlanDay, locations: MealLocations,
              reservingMilk: Int = 0, ruofanChoice: Bool? = nil, ruofanMeals: DailyMeals? = nil,
              targets: MealTargets? = nil) -> PantryMenu {
        let key = day.key
        let served = records.filter { $0.day == key }
        let confirmed = Dictionary(uniqueKeysWithValues: served.map { ($0.slot, $0.meal) })
        let budget = confirmed.count == MealSlot.allCases.count ? served.last?.snackBudget : nil
        if locations.allOut {
            return PantryMenu(meals: DailyMeals(first: confirmed[.first] ?? defaults.first,
                                               second: confirmed[.second] ?? defaults.second),
                              confirmed: Set(confirmed.keys), recordedSnackBudget: budget)
        }
        let remaining = day < today ? [] : availableItems(on: day)
        let customized = (mealOverrides?[key] ?? [:]).filter { confirmed[$0.key] == nil && locations[$0.key] == .home }
        let usesRuofan = locations[.first] == .home && (confirmed[.first]?.usesRuofan ?? customized[.first]?.usesRuofan
            ?? ruofanChoice ?? remaining.contains(where: \.hasRuofanServing))
        let planned = usesRuofan ? (ruofanMeals ?? defaults.usingRuofan()) : defaults

        var fixedMeals = confirmed
        for slot in MealSlot.allCases where locations[slot] == .out && fixedMeals[slot] == nil {
            fixedMeals[slot] = planned[slot]
        }
        return PantryMenu(meals: PantryPlanner.meals(planned, remaining: remaining, fixedMeals: fixedMeals,
                                                     reservingMilk: reservingMilk, customized: customized, targets: targets),
                              confirmed: Set(confirmed.keys), customized: Set(customized.keys), recordedSnackBudget: budget)
    }

    mutating func customize(_ meal: Meal?, slot: MealSlot, on day: PlanDay) -> Bool {
        let key = day.key
        guard !records.contains(where: { $0.day == key && $0.slot == slot }) else { return false }
        var overrides = mealOverrides ?? [:]
        var edited = overrides[day.key] ?? [:]
        if let meal {
            guard !meal.foods.isEmpty, deducting(meal.foods, on: day) != nil else { return false }
            edited[slot] = meal
        } else {
            edited.removeValue(forKey: slot)
        }
        overrides[day.key] = edited.isEmpty ? nil : edited
        mealOverrides = overrides.isEmpty ? nil : overrides
        return true
    }

    @discardableResult
    mutating func confirm(_ meal: Meal, slot: MealSlot, day: PlanDay, snackBudget: SnackBudget? = nil) -> Bool {
        let key = day.key
        guard !meal.foods.isEmpty,
              !records.contains(where: { $0.day == key && $0.slot == slot }),
              let use = deducting(meal.foods, on: day) else { return false }
        items = use.items
        records.append(MealRecord(day: key, slot: slot, meal: meal, deductions: use.deductions, snackBudget: snackBudget))
        return true
    }

    private func deducting(_ foods: [FoodPortion], on day: PlanDay) -> (items: [PantryItem], deductions: [Deduction])? {
        var updated = items
        var deductions: [Deduction] = []
        var usedUnweighed = consumedStockIDs(on: day)

        for portion in foods {
            guard let id = portion.pantryID else { continue }
            guard let grams = portion.grams, grams > 0,
                  let index = updated.firstIndex(where: { $0.id == id }),
                  case .suitable(let food, _) = updated[index].assessment,
                  food.name == portion.name, updated[index].weight == portion.weight
            else { return nil }

            let item = updated[index]
            guard let eligible = item.available(on: day) else { return nil }
            if let total = item.grams, let available = eligible.grams {
                guard available >= grams else { return nil }
                deductions.append(Deduction(item: item, grams: grams))
                updated[index].grams = total - grams
            } else if !usedUnweighed.insert(id).inserted {
                return nil
            }
        }

        return (updated, deductions)
    }

    mutating func undo(slot: MealSlot, day: PlanDay) -> Bool {
        let key = day.key
        guard let index = records.firstIndex(where: { $0.day == key && $0.slot == slot }) else { return false }
        let record = records.remove(at: index)
        restore(record.deductions)
        return true
    }

    private mutating func restore(_ deductions: [Deduction]) {
        for deduction in deductions {
            if let match = items.firstIndex(where: { $0.matchingKey == deduction.item.matchingKey }) {
                if let available = items[match].grams {
                    let sum = available.addingReportingOverflow(deduction.grams)
                    items[match].grams = sum.overflow ? Int.max : sum.partialValue
                }
            } else {
                var restored = deduction.item
                if items.contains(where: { $0.id == restored.id }) { restored.id = UUID() }
                restored.grams = deduction.grams
                restored.deferredStock = nil
                items.append(restored)
            }
        }
    }
}

private extension PantryFood {
    var stockIncrement: Int {
        if name == FoodCatalog.wholeWheatToast.name { return FoodCatalog.toastPortionGrams }
        if group == .egg { return 50 }
        if group == .shake { return RuofanShake.grams }
        return 1
    }
}

enum PantryPlanner {
    static let energyTolerance: Double = 25
    static let proteinReference: Double = 110
    private typealias Exchange = (stockGrams: Int, originalGrams: Int, energy: Double, protein: Double)

    private struct Stock {
        let item: PantryItem
        let food: PantryFood
        var available: Int?
        var usedUnweighed = false

        var limit: Int { usedUnweighed ? 0 : min(available ?? food.dailyStockLimit, food.dailyStockLimit) }

        mutating func use(_ grams: Int) {
            if let available { self.available = available - grams } else { usedUnweighed = true }
        }
    }

    private struct PortionSlot {
        let meal: MealSlot
        let original: FoodPortion
        let food: PantryFood
        let reservedMilk: Int
        var grams: Int
        var replacements: [FoodPortion] = []

        var foods: [FoodPortion] {
            if grams <= 0 { return replacements }
            return replacements + [FoodPortion(original.name, grams: grams, weight: original.weight)]
        }

        func replaceableGrams(with candidate: PantryFood) -> Int {
            guard reservedMilk > 0, !candidate.isDairyMilk else { return grams }
            let allocated = replacements.reduce(0) { total, portion in
                FoodCatalog.food(named: portion.name)?.isDairyMilk == true ? total + (portion.grams ?? 0) : total
            }
            return max(0, grams - max(0, reservedMilk - allocated))
        }
    }

    static func meals(_ defaults: DailyMeals, remaining: [PantryItem], fixedMeals: [MealSlot: Meal] = [:],
                      reservingMilk: Int = 0, customized: [MealSlot: Meal] = [:],
                      targets: MealTargets? = nil) -> DailyMeals {
        var stock = remaining.compactMap { item -> Stock? in
            guard case .suitable(let food, _) = item.assessment, item.grams != 0 else { return nil }
            let entry = Stock(item: item, food: food, available: item.grams)
            guard food.group != .shake || entry.limit == RuofanShake.grams else { return nil }
            return entry
        }
        var fixed = fixedMeals
        var usedByFood: [String: Int] = [:]
        for portion in fixedMeals.values.flatMap(\.foods) where portion.pantryID != nil {
            usedByFood[portion.name, default: 0] += portion.grams ?? 0
        }
        for slot in MealSlot.allCases where fixed[slot] == nil {
            guard let meal = customized[slot] else { continue }
            let portions = meal.foods.flatMap { portion -> [FoodPortion] in
                guard let grams = portion.grams else { return [portion] }
                let regular = FoodPortion(portion.name, grams: grams, weight: portion.weight)
                func matches(_ candidate: Stock) -> Bool {
                    candidate.food.name == portion.name && candidate.item.weight == portion.weight && candidate.limit > 0
                }
                let preferred = portion.pantryID.flatMap { id in stock.firstIndex { $0.item.id == id && matches($0) } }
                guard let index = preferred ?? stock.firstIndex(where: matches) else { return [regular] }
                let candidate = stock[index]
                let limit = min(grams, candidate.limit, candidate.food.dailyStockLimit - usedByFood[portion.name, default: 0])
                let used = limit == grams ? grams : limit - limit % candidate.food.stockIncrement
                guard used > 0 else { return [regular] }
                stock[index].use(used)
                usedByFood[portion.name, default: 0] += used
                let stocked = FoodPortion(portion.name, grams: used, weight: portion.weight, pantryID: candidate.item.id)
                if used == grams { return [stocked] }
                return [stocked, FoodPortion(portion.name, grams: grams - used, weight: portion.weight)]
            }
            fixed[slot] = Meal(title: meal.title, foods: merging(portions))
        }
        let first = fixed[.first] ?? defaults.first
        let second = fixed[.second] ?? defaults.second
        guard !stock.isEmpty else { return DailyMeals(first: first, second: second) }

        var slots = MealSlot.allCases.filter { fixed[$0] == nil }.flatMap { meal in
            defaults[meal].foods.compactMap { portion -> PortionSlot? in
                guard let food = FoodCatalog.food(named: portion.name), let grams = portion.grams else { return nil }
                return PortionSlot(meal: meal, original: portion, food: food,
                                   reservedMilk: food.isDairyMilk ? min(grams, reservingMilk) : 0, grams: grams)
            }
        }

        var totals = nutrition(of: first.foods + second.foods)
        let referenceEnergy = customized.isEmpty ? totals.energy : nutrition(of: defaults.first.foods + defaults.second.foods).energy
        let energyLimit = max(totals.energy, referenceEnergy + energyTolerance)
        let proteinFloor = min(targets.map { Double($0.proteinGrams) } ?? proteinReference, totals.protein)
        let minimumEnergy = targets.map { target in
            // With an unweighed dining-out meal, compare substitutions to the weighed home portion.
            let mixed = fixedMeals.values.contains { $0.measuredNutrition == nil }
            let targetEnergy = mixed ? referenceEnergy : Double(target.calories)
            return min(totals.energy, targetEnergy - 2 * energyTolerance)
        } ?? -.infinity

        // Reserve matching ingredients for their original dishes before offering alternatives.
        for exactMatch in [true, false] {
            for slotIndex in slots.indices where slots[slotIndex].grams > 0 {
                for stockIndex in stock.indices where stock[stockIndex].limit > 0 {
                    if slots[slotIndex].grams == 0 || slots[slotIndex].replacements.count == 2 { break }
                    let slot = slots[slotIndex]
                    let candidate = stock[stockIndex]
                    let dailyRemaining = candidate.food.dailyStockLimit - usedByFood[candidate.food.name, default: 0]
                    guard slot.food.group == candidate.food.group,
                          (slot.food.name == candidate.food.name) == exactMatch,
                          candidate.food.name != FoodCatalog.wholeWheatToast.name || slot.meal == .first,
                          let exchange = substitution(in: slot, with: candidate,
                                                      stockLimit: min(candidate.limit, dailyRemaining),
                                                      energyRoom: energyLimit - totals.energy,
                                                      minimumEnergyChange: minimumEnergy - totals.energy,
                                                      proteinRoom: totals.protein - proteinFloor)
                    else { continue }

                    totals = FoodNutrition(totals.energy + exchange.energy, totals.protein + exchange.protein)
                    slots[slotIndex].grams -= exchange.originalGrams
                    slots[slotIndex].replacements.append(FoodPortion(candidate.food.name, grams: exchange.stockGrams,
                                                                    weight: candidate.item.weight, pantryID: candidate.item.id))
                    stock[stockIndex].use(exchange.stockGrams)
                    usedByFood[candidate.food.name, default: 0] += exchange.stockGrams
                }
            }
        }

        return DailyMeals(first: fixed[.first] ?? makeMeal(defaults.first, slots: slots.filter { $0.meal == .first }),
                          second: fixed[.second] ?? makeMeal(defaults.second, slots: slots.filter { $0.meal == .second }))
    }

    static func nutrition(of foods: [FoodPortion]) -> FoodNutrition {
        var calories: Double = 0
        var protein: Double = 0
        for portion in foods {
            guard let grams = portion.grams, let info = FoodCatalog.food(named: portion.name) else { continue }
            let macro = info.nutrition(for: portion.weight)
            calories += macro.energy * Double(grams) / 100
            protein += macro.protein * Double(grams) / 100
        }
        return FoodNutrition(calories, protein)
    }

    private static func substitution(in slot: PortionSlot, with stock: Stock, stockLimit: Int,
                                     energyRoom: Double, minimumEnergyChange: Double, proteinRoom: Double) -> Exchange? {
        guard stockLimit > 0 else { return nil }
        let original = slot.food.nutrition(for: slot.original.weight)
        let replacement = stock.food.nutrition(for: stock.item.weight)
        let measuresByWeight = slot.food.group == .vegetable || (slot.reservedMilk > 0 && stock.food.isDairyMilk)
        let ratio = measuresByWeight ? 1 : original.energy / replacement.energy
        let replaceable = slot.replaceableGrams(with: stock.food)
        let portionSize = slot.food.stockIncrement

        func acceptable(stock grams: Int, original reduced: Int) -> Exchange? {
            let energy = (Double(grams) * replacement.energy - Double(reduced) * original.energy) / 100
            let protein = (Double(grams) * replacement.protein - Double(reduced) * original.protein) / 100
            guard energy <= energyRoom + 0.001, energy >= minimumEnergyChange - 0.001,
                  protein >= -proteinRoom - 0.001 else { return nil }
            return (grams, reduced, energy, protein)
        }

        if portionSize > 1 {
            let completePortions = replaceable / portionSize
            for count in stride(from: completePortions, through: 1, by: -1) {
                let reduced = count * portionSize
                let grams = Int((Double(reduced) * ratio).rounded())
                if grams > 0, grams <= stockLimit, let exchange = acceptable(stock: grams, original: reduced) {
                    return exchange
                }
            }
            return nil
        }

        var amount = min(Double(replaceable), Double(stockLimit) / ratio)
        let extraEnergy = ratio * replacement.energy - original.energy
        let proteinLoss = original.protein - ratio * replacement.protein
        if extraEnergy > 0.01 { amount = min(amount, max(0, energyRoom) * 100 / extraEnergy) }
        if proteinLoss > 0.01 { amount = min(amount, max(0, proteinRoom) * 100 / proteinLoss) }

        let maxGrams = min(stockLimit, Int((amount * ratio + 0.0001).rounded(.down)))
        guard maxGrams > 0 else { return nil }
        let step = stock.food.stockIncrement
        let rounded = step > 1 ? maxGrams - maxGrams % step
            : (maxGrams == stock.available || maxGrams < 5 ? maxGrams : maxGrams - maxGrams % 5)
        let minimum = step > 1 ? step : max(1, rounded - 4)

        // Rounding the original serving to whole grams can change the estimates slightly.
        for grams in stride(from: rounded, through: minimum, by: -step) {
            let equivalent = Int((Double(grams) / ratio).rounded())
            guard equivalent > 0 else { continue }
            let reduced = min(replaceable, slot.grams - equivalent <= 5 && amount >= Double(slot.grams) ? slot.grams : equivalent)
            if let exchange = acceptable(stock: grams, original: reduced) { return exchange }
        }
        return nil
    }

    static func merging(_ portions: [FoodPortion]) -> [FoodPortion] {
        var result: [FoodPortion] = []
        for portion in portions {
            if let index = result.firstIndex(where: { $0.id == portion.id }),
               let first = result[index].grams, let second = portion.grams {
                result[index] = FoodPortion(portion.name, grams: first + second,
                                             weight: portion.weight, pantryID: portion.pantryID)
            } else {
                result.append(portion)
            }
        }
        return result
    }

    private static func makeMeal(_ original: Meal, slots: [PortionSlot]) -> Meal {
        guard slots.contains(where: { !$0.replacements.isEmpty }) else { return original }
        let portions = merging(slots.flatMap(\.foods))
        let changedMain = slots.contains { slot in
            [.protein, .starch].contains(slot.food.group) && slot.replacements.contains { $0.name != slot.original.name }
        }
        if changedMain && !original.usesRuofan {
            let names = slots.filter { [.protein, .egg, .starch].contains($0.food.group) }
                .prefix(2).map { $0.foods.first?.name ?? $0.original.name }
            if !names.isEmpty { return Meal(title: names.joined(separator: "配"), foods: portions) }
        }
        return Meal(title: original.title, foods: portions)
    }
}
