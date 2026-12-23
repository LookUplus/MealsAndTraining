import Foundation

// The native app and the NAS run the same planning code. Only the fields needed by
// the mobile UI leave the engine; raw deduction ledgers never go to a web view.
struct PlannedDay {
    let document: SyncDocument
    let today: PlanDay
    let week: [DayPlan]
    let details: DayDetails
    let personal: PersonalMealPlan?

    init(document: SyncDocument, day: PlanDay, today: PlanDay) throws {
        self.document = document
        self.today = today
        let personal = try document.profile.map(PersonalMealPlan.init(profile:))
        self.personal = personal
        let fresh = document.forecastTime.map {
            SavedCityForecast.isFresh(Date(timeIntervalSince1970: $0), at: Date())
        } ?? false
        let training = TrainingPlan(
            awayDays: Set(document.awayDays.compactMap(PlanDay.init(key:))),
            indoorDays: Set(document.indoorDays.compactMap(PlanDay.init(key:))),
            temperatures: document.temperatures,
            forecasts: fresh ? document.forecasts.filter { $0.key >= today.key } : [:],
            sickDays: Set(document.sickDays.compactMap(PlanDay.init(key:)))
        )
        week = training.week(containing: day)
        details = DayDetails(plan: week[day.weekdayIndex], today: today,
                             pantry: document.pantry, coffee: document.coffee,
                             awayDays: training.awayDays, ruofanByDate: document.ruofanByDate,
                             personalMeals: personal, mealLocations: document.mealLocations)
    }
}

struct MobileView: Encodable {
    struct WeekEntry: Encodable {
        let day: String
        let away, sick: Bool
        let workout: String
        let confirmed, outCount: Int
    }
    struct Exercise: Encodable {
        let kind, title: String
        let minutes: String?
        let detail: String
        let url: String?
        let indoor, canSwitch: Bool
        let note, forecast: String?
        let rain: Bool
        let temperature: Double?
        let manual: Bool
    }
    struct Serving: Encodable {
        struct Food: Encodable {
            struct Alternative: Encodable {
                let name, amount: String
                let stock: Bool
                let recentDays: Int
            }
            let name, amount: String
            let grams: Int?
            let stock: Bool
            let milk: Int
            let alternatives: [Alternative]
        }
        let slot: MealSlot
        let title: String
        let location: MealLocation
        let confirmed, customized, ruofan: Bool
        let foods: [Food]
        let calories, protein: Int?
    }
    struct Coffee: Encodable {
        let choice: CoffeeChoice?
        let milk: Int
        let detail: String?
        let usual: CoffeeChoice?
        let usualMilk: Int?
    }
    struct Night: Encodable {
        struct Option: Encodable {
            let id, title, portions, nutrition: String
            let stock: Bool
            let usage: String?
            init(_ snack: LateSnack) {
                id = snack.id
                title = snack.title
                portions = snack.portions
                nutrition = snack.nutritionLabel
                stock = snack.usesStock
                usage = snack.stockUsageText
            }
        }
        let message: String
        let intake, total: String?
        let recorded: Option?
        let choices: [Option]
    }
    struct Stock: Encodable {
        let id: UUID
        let name: String
        let grams: Int?
        let weight: FoodWeight
        let amount: String
        let eligible: Bool
        let deferred: String?
        let note: String
    }
    struct Ingredient: Encodable {
        let name: String
        let aliases: [String]
        let raw: Bool
    }
    struct Shake: Encodable {
        let variant = RuofanShake.variant
        let preparation = RuofanShake.preparation
        let nutrition = RuofanShake.nutrition
    }

    let day, today: String
    let week: [WeekEntry]
    let away, sick: Bool
    let workout: Exercise
    let meals: [Serving]
    let coffee: Coffee
    let snack: Night?
    let pantry: [Stock]
    let catalog: [Ingredient]
    let stockNote: String?
    let newStockStartsTomorrow: Bool
    let guide: String
    let targets: MealTargets?
    let dayTargets: MealTargets?
    let mealEstimate: Estimate?
    struct Estimate: Encodable {
        let calories, protein: Int
    }
    let personal: Bool
    let profile: NutritionProfile?
    let shake = Shake()

