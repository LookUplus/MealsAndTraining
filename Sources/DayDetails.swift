import Foundation

struct DayDetails {
    private static let inventoryForecastDays = 14
    private let beyondInventoryForecast: Bool
    let plan: DayPlan
    let today: PlanDay
    let menu: PantryMenu
    let coffee: CoffeePlan
    let mealTargets: MealTargets?
    let referenceMeals: DailyMeals
    let proteinGoal: Double
    let newStockStartsTomorrow: Bool
    let deferredStockCount: Int
    let lateSnack: LateSnackPlan?
    let snackBudget: SnackBudget

    init(plan: DayPlan, today: PlanDay, pantry: PantryState, coffee preferences: CoffeePreferences,
         awayDays: Set<PlanDay> = [], ruofanByDate: [String: Bool] = [:], personalMeals: PersonalMealPlan? = nil) {
        self.plan = plan
        self.today = today
        let serving = preferences.serving(on: plan.day, today: today)
        let personal = plan.day >= today ? personalMeals : nil
        let homeOptions = personal?.menus(on: plan.day)
        let mealTargets = plan.isAway ? nil : personal?.targets
        let proteinGoal = mealTargets.map { Double($0.proteinGrams) } ?? PantryPlanner.proteinReference
        self.proteinGoal = proteinGoal
        var projected = pantry
        if plan.day > today.addingDays(Self.inventoryForecastDays) {
            beyondInventoryForecast = !plan.isAway && pantry.items.contains(where: \.canBePlanned)
            projected.items.removeAll()
        } else {
            beyondInventoryForecast = false
            if !plan.isAway && plan.day > today {
                projected = Self.projectedPantry(pantry, before: plan.day, from: today, awayDays: awayDays,
                                                 coffee: preferences, ruofanByDate: ruofanByDate, personalMeals: personal)
            }
        }
        let defaults = plan.isAway ? plan.meals : (homeOptions?.regular ?? plan.meals)
        let menu = projected.menu(for: defaults, on: plan.day, today: today, isAway: plan.isAway,
                                  reservingMilk: serving?.requiredMilk ?? 0, ruofanChoice: ruofanByDate[plan.day.key],
                                  ruofanMeals: homeOptions?.ruofan, targets: mealTargets)
        self.menu = menu
        let recordedMilk = menu.confirmed.contains { slot in
            menu.meals[slot].foods.contains { food in
                food.grams != nil && FoodCatalog.food(named: food.name)?.isDairyMilk == true
            }
        }
        coffee = CoffeePlan(serving: serving, meals: menu.meals, isAway: plan.isAway && !recordedMilk)
        let reference = homeOptions?.regular ?? (plan.isAway ? DailyMeals.atHome(on: plan.day) : plan.meals)
        let referenceMeals = menu.meals.first.usesRuofan ? (homeOptions?.ruofan ?? reference.usingRuofan()) : reference
        self.referenceMeals = referenceMeals
        let snackBudget = menu.recordedSnackBudget ?? SnackBudget(reference: referenceMeals, targets: mealTargets)
        self.snackBudget = snackBudget
        self.mealTargets = snackBudget.targets
        let snackInventory = !plan.isAway && plan.day == today ? pantry.availableItems(on: plan.day) : []
        lateSnack = plan.day <= today ? LateSnackPlan(menu: menu, budget: snackBudget, coffee: coffee,
                                                      recorded: pantry.lateSnack(on: plan.day), inventory: snackInventory,
                                                      isPast: plan.day < today) : nil
        newStockStartsTomorrow = pantry.newStockStartsTomorrow(on: today)
        deferredStockCount = pantry.items.filter { $0.deferral(on: today) != nil }.count
    }

    private static func projectedPantry(_ pantry: PantryState, before day: PlanDay, from today: PlanDay,
                                        awayDays: Set<PlanDay>, coffee: CoffeePreferences,
                                        ruofanByDate: [String: Bool], personalMeals: PersonalMealPlan?) -> PantryState {
        var projected = pantry
        var date = today
        while date < day && projected.items.contains(where: { ($0.grams ?? 0) > 0 }) {
            if !awayDays.contains(date) {
                let serving = coffee.serving(on: date, today: today)
                let options = personalMeals?.menus(on: date)
                let menu = projected.menu(for: options?.regular ?? .atHome(on: date), on: date, today: today, isAway: false,
                                          reservingMilk: serving?.requiredMilk ?? 0, ruofanChoice: ruofanByDate[date.key],
                                          ruofanMeals: options?.ruofan, targets: personalMeals?.targets)
                for slot in MealSlot.allCases where !menu.confirmed.contains(slot) && menu.meals[slot].usesStock {
                    projected.confirm(menu.meals[slot], slot: slot, day: date)
                }
            }
            date = date.addingDays(1)
        }
        return projected
    }

    var stockNote: String? {
        guard plan.day == today else { return nil }
        if deferredStockCount > 0 { return "\(deferredStockCount) 项库存从明天起排" }
        if newStockStartsTomorrow { return "今天已记录库存用量，新增食材从明天起排。" }
        return nil
    }

    var mealEstimate: FoodNutrition? {
        guard let first = menu.meals.first.measuredNutrition,
              let second = menu.meals.second.measuredNutrition else { return nil }
        return FoodNutrition(first.energy + second.energy, first.protein + second.protein)
    }

    var measurementGuide: String {
        if plan.isAway { return "外食可以用餐盘估份量。蔬菜约半盘，鱼肉蛋豆和主食各约四分之一。" }
        var guide = "肉、鱼、土豆和西兰花默认称熟重，另有标注时按标注称。鸡蛋去壳，燕麦称干重。"
        if beyondInventoryForecast { guide += " 库存预估覆盖未来 \(Self.inventoryForecastDays) 天，更远日期显示基础餐单。" }
        if plan.day > today && menu.usesStock { guide += " 份量按餐单顺延预估，确认用量后才会扣库存。" }
        return guide
    }
}