    init(_ context: PlannedDay) {
        let doc = context.document
        let details = context.details
        let plan = details.plan
        let inventory = doc.pantry
        day = plan.day.key
        today = context.today.key
        week = context.week.map { entry in
            let key = entry.day.key
            let location = doc.mealLocations[key] ?? MealLocations(isAway: entry.isAway)
            let resolved = inventory.resolvedLocations(on: entry.day, scheduled: location)
            return WeekEntry(day: key, away: entry.isAway, sick: entry.isSick, workout: entry.weeklyWorkoutTitle,
                             confirmed: inventory.records.filter { $0.day == key }.count,
                             outCount: MealSlot.allCases.filter { resolved[$0] == .out }.count)
        }
        away = plan.isAway
        sick = plan.isSick
        let session = plan.workout
        workout = Exercise(kind: String(describing: session.kind), title: session.title, minutes: session.minutes,
                           detail: session.detail, url: session.lessonURL?.absoluteString, indoor: plan.isIndoor,
                           canSwitch: plan.hasIndoorOption, note: plan.weatherNote, forecast: plan.forecast?.summary,
                           rain: plan.weather.isRaining, temperature: plan.weather.temperature,
                           manual: doc.indoorDays.contains(plan.day.key) || doc.temperatures[plan.day.key] != nil)
        meals = MealSlot.allCases.map { slot in
            let meal = details.menu.meals[slot]
            let totals = meal.measuredNutrition
            let foods = meal.foods.map { portion in
                let alternatives = MealAlternatives.options(for: portion.name, in: slot, details: details, pantry: inventory)
                let choices = alternatives.choices.map { choice in
                    Serving.Food.Alternative(name: choice.portion.name, amount: choice.portion.amount,
                                             stock: choice.portion.pantryID != nil, recentDays: choice.recentDays)
                }
                return Serving.Food(name: portion.name, amount: portion.amount, grams: portion.grams,
                                    stock: portion.pantryID != nil, milk: details.coffee.milkFromMeals[slot]?[portion.id] ?? 0,
                                    alternatives: choices)
            }
            return Serving(slot: slot, title: meal.title, location: details.locations[slot],
                           confirmed: details.menu.confirmed.contains(slot), customized: details.menu.customized.contains(slot),
                           ruofan: meal.usesRuofan, foods: foods, calories: totals?.roundedCalories, protein: totals?.roundedProtein)
        }
        let cup = details.coffee.serving
        let milkInfo = cup?.choice == .latte ? details.coffee.milkDetail(isAway: details.locations.allOut) : nil
        coffee = Coffee(choice: cup?.choice, milk: cup?.latteMilkGrams ?? CoffeeServing.defaultMilkGrams,
                        detail: milkInfo, usual: doc.coffee.usual?.choice, usualMilk: doc.coffee.usual?.latteMilkGrams)
        snack = details.lateSnack.map { options in
            let showChoices = plan.day == context.today && options.recorded == nil
            let message = plan.day < context.today && options.recorded == nil && options.mealsAreComplete
                ? "这天没有记录加餐。" : options.message
            return Night(message: message, intake: options.intakeLabel, total: options.totalLabel,
                         recorded: options.recorded.map(Night.Option.init),
                         choices: showChoices ? options.choices.map(Night.Option.init) : [])
        }
        pantry = inventory.items.map { item in
            Stock(id: item.id, name: item.name, grams: item.grams, weight: item.weight,
                  amount: item.amountText, eligible: item.canBePlanned, deferred: item.deferredLabel(on: context.today),
                  note: item.assessment.message)
        }
        catalog = FoodCatalog.search("").map { food in
            let additional = food.group == .shake ? ["代餐", "代餐粉", "代餐奶昔", "奶昔"] : []
            return Ingredient(name: food.name, aliases: food.aliases + additional, raw: food.raw != nil)
        }
        stockNote = details.stockNote
        newStockStartsTomorrow = details.newStockStartsTomorrow
        guide = details.measurementGuide
        profile = doc.profile
        personal = context.personal != nil
        targets = context.personal?.targets
        dayTargets = details.mealTargets
        mealEstimate = details.mealEstimate.map { Estimate(calories: $0.roundedCalories, protein: $0.roundedProtein) }
    }
}
