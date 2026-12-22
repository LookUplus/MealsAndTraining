import Foundation

@main
struct PlanChecks {
    @MainActor static func main() async {
        let monday = day("2026-11-30")
        let nextMonday = monday.addingDays(7)

        let normal = TrainingPlan(awayDays: [], indoorDays: []).week(containing: monday)
        expect(normal.map(\.workout.kind) == [.strength, .run, .strength, .walk, .hiit, .walk, .rest],
               "The home week follows the original workout schedule")
        expect(normal[0].meals.first.foods.contains(FoodPortion("燕麦", grams: 90)), "Monday breakfast portions")
        expect(normal[1].meals.second.foods.contains(FoodPortion("三文鱼", grams: 180)), "Tuesday dinner portions")
        expect(normal[4].meals.second.foods.contains(FoodPortion("土豆", grams: 350)), "Friday dinner portions")

        let weekendTrip = Set((4...7).map(monday.addingDays))
        let travel = TrainingPlan(awayDays: weekendTrip, indoorDays: [])
        let departureWeek = travel.week(containing: monday)
        let returnWeek = travel.week(containing: nextMonday)
        expect(strengthDays(in: departureWeek) == [1, 3], "Friday departure moves strength to Tuesday and Thursday")
        expect(departureWeek[2].workout == .shortRun, "Wednesday is easy cardio before the four-day trip")
        expect(departureWeek[4].meals.first.title == "便利店鸡胸和红薯", "Friday departure meal")
        expect(departureWeek[5].meals.first.title == "酒店自助早餐搭配", "Saturday hotel meal")
        expect(departureWeek[6].meals.first.title == "清汤牛肉面或牛肉粉", "Sunday restaurant meal")
        expect(returnWeek[0].meals.first.title == "鸡肉三明治和牛奶", "Monday return meal crosses the week boundary")
        expect(strengthDays(in: returnWeek) == [1, 3], "Monday return still leaves two strength sessions")

        let midweekTrip = Set((2...4).map(monday.addingDays))
        let midweek = TrainingPlan(awayDays: midweekTrip, indoorDays: []).week(containing: monday)
        expect(strengthDays(in: midweek) == [0, 5], "Wednesday–Friday trip uses the weekend for strength")
        expect(midweek[1].workout == .shortRun && midweek[6].workout == .rest, "Midweek trip keeps easy cardio and recovery")
        expect(!midweek.contains { $0.workout.kind == .hiit }, "HIIT is optional during weekday travel")

        let weekendOnly = TrainingPlan(awayDays: Set(monday.weekDays.prefix(5)), indoorDays: []).week(containing: monday)
        expect(strengthDays(in: weekendOnly) == [5] && weekendOnly[6].workout == .shortRun,
               "Two adjacent home days get strength and easier cardio")

        let almostFullTrip = Set([0, 2, 3, 4, 5].map(monday.addingDays))
        let acrossWeeks = TrainingPlan(awayDays: almostFullTrip, indoorDays: [])
        expect(strengthDays(in: acrossWeeks.week(containing: monday)) == [1, 6], "Sunday can be the second strength workout")
        expect(strengthDays(in: acrossWeeks.week(containing: nextMonday)) == [1, 3], "Monday moves after a Sunday strength workout")

        checkWeather(on: monday, normal: normal)
        checkForecast(on: monday)
        await checkForecastStore()
        checkSickDays(on: monday)
        checkCalendarMeals(on: monday)

        for mask in 0..<128 {
            let days = monday.weekDays
            let awayDays = Set(days.indices.filter { mask & (1 << $0) != 0 }.map { days[$0] })
            let week = TrainingPlan(awayDays: awayDays, indoorDays: []).week(containing: monday)
            let strengths = strengthDays(in: week)
            let home = days.indices.filter { !awayDays.contains(days[$0]) }
            let hasSpacedPair = home.contains { first in home.contains { abs(first - $0) >= 2 } }
            expect(strengths.count == (hasSpacedPair ? 2 : min(1, home.count)), "Use the available spaced training days")
            if strengths.count == 2 {
                expect(strengths[1] - strengths[0] >= 2, "Strength workouts have a day between them")
            }
            expect(week.filter(\.isAway).allSatisfy { $0.workout == .away }, "Formal workouts stay on home days")
        }

        expect(day("2026-12-31").addingDays(1) == day("2027-01-01"), "Dates roll into the next year")
        expect(day("2028-02-28").addingDays(1) == day("2028-02-29"), "Leap day works")
        expect(PlanDay(key: "2026-02-29") == nil, "Invalid saved dates are ignored")
        expect(monday.monthGrid.count == 42 && monday.monthGrid[0].weekdayIndex == 0, "Month view starts on a Monday")
        checkPantry(on: monday)
        checkMixedMealLocations(on: monday)
        checkRestocking(on: monday)
        checkCoffee(on: monday)
        checkRuofan(on: monday)
        checkLateSnack(on: monday)
        checkSnackInventory(on: monday)
        checkToastPortions(on: monday)
        checkMealAlternatives(on: monday)
        checkPersonalMeals(on: monday)
        checkLAN(on: monday)
        print("Personalized meals, food swap, pantry, coffee, weather, training, late snack, and LAN checks passed.")
    }

    @MainActor private static func checkPersonalMeals(on monday: PlanDay) {
        func example(goal: NutritionGoal, weight: Double = 73.6, target: Double? = nil, age: Int = 43,
                     height: Double = 167, activity: ActivityLevel = .moderate) -> NutritionProfile {
            NutritionProfile(age: age, heightCM: height, weightKG: weight, goalWeightKG: target,
                             equation: .female, activity: activity, goal: goal)
        }

        let loss = example(goal: .lose, target: 67.2)
        let maintenance = example(goal: .maintain)
        let gain = example(goal: .gain, target: 79.4)
        let otherBody = NutritionProfile(age: 52, heightCM: 169, weightKG: 70.3, goalWeightKG: nil,
                                         equation: .male, activity: .light, goal: .maintain)
        let low = example(goal: .lose, weight: 63.1, target: 57.8, age: 56, height: 161, activity: .light)
        let high = example(goal: .gain, weight: 74.3, target: 78.3, age: 24, height: 176)

        for (profile, calories) in [(loss, 1900), (maintenance, 2250), (gain, 2550), (otherBody, 2100),
                                    (low, 1500), (high, 2800)] {
            guard let plan = try? PersonalMealPlan(profile: profile) else {
                expect(false, "Generate all home recipes for the synthetic \(calories)-kcal profile")
                return
            }
            expect(plan.targets.calories == calories, "Energy estimation matches the known synthetic inputs")
            expect(Double(plan.targets.proteinGrams) >= 0.8 * profile.weightKG, "The protein target respects the adult baseline")
            for day in monday.weekDays {
                let menus = plan.menus(on: day)
                for meals in [menus.regular, menus.ruofan] {
                    let foods = meals.first.foods + meals.second.foods
                    let totals = PantryPlanner.nutrition(of: foods)
                    expect(abs(totals.energy - Double(calories)) <= 25 &&
                           totals.protein + 0.001 >= Double(plan.targets.proteinGrams),
                           "Every day and shake variation reaches the energy and protein targets")
                    let produce = foods.filter { portion in
                        [.fruit, .vegetable].contains(FoodCatalog.food(named: portion.name)?.group)
                    }.compactMap(\.grams).reduce(0, +)
                    expect(produce >= 400 && foods.allSatisfy { ($0.grams ?? 0) > 0 },
                           "Meals retain vegetables, fruit, and measured food portions")
                    expect(foods.filter { $0.name == "鸡蛋" || $0.name == FoodCatalog.wholeWheatToast.name }
                        .allSatisfy { [50, 100].contains($0.grams) } &&
                        foods.filter { $0.name == RuofanShake.name }.allSatisfy { $0.grams == RuofanShake.grams },
                           "Whole eggs, toast, and labelled shake servings remain usable")
                }
            }
        }
        expect((try? example(goal: .lose, target: 43).targets()) == nil &&
               (try? example(goal: .gain, target: 68).targets()) == nil &&
               (try? example(goal: .maintain, age: 17).targets()) == nil &&
               (try? example(goal: .maintain, height: .infinity).targets()) == nil,
               "Underweight goals, wrong directions, minors, and invalid measurements give no calculated diet")

        let suite = "org.mealsandtraining.profile.checks.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let local = NutritionProfileStore(defaults: defaults)
        expect(local.mealPlan == nil, "A new user starts without any personal data")
        do { try local.save(loss) } catch {
            expect(false, "Store the synthetic profile locally")
            return
        }
        let loaded = NutritionProfileStore(defaults: defaults)
        guard let firstPlan = loaded.mealPlan, let secondPlan = try? PersonalMealPlan(profile: gain) else {
            expect(false, "The local profile rebuilds a usable meal plan")
            return
        }
        expect(loaded.profile == loss, "Reopening local preferences keeps all entered fields")

        let week = TrainingPlan(awayDays: [], indoorDays: []).week(containing: monday)
        let first = DayDetails(plan: week[0], today: monday, pantry: PantryState(), coffee: CoffeePreferences(),
                               personalMeals: firstPlan)
        let second = DayDetails(plan: week[0], today: monday, pantry: PantryState(), coffee: CoffeePreferences(),
                                personalMeals: secondPlan)
        guard let firstEstimate = first.mealEstimate, let secondEstimate = second.mealEstimate else {
            fatalError("Measured home menus must provide nutritional estimates")
        }
        expect(first.menu.meals != second.menu.meals && firstEstimate.energy < secondEstimate.energy,
               "The normal planner serves different measured amounts for different profiles")
        let shake = DayDetails(plan: week[0], today: monday, pantry: PantryState(), coffee: CoffeePreferences(),
                               ruofanByDate: [monday.key: true], personalMeals: firstPlan)
        expect(shake.menu.meals.first.usesRuofan && shake.mealEstimate.map { abs($0.energy - 1900) <= 25 } == true,
               "The ordinary shake switch selects the matching personalized meals")
        var lastShake = PantryState(items: [PantryItem(name: RuofanShake.name, grams: RuofanShake.grams, weight: .prepared)])
        let shakeFromStock = DayDetails(plan: week[0], today: monday, pantry: lastShake, coffee: CoffeePreferences(),
                                        personalMeals: firstPlan)
        expect(lastShake.confirm(shakeFromStock.menu.meals.first, slot: .first, day: monday) &&
               lastShake.items[0].grams == 0, "Confirm the last labelled shake serving")
        let afterShake = DayDetails(plan: week[0], today: monday, pantry: lastShake, coffee: CoffeePreferences(),
                                    personalMeals: firstPlan)
        expect(afterShake.menu.meals == shakeFromStock.menu.meals,
               "Finishing the last shake keeps the second meal matched to the confirmed first meal")

        var full = PantryState()
        _ = full.confirm(first.menu.meals.first, slot: .first, day: monday)
        _ = full.confirm(first.menu.meals.second, slot: .second, day: monday)
        let bigLatte = CoffeePreferences(usual: CoffeeServing(choice: .latte, latteMilkGrams: 600))
        let atGoal = DayDetails(plan: week[0], today: monday, pantry: full, coffee: bigLatte, personalMeals: firstPlan)
        expect((atGoal.lateSnack?.intake?.energy ?? 0) > Double(firstPlan.targets.calories) &&
               atGoal.lateSnack?.choices.isEmpty == true && atGoal.lateSnack?.message.contains("个人能量目标") == true,
               "Confirmed meals and extra latte milk use the personal calorie budget before suggesting a snack")

        let today = PlanDay.today
        let dayPlan = TrainingPlan(awayDays: [], indoorDays: []).week(containing: today)[today.weekdayIndex]
        let pantryStore = PantryStore(defaults: defaults)
        var datedCoffee = CoffeePreferences()
        datedCoffee.choose(.latte, on: today, today: today)
        datedCoffee.changeMilk(to: 600, on: today, today: today)
        func personalDay(_ day: PlanDay, _ pantry: PantryState, _ profile: PersonalMealPlan?) -> DayDetails {
            DayDetails(plan: dayPlan, today: day, pantry: pantry, coffee: datedCoffee, personalMeals: profile)
        }
        for slot in [MealSlot.second, .first] {
            expect(pantryStore.confirm(slot, in: personalDay(today, pantryStore.state, firstPlan)),
                   "Confirm both meals through the app store in reverse order")
        }
        let evening = personalDay(today, pantryStore.state, firstPlan)
        let nextMorning = personalDay(today.addingDays(1), PantryStore(defaults: defaults).state, secondPlan)
        expect(nextMorning.mealTargets == firstPlan.targets && evening.lateSnack?.choices.isEmpty == true &&
               nextMorning.lateSnack?.intake == evening.lateSnack?.intake && nextMorning.lateSnack?.choices.isEmpty == true,
               "A completed day's snack budget survives midnight, a relaunch and a new personal target")
        expect(personalDay(today, pantryStore.state, nil).mealTargets == firstPlan.targets,
               "Clearing a profile leaves the completed meal record intact")
        pantryStore.undo(slot: .second, day: today)
        let reopened = personalDay(today, pantryStore.state, secondPlan)
        expect(reopened.mealTargets == secondPlan.targets && pantryStore.confirm(.second, in: reopened) &&
               personalDay(today.addingDays(1), pantryStore.state, nil).mealTargets == secondPlan.targets,
               "Undo and reconfirm deliberately replace the saved budget with the new plan")
        let legacy = personalDay(today.addingDays(1), PantryState(), secondPlan)
        expect(legacy.mealTargets == nil && legacy.lateSnack?.message.contains("记录不足") == true,
               "An unrecorded past date does not inherit today's profile or promise future confirmations")

        var stock = PantryState(items: [PantryItem(name: "西葫芦", grams: 190, weight: .prepared),
                                        PantryItem(name: "鳕鱼", grams: 220, weight: .prepared)])
        let withStock = DayDetails(plan: week[0], today: monday, pantry: stock, coffee: CoffeePreferences(),
                                   personalMeals: firstPlan)
        expect(withStock.menu.usesStock && withStock.mealEstimate.map {
            abs($0.energy - 1900) <= 55 && $0.protein + 0.001 >= Double(firstPlan.targets.proteinGrams)
        } == true,
               "Personalized menus keep their nutrition bounds through normal stock planning")
        expect(stock.confirm(withStock.menu.meals.first, slot: .first, day: monday), "Record a personalized meal")
        let edited = DayDetails(plan: week[0], today: monday, pantry: stock, coffee: CoffeePreferences(),
                                 personalMeals: secondPlan)
        expect(edited.menu.meals.first == withStock.menu.meals.first && edited.menu.confirmed.contains(.first),
               "Changing a profile preserves already recorded meals")

        let awayPlan = TrainingPlan(awayDays: [monday], indoorDays: []).week(containing: monday)[0]
        let away = DayDetails(plan: awayPlan, today: monday, pantry: PantryState(), coffee: CoffeePreferences(),
                              personalMeals: firstPlan)
        expect(away.mealTargets == nil && away.mealEstimate == nil && away.menu.meals == awayPlan.meals,
               "Unweighed travel meals continue using portion guidance")
        var mixed = PantryState()
        expect(mixed.confirm(away.menu.meals.first, slot: .first, day: monday), "Record a travel meal")
        let backHome = DayDetails(plan: week[0], today: monday, pantry: mixed, coffee: CoffeePreferences(),
                                  personalMeals: firstPlan)
        expect(backHome.mealEstimate == nil && backHome.menu.meals.second.measuredNutrition != nil,
               "An unweighed record prevents a misleading daily total after switching back home")

        let page = LANPage.render(first, week: week, pantry: [], path: "/example/")
        let personalizedPortion = first.menu.meals.first.foods[0]
        expect(page.contains(personalizedPortion.amount) && !page.contains("73.6") && !page.contains("67.2") &&
               !page.contains("nutritionProfile") && !page.contains("heightCM"),
               "LAN rendering shows the resulting menu without profile fields")
        loaded.clear()
        expect(NutritionProfileStore(defaults: defaults).profile == nil, "Clearing a profile removes only its local record")
    }

    private static func checkMealAlternatives(on monday: PlanDay) {
        let week = TrainingPlan(awayDays: [], indoorDays: []).week(containing: monday)
        let plan = week[0]
        let chicken = PantryItem(name: "鸡胸肉", grams: 160, weight: .prepared)
        let beef = PantryItem(name: "瘦牛肉", grams: 250, weight: .prepared)
        var state = PantryState(items: [chicken, beef, PantryItem(name: "炸鸡", grams: 300, weight: .prepared)])
        let recent = monday.addingDays(-1)
        let old = monday.addingDays(-8)
        let seaBass = Meal(title: "鲈鱼", foods: [FoodPortion("清蒸鲈鱼", grams: 180)])
        expect(state.confirm(seaBass, slot: .first, day: recent) &&
               state.confirm(seaBass, slot: .second, day: recent) &&
               state.confirm(Meal(title: "瘦牛肉", foods: [FoodPortion(beef.name, grams: 150)]), slot: .first, day: old),
               "Use confirmed meals to seed the seven-day food history")

        let latte = CoffeePreferences(usual: CoffeeServing(choice: .latte))
        func details(_ pantry: PantryState) -> DayDetails {
            DayDetails(plan: plan, today: monday, pantry: pantry, coffee: latte)
        }
        let original = details(state)
        let options = MealAlternatives.options(for: chicken.name, in: .second, details: original, pantry: state)
        guard let replacement = options.choices.first(where: { $0.portion.name == beef.name }),
              let count = replacement.portion.grams,
              let seaBassIndex = options.choices.firstIndex(where: { $0.portion.name == "鲈鱼" }),
              let beefIndex = options.choices.firstIndex(where: { $0.portion.name == beef.name }) else {
            expect(false, "Offer several measured meat alternatives")
            return
        }
        expect(options.recordedDays == 1 && beefIndex < seaBassIndex &&
               options.choices[seaBassIndex].recentDays == 1 && replacement.recentDays == 0,
               "Recent confirmed foods rank later, same-day repeats count once, and old records fall outside the window")
        expect(replacement.portion.pantryID == beef.id &&
               !options.choices.contains(where: { [chicken.name, "炸鸡"].contains($0.portion.name) }),
               "Use eligible inventory for the alternative and keep excluded foods out")
        let unchangedFoods = original.menu.meals.second.foods.filter { $0.name != chicken.name }
        expect(replacement.meal.foods.filter { $0.name != beef.name } == unchangedFoods,
               "A replacement removes the requested ingredient and preserves the other foods")
        let before = PantryPlanner.nutrition(of: original.menu.meals.first.foods + original.menu.meals.second.foods)
        let after = PantryPlanner.nutrition(of: original.menu.meals.first.foods + replacement.meal.foods)
        expect(after.energy <= before.energy + PantryPlanner.energyTolerance &&
               after.protein >= min(PantryPlanner.proteinReference, before.protein),
               "Replacement grams fit the current meal plan's energy and protein checks")

        let eggChoices = MealAlternatives.options(for: "鸡蛋", in: .first, details: original, pantry: state)
        expect(!eggChoices.choices.isEmpty, "Eggs can be swapped even when the catalog has no second type of egg")
        let milkChoices = MealAlternatives.options(for: "纯牛奶", in: .second, details: original, pantry: state)
        expect(!milkChoices.choices.isEmpty && milkChoices.choices.allSatisfy {
            FoodCatalog.food(named: $0.portion.name)?.isDairyMilk == true && ($0.portion.grams ?? 0) >= 200
        }, "Swapping milk respects the portion allocated to the latte")

        expect(state.customize(replacement.meal, slot: .second, on: monday) &&
               state.items.first(where: { $0.id == beef.id })?.grams == 250,
               "Selecting a replacement does not deduct inventory")
        guard let payload = try? JSONEncoder().encode(state),
              var saved = try? JSONDecoder().decode(PantryState.self, from: payload) else {
            expect(false, "Save the pending meal swap with the inventory data")
            return
        }
        let customized = details(saved)
        expect(customized.menu.customized == [.second] && customized.menu.meals.second == replacement.meal,
               "The swap survives a reload and reaches the ordinary menu")
        let page = LANPage.render(customized, week: week, pantry: [], path: "/test/")
        expect(page.contains(replacement.meal.title), "The read-only LAN menu shows the chosen meal")

        var withoutStock = saved
        withoutStock.items.removeAll { $0.id == beef.id }
        let restockedMenu = details(withoutStock).menu
        expect(restockedMenu.meals.second.foods.contains(FoodPortion(beef.name, grams: count)) &&
               withoutStock.confirm(restockedMenu.meals.second, slot: .second, day: monday),
               "If the stock entry is removed, preserve the food and drop the unavailable stock link")

        var reducedStock = saved
        let left = count / 2
        expect(reducedStock.saveItem(name: beef.name, grams: left, weight: .prepared, editing: beef.id, on: monday),
               "Edit remaining weight after choosing a replacement")
        let partialMeal = details(reducedStock).menu.meals.second
        expect(partialMeal.foods.contains(FoodPortion(beef.name, grams: left, pantryID: beef.id)) &&
               partialMeal.foods.contains(FoodPortion(beef.name, grams: count - left)) &&
               reducedStock.confirm(partialMeal, slot: .second, day: monday) &&
               reducedStock.items.first(where: { $0.id == beef.id })?.grams == 0 &&
               reducedStock.undo(slot: .second, day: monday) &&
               reducedStock.items.first(where: { $0.id == beef.id })?.grams == left,
               "A customized meal spends the remaining stock and tops up the rest without losing the recorded portion")

        expect(saved.confirm(customized.menu.meals.second, slot: .second, day: monday) &&
               saved.items.first(where: { $0.id == beef.id })?.grams == 250 - count &&
               saved.items.first(where: { $0.id == chicken.id })?.grams == 160,
               "Confirming the new meal deducts only the actual replacement and preserves the skipped stock")
        expect(!saved.customize(nil, slot: .second, on: monday) &&
               MealAlternatives.options(for: beef.name, in: .second, details: details(saved), pantry: saved).choices.isEmpty,
               "Confirmed meals cannot be retroactively replaced")
        expect(saved.undo(slot: .second, day: monday) &&
               saved.items.first(where: { $0.id == beef.id })?.grams == 250 &&
               saved.customize(nil, slot: .second, on: monday) &&
               details(saved).menu.meals.second == original.menu.meals.second,
               "Undo restores consumed stock and resetting brings back the automatic meal")
    }

    private static func checkWeather(on monday: PlanDay, normal: [DayPlan]) {
        let tuesday = monday.addingDays(1)
        let wednesday = monday.addingDays(2)
        let thursday = monday.addingDays(3)
        let saturday = monday.addingDays(5)
        let sunday = monday.addingDays(6)

        let rain = TrainingPlan(awayDays: [], indoorDays: [tuesday, wednesday],
                                temperatures: [tuesday.key: 16]).week(containing: monday)
        expect(rain[1].workout == .core && rain[1].hasIndoorOption && rain[1].isIndoor,
               "Rain prioritizes Apple Fitness+ Core between the regular strength sessions")
        expect(rain[2].workout == .strength && !rain[2].hasIndoorOption, "Weather leaves existing indoor workouts alone")
        expect(rain[1].meals == normal[1].meals && rain[1].weatherNote?.contains("下雨") == true,
               "Rain keeps the meals and explains the alternative")

        let cold = TrainingPlan(awayDays: [], indoorDays: [],
                                temperatures: [tuesday.key: 9.9, thursday.key: 10]).week(containing: monday)
        expect(cold[1].workout == .core && cold[1].weatherNote?.contains("9.9°C") == true,
               "Temperatures below ten degrees replace the original outdoor plan")
        expect(cold[3].workout == normal[3].workout && !cold[3].isIndoor, "Ten degrees itself keeps the plan outdoors")
        expect(!WorkoutWeather(isRaining: false, temperature: .nan).needsIndoors &&
               WorkoutWeather(isRaining: false, temperature: -2).needsIndoors,
               "Only finite temperature measurements apply and freezing temperatures work")

        let strengthDaysAway = Set([3, 4, 6].map(monday.addingDays))
        let strength = TrainingPlan(awayDays: strengthDaysAway, indoorDays: [],
                                    temperatures: [saturday.key: 5]).week(containing: monday)
        expect(strength[5].workout == .strength && strength[5].isIndoor,
               "With recovery time on both sides, a walk can become Apple Fitness+ Strength")
        let hiitDaysAway = Set([0, 2, 3, 5].map(monday.addingDays))
        let hiit = TrainingPlan(awayDays: hiitDaysAway, indoorDays: [sunday],
                                temperatures: [sunday.key: 7]).week(containing: monday)
        expect(hiit[6].workout == .hiit && hiit[6].weatherNote?.contains("下雨 · 7°C") == true,
               "An isolated run may become the day's low-impact Fitness+ HIIT")
        expect((rain + cold + strength + hiit).filter(\.isIndoor).allSatisfy { day in
            [.core, .strength, .hiit].contains(day.workout.kind) && day.workout.lessonURL?.host == "fitness.apple.com"
        }, "Every weather replacement is one of the requested Apple Fitness+ activities")
        let details = DayDetails(plan: cold[1], today: tuesday, pantry: PantryState(), coffee: CoffeePreferences())
        let webpage = LANPage.render(details, week: cold, pantry: [], path: "/test/")
        expect(webpage.contains("9.9°C · Apple Fitness+ 室内替代") &&
               webpage.contains("https://fitness.apple.com/us/workout-type/core/1478042986"),
               "The mobile plan shows the same weather reason and workout link")
    }

    private static func checkForecast(on monday: PlanDay) {
        let tuesday = monday.addingDays(1)
        let workout = WorkoutSchedule.interval(on: tuesday)!
        let begin = Int(workout.start.timeIntervalSince1970)
        let end = Int(workout.end.timeIntervalSince1970)
        let fixture: (String, String, String, String) -> Data = { temperature, rain, showers, codes in
            Data("""
                {"hourly":{"time":[\(begin - 3600),\(begin),\(end)],"temperature_2m":\(temperature),
                "rain":\(rain),"showers":\(showers),"weather_code":\(codes)}}
                """.utf8)
        }

        guard let dry = try? OpenMeteo.evenings(from: fixture("[8,12,10]", "[0,1,0]", "[0,0,0]", "[61,0,0]"),
                                                starting: tuesday)[tuesday.key],
              let wet = try? OpenMeteo.evenings(from: fixture("[12,12,11]", "[0,0,0]", "[0,0,0.4]", "[0,0,0]"),
                                                starting: tuesday)[tuesday.key],
              let cold = try? OpenMeteo.evenings(from: fixture("[12,11,9.9]", "[0,0,0]", "[0,0,0]", "[0,0,0]"),
                                                 starting: tuesday)[tuesday.key],
              let drizzle = try? OpenMeteo.evenings(from: fixture("[12,11,10]", "[0,0,0]", "[0,0,0]", "[0,51,0]"),
                                                    starting: tuesday)[tuesday.key] else {
            expect(false, "Hourly responses decode to the correct local evening window")
            return
        }
        expect(dry.minimumTemperature == 10 && dry.predictsRain == false && !dry.weather.needsIndoors,
               "Earlier rain is outside the interval and 10°C stays outdoors")
        expect(wet.predictsRain == true && wet.weather.needsIndoors && drizzle.predictsRain == true,
               "Showers during the workout and rain codes both trigger the replacement")
        expect(cold.minimumTemperature == 9.9 && cold.weather.needsIndoors,
               "The colder of 19:00 and 20:00 determines the threshold")
        let missing = try? OpenMeteo.evenings(from: fixture("[12,11,null]", "[0,0,0]", "[0,0,0]", "[0,0,0]"),
                                              starting: tuesday)
        expect(missing?.isEmpty == true, "The app leaves a missing hour unclassified")

        func partial(_ temperatures: String, showers: String, codes: String = "[]") -> EveningForecast? {
            try? OpenMeteo.evenings(from: fixture(temperatures, "[0,0,0]", showers, codes),
                                    starting: tuesday)[tuesday.key]
        }
        expect(partial("[12,11,13]", showers: "[]") == nil,
               "Missing showers and weather codes do not establish a dry evening")
        let partlyCold = partial("[12,9,null]", showers: "[]")
        expect(partlyCold?.weather.isCold == true && partlyCold?.summary.contains("降雨待更新") == true,
               "One confirmed cold reading switches the workout without claiming it will be dry")
        let partlyWet = partial("[12,null,null]", showers: "[0,0,0.3]")
        expect(partlyWet?.weather.isRaining == true && partlyWet?.weather.temperature == nil &&
               partlyWet?.summary.contains("气温待更新") == true,
               "Confirmed rain still triggers the indoor workout when the temperature is missing")
        let partialPlan = TrainingPlan(awayDays: [], indoorDays: [], forecasts: partlyWet.map { [tuesday.key: $0] } ?? [:])
        expect(WorkoutReminder.lateChange(for: partialPlan, now: workout.start.addingTimeInterval(-300))?.automaticIndoor == true,
               "A partial forecast carrying an indoor trigger also reaches the notification")

        let automatic = TrainingPlan(awayDays: [], indoorDays: [], forecasts: [tuesday.key: cold])
        let week = automatic.week(containing: tuesday)
        expect(week[1].workout == .core && week[1].forecast == cold,
               "An automatic forecast reaches the ordinary workout planner")
        let manual = TrainingPlan(awayDays: [], indoorDays: [], temperatures: [tuesday.key: 16],
                                  forecasts: [tuesday.key: cold])
        expect(manual.week(containing: tuesday)[1].workout == .run && manual.week(containing: tuesday)[1].forecast == nil,
               "The existing per-date manual setting can override the forecast")

        let now = workout.start.addingTimeInterval(-30 * 60)
        let reminders = WorkoutReminder.schedule(for: automatic, now: now)
        let reminder = reminders.first { $0.day == tuesday }
        expect(reminder?.at == workout.start.addingTimeInterval(-15 * 60) &&
               reminder?.automaticIndoor == true && reminder?.body.contains("核心训练") == true,
               "The 18:45 reminder reflects the actual evening replacement")
        expect(WorkoutReminder.lateChange(for: automatic, now: now) == nil &&
               WorkoutReminder.lateChange(for: automatic, now: workout.start.addingTimeInterval(-300)) != nil &&
               WorkoutReminder.lateChange(for: automatic, now: workout.start) == nil &&
               WorkoutReminder.lateChange(for: manual, now: workout.start.addingTimeInterval(-300)) == nil,
               "Only automatic late weather changes get a supplemental alert, and only before the workout")
        let trip = TrainingPlan(awayDays: [tuesday], indoorDays: [], forecasts: [tuesday.key: cold])
        expect(!WorkoutReminder.schedule(for: trip, now: now).contains { $0.day == tuesday },
               "Travel does not send an evening workout reminder")
        let sick = TrainingPlan(awayDays: [], indoorDays: [], forecasts: [tuesday.key: cold], sickDays: [tuesday])
        expect(!WorkoutReminder.schedule(for: sick, now: now).contains { $0.day == tuesday } &&
               WorkoutReminder.lateChange(for: sick, now: workout.start.addingTimeInterval(-300)) == nil,
               "Sick days skip both the scheduled and last-minute weather reminders")

        let details = DayDetails(plan: week[1], today: tuesday, pantry: PantryState(), coffee: CoffeePreferences())
        let page = LANPage.render(details, week: week, pantry: [], path: "/test/")
        expect(page.contains("Meals &amp; Training") && page.contains("19:00–20:00 预报") && page.contains("Open-Meteo"),
               "The LAN page displays the English name and attributed evening forecast")

        let zone = TimeZone(identifier: "America/Los_Angeles")!
        let city = ForecastPlace(name: "Example", administrativeArea: nil, country: nil, latitude: 0, longitude: 0)
        let cache = SavedCityForecast(cityID: city.id, timeZoneID: zone.identifier, updatedAt: now,
                                      evenings: [tuesday.key: cold])
        let restored = try! JSONDecoder().decode(SavedCityForecast.self, from: JSONEncoder().encode(cache))
        expect(restored.applies(to: city, timeZone: zone, at: now.addingTimeInterval(21599)) &&
               restored.evenings[tuesday.key] == cold &&
               !restored.applies(to: city, timeZone: zone, at: now.addingTimeInterval(21600)) &&
               !restored.applies(to: city, timeZone: zone, at: now.addingTimeInterval(-1)) &&
               !restored.applies(to: nil, timeZone: zone, at: now) &&
               !restored.applies(to: city, timeZone: .gmt, at: now),
               "Only fresh, matching city forecasts survive a restart or clock change")

        var local = Calendar(identifier: .gregorian)
        local.timeZone = zone
        let start = WorkoutSchedule.interval(on: tuesday, calendar: local)!.start
        let alert = start.addingTimeInterval(-WorkoutSchedule.reminderLead)
        let before = WorkoutReminder.evaluationWindow(at: alert.addingTimeInterval(-1), calendar: local)
        let during = WorkoutReminder.evaluationWindow(at: alert, calendar: local)
        let after = WorkoutReminder.evaluationWindow(at: start, calendar: local)
        expect(before?.end == alert && during == DateInterval(start: alert, end: start) && after?.start == start &&
               after?.end == local.dateInterval(of: .day, for: start)?.end,
               "Notification updates resume at 18:45, 19:00 and local midnight")
        let overseas = WorkoutReminder.schedule(for: automatic, now: alert.addingTimeInterval(-1), calendar: local)
        expect(overseas.first?.day == tuesday && overseas.first?.at == alert &&
               overseas.last?.day == tuesday.addingDays(6) && Set(overseas.map(\.id)).count == overseas.count &&
               WorkoutReminder.lateChange(for: automatic, now: alert, calendar: local)?.day == tuesday,
               "The seven-day reminders cross a week and respect the supplied time zone")
    }

    @MainActor private static func checkForecastStore() async {
        let suite = "org.mealsandtraining.weather.checks.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let city = ForecastPlace(name: "Example", administrativeArea: nil, country: nil, latitude: 0, longitude: 0)
        let other = ForecastPlace(name: "Alternative", administrativeArea: nil, country: nil, latitude: 1, longitude: 1)
        let forecast = EveningForecast(minimumTemperature: 7, predictsRain: false)
        let stamp = PlanDay.today.key
        func finish(_ store: ForecastStore) async {
            let deadline = ContinuousClock.now + .seconds(3)
            while store.isUpdating && ContinuousClock.now < deadline { try? await Task.sleep(for: .milliseconds(10)) }
            expect(!store.isUpdating, "Forecast update completes")
        }

        let online = ForecastStore(defaults: defaults) { _, _, _ in [stamp: forecast] }
        online.selectCity(city)
        await finish(online)
        expect(online.forecasts[stamp] == forecast, "A city update supplies the evening forecast")

        let offline = ForecastStore(defaults: defaults) { _, _, _ in throw URLError(.notConnectedToInternet) }
        expect(offline.city == city && offline.forecasts[stamp] == forecast,
               "Restart restores a selected city's fresh forecast before the first network request")
        offline.selectCity(city)
        await finish(offline)
        expect(offline.forecasts[stamp] == forecast && offline.problem != nil, "Refresh failure preserves the same city's forecast")
        let tomorrow = PlanDay.today.addingDays(1).key
        let partial = ForecastStore(defaults: defaults) { _, _, _ in [tomorrow: forecast] }
        partial.selectCity(city)
        await finish(partial)
        expect(partial.forecasts[stamp] == forecast && partial.forecasts[tomorrow] == forecast && partial.problem != nil,
               "A partial response updates tomorrow while retaining tonight's still-current forecast")
        let key = "selectedCityForecast.v1"
        let data = defaults.data(forKey: key)!
        var saved = try! JSONDecoder().decode(SavedCityForecast.self, from: data)
        expect(saved.receivedAtByDay?[stamp] == online.updatedAt &&
               saved.receivedAtByDay?[tomorrow] == partial.updatedAt,
               "A partial refresh preserves the original timestamp of the carried-over day")
        saved.receivedAtByDay?[stamp] = Date().addingTimeInterval(-21601)
        defaults.set(try! JSONEncoder().encode(saved), forKey: key)
        let expired = ForecastStore(defaults: defaults) { _, _, _ in throw URLError(.notConnectedToInternet) }
        expect(expired.forecasts[stamp] == nil && expired.forecasts[tomorrow] == forecast,
               "Restart drops individual stale evenings even if another day was recently refreshed")
        offline.selectCity(other)
        await finish(offline)
        expect(offline.city == other && offline.forecasts.isEmpty && offline.updatedAt == nil,
               "Changing the city clears old offline weather immediately")
    }

    @MainActor private static func checkCalendarMeals(on monday: PlanDay) {
        let tuesday = monday.addingDays(1)
        let suite = "local.mealtraining.calendar.checks.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set([tuesday.key], forKey: "awayDays.v1")
        let original = CalendarStore(defaults: defaults)
        expect(original.mealLocations.isEmpty && original.awayDays == [tuesday],
               "A previous installation keeps its travel defaults")
        original.setMealLocation(.out, for: .second, on: monday)
        original.setMealLocation(.home, for: .second, on: tuesday)
        original.setMark(.sick, enabled: true, from: monday, through: tuesday)
        let store = CalendarStore(defaults: defaults)
        expect(store.mealLocations == [monday.key: MealLocations(first: .home, second: .out),
                                       tuesday.key: MealLocations(first: .out, second: .home)] &&
               store.awayDays == [tuesday] && store.sickDays == [monday, tuesday],
               "Either meal can differ from travel and survives rest and restart")
        store.setMark(.away, enabled: true, from: monday, through: tuesday)
        let changed = CalendarStore(defaults: defaults)
        expect(changed.mealLocations[monday.key] == nil && changed.mealLocations[tuesday.key]?.second == .home,
               "Range editing resets only dates whose travel status changed")
        changed.setMealLocation(.out, for: .second, on: tuesday)
        expect(CalendarStore(defaults: defaults).mealLocations.isEmpty, "Restoring the travel default clears its override")
    }

    @MainActor private static func checkSickDays(on monday: PlanDay) {
        let tuesday = monday.addingDays(1)
        let wednesday = monday.addingDays(2)
        let suite = "local.mealtraining.calendar.checks.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        defaults.set([wednesday.key], forKey: "awayDays.v1")
        let store = CalendarStore(defaults: defaults)
        expect(store.sickDays.isEmpty && store.awayDays == [wednesday], "Old settings load without sick-day marks")
        store.setMark(.sick, enabled: true, from: tuesday, through: wednesday)

        let saved = CalendarStore(defaults: defaults)
        expect(saved.sickDays == [tuesday, wednesday] && saved.awayDays == [wednesday],
               "A sick-day range is saved independently of travel")
        let regular = TrainingPlan(awayDays: saved.awayDays, indoorDays: [tuesday]).week(containing: monday)
        let sick = TrainingPlan(awayDays: saved.awayDays, indoorDays: [tuesday],
                                sickDays: saved.sickDays).week(containing: monday)
        expect(regular[1].isIndoor && sick[1].workout == .sickRest &&
               !sick[1].hasIndoorOption && sick[1].weatherNote == nil,
               "Sick-day rest takes precedence over the indoor workout")
        expect(sick[2].isAway && sick[2].workout == .sickRest && sick[2].weeklyWorkoutTitle == "生病休息",
               "A sick travel day shows rest and keeps travel status")
        expect(sick.map(\.meals) == regular.map(\.meals) &&
               sick.indices.filter { !sick[$0].isSick }.allSatisfy { sick[$0].workout == regular[$0].workout },
               "Sick days keep the meal plan and do not move workouts to other days")

        let details = DayDetails(plan: sick[2], today: tuesday, pantry: PantryState(), coffee: CoffeePreferences())
        let page = LANPage.render(details, week: sick, pantry: [], path: "/test/")
        expect(page.contains("<h2>生病休息</h2>") && page.contains("<b>生病休息</b>") &&
               page.contains("<span class=\"pill\">出门在外</span>") && !page.contains("查看 Fitness+ 课程"),
               "The browser shows sick-day rest in the workout and week while keeping the travel status")

        saved.setMark(.sick, enabled: false, from: tuesday, through: tuesday)
        let cleared = CalendarStore(defaults: defaults)
        let restored = TrainingPlan(awayDays: cleared.awayDays, indoorDays: [tuesday], sickDays: cleared.sickDays)
        expect(cleared.sickDays == [wednesday] && cleared.awayDays == [wednesday] &&
               restored.week(containing: monday)[1].workout == regular[1].workout,
               "Clearing one day restores its original training and leaves other marks in place")
    }

    private static func checkRuofan(on monday: PlanDay) {
        expect(FoodCatalog.food(named: "若饭") == RuofanShake.food, "The packaged product has a matching stock entry")
        expect(FoodCatalog.search("代餐奶昔").first == RuofanShake.food && FoodCatalog.assess("代餐奶昔") == .unknown,
               "Generic shake terms suggest the photographed product without assuming other recipes")
        let week = TrainingPlan(awayDays: [], indoorDays: []).week(containing: monday)
        for plan in week {
            let meals = plan.meals.usingRuofan()
            let shake = meals.first.foods.filter { $0.name == RuofanShake.name }
            expect(shake.count == 1 && shake[0].grams == 90 && meals.second == plan.meals.second,
                   "A single dry serving goes into the first meal")
            expect(!meals.first.foods.contains { ["无糖高蛋白酸奶", "原味坚果"].contains($0.name) },
                   "The shake replaces existing ingredients")
            let macro = PantryPlanner.nutrition(of: meals.first.foods + meals.second.foods)
            let original = PantryPlanner.nutrition(of: plan.meals.first.foods + plan.meals.second.foods)
            expect(abs(macro.energy - original.energy) < 5 && macro.protein >= 110,
                   "Both shake menus stay close to the regular menu's energy and meet its protein floor")
            let powder = PantryPlanner.nutrition(of: shake)
            expect(Int(powder.energy.rounded()) == 421 && abs(powder.protein - 30.6) < 0.001,
                   "The label defines grams, energy and protein")
        }

        let home = week[0]
        let away = TrainingPlan(awayDays: [monday], indoorDays: []).week(containing: monday)[0]
        let preferences = CoffeePreferences(usual: CoffeeServing(choice: .latte))
        var pantry = PantryState()
        func details(_ plan: DayPlan, _ choice: Bool? = nil) -> DayDetails {
            DayDetails(plan: plan, today: monday, pantry: pantry, coffee: preferences,
                       ruofanByDate: choice.map { [plan.day.key: $0] } ?? [:])
        }
        expect(details(home).menu.meals == home.meals, "Empty inventory keeps the regular plan")
        expect(details(home, true).menu.meals.first.usesRuofan, "The date can be switched to the shake by hand")

        let box = PantryItem(name: RuofanShake.name, grams: 90, weight: .prepared)
        pantry.items = [box]
        let selected = details(home)
        expect(selected.menu.meals.first.foods.contains { $0.pantryID == box.id && $0.grams == 90 },
               "A full stock serving is used automatically")
        expect(selected.coffee.allocatedMilk == 200, "The shake does not change the latte milk allocation")
        expect(details(home, false).menu.meals == home.meals, "The user can skip the automatic shake for a date")
        expect(details(away, true).menu.meals == away.meals, "The shake does not replace travel meals")
        expect(pantry.confirm(selected.menu.meals.first, slot: .first, day: monday), "The powder can be deducted")
        expect(pantry.items[0].grams == 0 && details(home).menu.meals.first.usesRuofan,
               "A confirmed shake remains visible after its stock runs out")
        expect(details(week[1]).menu.meals == week[1].meals, "A later day returns to the standard plan")
        expect(pantry.undo(slot: .first, day: monday) && pantry.items[0].grams == 90, "Undo restores the powder")
        pantry.items[0].grams = 89
        expect(!details(home).menu.meals.first.usesRuofan, "Less than a serving is not automatically planned")
        expect(!details(home, true).menu.usesStock, "An incomplete serving is not deducted as a full serving")
    }

    private static func checkLAN(on monday: PlanDay) {
        let path = "/example/"
        let host = "192.0.2.5:50123"
        let week = TrainingPlan(awayDays: [monday.addingDays(4)], indoorDays: []).week(containing: monday)
        let pantry = [PantryItem(name: "<script>bad & unsafe</script>", grams: 100, weight: .prepared)]
        let preferences = CoffeePreferences(usual: CoffeeServing(choice: .latte))
        var pageRenderCount = 0
        func request(_ line: String, from origin: String? = nil, locations: [String: MealLocations] = [:]) -> LANHTTP.Response {
            let header = Data("\(line) HTTP/1.1\r\nHost: \(origin ?? host)".utf8)
            return LANHTTP.response(to: header, path: path, host: host) { date in
                pageRenderCount += 1
                let selected = date ?? monday
                let details = DayDetails(plan: week[selected.weekdayIndex], today: monday, pantry: PantryState(),
                                         coffee: preferences, ruofanByDate: [selected.key: true], mealLocations: locations)
                return LANPage.render(details, week: week, pantry: pantry, path: path)
            }
        }

        let today = request("GET \(path)")
        expect(today.status == "200 OK" && today.body.contains("全身力量") && today.body.contains("270 毫升"),
               "The mobile page renders today's workout and the shake")
        expect(today.body.contains("拿铁用 200 克") && today.body.contains("action=\"/example/\""),
               "The page includes the live milk split and date selector")
        expect(today.body.components(separatedBy: #"<p class="meal-nutrition muted">"#).count == 3,
               "Both measured home meals display their own nutrition estimate")
        let navigation = today.body.components(separatedBy: "</nav>").first ?? ""
        expect(navigation.contains(#"type="date""#), "Any date is reachable from the top of the mobile page")
        expect(today.body.contains("23:30 · 按需") && today.body.contains("两餐都确认吃完后"),
               "The mobile page shows the optional time and waits for two confirmations")
        expect(today.body.contains("&lt;script&gt;bad &amp; unsafe&lt;/script&gt;") && !today.body.contains("<script>"),
               "Saved pantry text is escaped")
        let friday = request("GET \(path)?date=\(monday.addingDays(4).key)")
        expect(friday.body.contains("便利店鸡胸和红薯") && !friday.body.contains("270 毫升"),
               "Selecting a travel date renders the travel itinerary")
        expect(!friday.body.contains(#"<p class="meal-nutrition muted">"#),
               "Unweighed travel meals do not show a calorie estimate")
        let bothOut = request("GET \(path)", locations: [monday.key: MealLocations(first: .out, second: .out)]).body
        expect(bothOut.contains("两餐外食") && bothOut.contains("外食咖啡单列") && bothOut.contains("全身力量"),
               "Two meals out use the outside latte accounting even on a normal training day")
        let firstHome = MealLocations(first: .home, second: .out)
        let mixed = request("GET \(path)", locations: [monday.key: firstHome]).body
        let cards = mixed.components(separatedBy: #"<section class="card meal">"#)
        expect(cards.count == 3 && cards[0].contains(firstHome.summary) && cards[0].contains("全身力量") &&
               !cards[0].contains(#"<span class="pill">出门在外</span>"#),
               "A single meal out keeps the home-day workout and shows the mixed schedule")
        expect(cards[1].contains(#"<span class="location home">在家</span>"#) && cards[1].contains("12:00–13:00") &&
               cards[2].contains(#"<span class="location out">外食</span>"#) && !cards[2].contains("17:00 左右") &&
               !cards[2].contains(#"<p class="meal-nutrition muted">"#),
               "The mobile meal cards show the matching locations, timing and measurable portions")
        let firstOut = MealLocations(first: .out, second: .home)
        let travelDay = monday.addingDays(4)
        let travel = request("GET \(path)?date=\(travelDay.key)", locations: [travelDay.key: firstOut]).body
        let travelCards = travel.components(separatedBy: #"<section class="card meal">"#)
        expect(travelCards.count == 3 && travelCards[0].contains(firstOut.summary) &&
               travelCards[0].contains(#"<span class="pill">出门在外</span>"#) &&
               travelCards[0].contains(week[4].workout.title) &&
               travelCards[1].contains(#"<span class="location out">外食</span>"#) && !travelCards[1].contains("12:00–13:00") &&
               travelCards[2].contains(#"<span class="location home">在家</span>"#) && travelCards[2].contains("17:00 左右"),
               "A home dinner on a travel day retains the travel workout and the dinner's home timing")
        expect(request("GET /").status.hasPrefix("404") && request("GET \(path)", from: "other.example").status.hasPrefix("404"),
               "The page is served solely on the session path and local host")
        expect(request("GET \(path)?date=2026-02-29").status.hasPrefix("400"), "Malformed dates are rejected")
        expect(request("POST \(path)").status.hasPrefix("405"), "The phone cannot write to the plan")
        let previousRenderCount = pageRenderCount
        let head = request("HEAD \(path)")
        let headText = String(decoding: head.data, as: UTF8.self)
        expect(head.status == "200 OK" && headText.hasSuffix("\r\n\r\n") && !headText.contains("Content-Length:") &&
               pageRenderCount == previousRenderCount, "HEAD returns headers without constructing a meal plan")

        let runDay = monday.addingDays(1)
        func workoutPage(_ training: TrainingPlan, today: PlanDay, selected: PlanDay) -> String {
            let week = training.week(containing: selected)
            let details = DayDetails(plan: week[selected.weekdayIndex], today: today,
                                     pantry: PantryState(), coffee: CoffeePreferences())
            return LANPage.render(details, week: week, pantry: [], path: path)
        }
        let home = TrainingPlan(awayDays: [], indoorDays: [])
        let pending = "尚无晚间预报"
        expect(workoutPage(home, today: monday, selected: runDay).contains(pending) &&
               workoutPage(home, today: runDay, selected: runDay).contains(pending),
               "Upcoming and current outdoor sessions identify a missing forecast on mobile")
        expect(!workoutPage(home, today: monday, selected: monday).contains(pending) &&
               !workoutPage(home, today: runDay.addingDays(1), selected: runDay).contains(pending),
               "Indoor sessions and past dates do not promise a coming forecast")
        let manual = TrainingPlan(awayDays: [], indoorDays: [], temperatures: [runDay.key: 15])
        let manualPage = workoutPage(manual, today: runDay, selected: runDay)
        expect(manualPage.contains("手动气温 · 15°C") && !manualPage.contains(pending),
               "A manual outdoor temperature takes precedence over a missing forecast")
        let rain = TrainingPlan(awayDays: [], indoorDays: [runDay])
        let rainPage = workoutPage(rain, today: monday, selected: runDay)
        expect(rainPage.contains("手动天气 · 下雨 · Apple Fitness+ 室内替代") && !rainPage.contains(pending),
               "A manual rainy day shows the source of the indoor workout")
        let forecast = EveningForecast(minimumTemperature: 14, predictsRain: false)
        let automatic = TrainingPlan(awayDays: [], indoorDays: [], forecasts: [runDay.key: forecast])
        let forecastPage = workoutPage(automatic, today: monday, selected: runDay)
        expect(forecastPage.contains(forecast.summary) && !forecastPage.contains(pending),
               "A real forecast replaces the missing-data message")
    }

    private static func checkLateSnack(on monday: PlanDay) {
        let training = TrainingPlan(awayDays: [], indoorDays: [])
        let week = training.week(containing: monday)
        let plan = week[0]
        var state = PantryState()
        var coffee = CoffeePreferences(usual: CoffeeServing(choice: .latte))
        func details(_ day: DayPlan? = nil) -> DayDetails {
            DayDetails(plan: day ?? plan, today: monday, pantry: state, coffee: coffee)
        }

        let empty = details().lateSnack!
        expect(empty.confirmedCount == 0 && empty.choices.isEmpty && empty.intake == nil,
               "A snack is optional and waits for both meal records")
        expect(details(week[1]).lateSnack == nil, "Future days do not present a snack based on unconfirmed food")
        expect(state.confirm(plan.meals.first, slot: .first, day: monday) && !state.newStockStartsTomorrow(on: monday),
               "A normal meal can be recorded without changing when new stock is available")
        expect(details().lateSnack?.confirmedCount == 1 && details().lateSnack?.choices.isEmpty == true,
               "A single recorded meal does not unlock suggestions")
        expect(state.confirm(plan.meals.second, slot: .second, day: monday), "The second regular meal can finish the day")
        let ordinary = details().lateSnack!
        let planned = PantryPlanner.nutrition(of: plan.meals.first.foods + plan.meals.second.foods)
        let tightGoal = Int(planned.energy) + 23
        let household = [PantryItem(name: "黄瓜", grams: 100, weight: .prepared)]
        let budget = SnackBudget(reference: plan.meals, targets: MealTargets(calories: tightGoal, proteinGrams: 110))
        let limited = LateSnackPlan(menu: details().menu, budget: budget, coffee: details().coffee,
                                    recorded: nil, inventory: household)
        expect(limited.choices.count == 2 && limited.choices[0].usesStock && !limited.choices[1].usesStock &&
               limited.choices.allSatisfy { planned.energy + $0.nutrition.energy <= Double(tightGoal) },
               "Both pantry and independent snacks fit the remaining personal budget")
        let tightPlain = LateSnackPlan(menu: details().menu, budget: budget, coffee: details().coffee, recorded: nil)
        expect(!tightPlain.choices.isEmpty && tightPlain.choices.allSatisfy {
            !$0.usesStock && planned.energy + $0.nutrition.energy <= Double(tightGoal)
        }, "An empty pantry gets small independent options when only a small calorie allowance remains")
        expect(ordinary.mealsAreComplete && ordinary.intake == planned && ordinary.recorded == nil,
               "The ordinary latte's milk is counted only once with the confirmed meals")
        expect(ordinary.choices.first?.title == "水煮蛋配黄瓜", "Meals already containing yogurt and fruit get a different suggestion")
        expect(ordinary.choices.allSatisfy { snack in
            snack.nutrition.energy <= 160 && snack.foods.allSatisfy { FoodCatalog.food(named: $0.name) != nil }
        }, "Suggested portions use familiar catalog foods")

        coffee.usual = CoffeeServing(choice: .latte, latteMilkGrams: 350)
        let largerLatte = details().lateSnack!
        expect(abs((largerLatte.intake?.energy ?? 0) - planned.energy - 50) < 0.01 &&
               largerLatte.choices.last?.title == "一小份苹果", "Measured extra milk can change the suggested portion")
        let option = largerLatte.choices[0]
        expect(state.recordLateSnack(option, on: monday) && !state.recordLateSnack(option, on: monday),
               "Logging the optional snack stores a single serving")
        expect(details().lateSnack?.recorded == option && details().lateSnack?.totalLabel != nil,
               "The recorded serving is included once in the day's estimate")
        let webpage = LANPage.render(details(), week: week, pantry: state.items, path: "/test/")
        expect(webpage.contains("已记录加餐") && webpage.contains(option.portions) && webpage.contains("23:30 · 按需"),
               "The read-only mobile view mirrors the saved evening serving")
        do {
            let reloaded = try JSONDecoder().decode(PantryState.self, from: JSONEncoder().encode(state))
            expect(reloaded.lateSnack(on: monday) == option, "A recorded snack survives relaunch")
        } catch {
            expect(false, "The meal and snack records encode successfully")
        }
        expect(state.undo(slot: .first, day: monday) && details().lateSnack?.choices.isEmpty == true &&
               details().lateSnack?.recorded == option, "Undoing a meal removes suggestions and retains the actual snack record")
        expect(state.undoLateSnack(on: monday) && state.lateSnack(on: monday) == nil &&
               !state.recordLateSnack(option, on: monday), "Undo restores the snack choice and requires two recorded meals")

        var lowProtein = PantryState()
        let lighter = Meal(title: "土豆配水果", foods: [FoodPortion("土豆", grams: 200), FoodPortion("苹果", grams: 120)])
        expect(lowProtein.confirm(lighter, slot: .first, day: monday) &&
               lowProtein.confirm(lighter, slot: .second, day: monday), "Custom consumed food can vary the estimate")
        let lightDetails = DayDetails(plan: plan, today: monday, pantry: lowProtein, coffee: CoffeePreferences())
        expect(lightDetails.lateSnack?.choices.first?.nutrition.roundedProtein == 15,
               "A low-protein recorded day offers a higher-protein small serving")

        let travel = TrainingPlan(awayDays: [monday], indoorDays: []).week(containing: monday)[0]
        var trip = PantryState()
        expect(trip.confirm(travel.meals.first, slot: .first, day: monday) &&
               trip.confirm(travel.meals.second, slot: .second, day: monday), "Travel meals can be confirmed by serving")
        let tripDetails = DayDetails(plan: travel, today: monday, pantry: trip, coffee: CoffeePreferences())
        expect(tripDetails.lateSnack?.mealsAreComplete == true && tripDetails.lateSnack?.intake == nil &&
               tripDetails.lateSnack?.choices.first?.title == "无糖酸奶", "Unweighed travel food receives options without a made-up total")
    }

    private static func checkSnackInventory(on monday: PlanDay) {
        let week = TrainingPlan(awayDays: [], indoorDays: []).week(containing: monday)
        let plan = week[0]
        let cucumber = PantryItem(name: "黄瓜", grams: 180, weight: .prepared)
        let toast = PantryItem(name: "全麦吐司", grams: 400, weight: .prepared)
        let sweetDrink = PantryItem(name: "奶茶", grams: 200, weight: .prepared)
        var state = PantryState(items: [cucumber, toast, sweetDrink])
        func options(_ state: PantryState, today: PlanDay = monday) -> [LateSnack] {
            DayDetails(plan: plan, today: today, pantry: state, coffee: CoffeePreferences()).lateSnack!.choices
        }
        expect(state.confirm(plan.meals.first, slot: .first, day: monday) &&
               state.confirm(plan.meals.second, slot: .second, day: monday), "Meals precede inventory snack options")
        let choices = options(state)
        expect(choices.count == 2 && state.items[0].grams == 180, "Showing two choices does not consume inventory")
        let stock = choices[0]
        let plain = choices[1]
        expect(stock.usesStock && stock.foods == [FoodPortion("黄瓜", grams: 100, pantryID: cucumber.id)] &&
               stock.stockUsageText == "使用库存 黄瓜 100 克" && !plain.usesStock,
               "The first choice specifically uses a hundred grams of cucumber, and the second is independent of stock")
        expect(state.recordLateSnack(plain, on: monday) && state.items[0].grams == 180 &&
               state.undoLateSnack(on: monday), "Choosing the plain option leaves stock quantities intact")
        expect(state.recordLateSnack(stock, on: monday) && state.items[0].grams == 80 &&
               !state.recordLateSnack(stock, on: monday) && state.newStockStartsTomorrow(on: monday),
               "One confirmation deducts exactly one weighed portion")
        let details = DayDetails(plan: plan, today: monday, pantry: state, coffee: CoffeePreferences())
        let page = LANPage.render(details, week: week, pantry: state.items, path: "/test/")
        expect(page.contains("使用库存 黄瓜 100 克") && page.contains("80 克"), "Phone view mirrors the recorded use and remaining stock")
        do {
            var reloaded = try JSONDecoder().decode(PantryState.self, from: JSONEncoder().encode(state))
            expect(reloaded.undoLateSnack(on: monday) && reloaded.items[0].grams == 180,
                   "Stored snack deductions restore stock even after a relaunch")
        } catch {
            expect(false, "Snack stock deductions encode and decode")
        }
        expect(state.undoLateSnack(on: monday) && state.items[0].grams == 180, "Undo restores the original quantity")
        expect(state.setDeferred(true, for: cucumber.id, on: monday) &&
               options(state).allSatisfy { !$0.usesStock } &&
               !state.recordLateSnack(stock, on: monday) && state.items[0].grams == 180,
               "Food deferred to tomorrow is neither suggested nor deducted even from an old button")
        expect(options(state, today: monday.addingDays(1)).allSatisfy { !$0.usesStock },
               "Reviewing a past day does not claim today's stock")

        var low = PantryState(items: [cucumber])
        let light = Meal(title: "土豆配水果", foods: [FoodPortion("土豆", grams: 200), FoodPortion("苹果", grams: 120)])
        expect(low.confirm(light, slot: .first, day: monday) && low.confirm(light, slot: .second, day: monday),
               "Known meals can leave a different protein profile")
        let proteinOptions = options(low)
        expect(proteinOptions.count == 2 && proteinOptions[0].usesStock && !proteinOptions[1].usesStock &&
               proteinOptions[0].foods.contains(where: { $0.pantryID == cucumber.id }) &&
               proteinOptions[0].nutrition.protein >= 12 && proteinOptions[0].nutrition.energy <= 160,
               "A little cucumber can pair with a suitable protein food while the other choice stays stock-free")

        var mixed = PantryState(items: [cucumber])
        _ = mixed.confirm(plan.meals.first, slot: .first, day: monday)
        _ = mixed.confirm(plan.meals.second, slot: .second, day: monday)
        let stale = LateSnack(title: "库存组合", foods: stock.foods + [FoodPortion("黄瓜", grams: 90, pantryID: cucumber.id)])
        expect(!mixed.recordLateSnack(stale, on: monday) && mixed.items[0].grams == 180 && mixed.lateSnack(on: monday) == nil,
               "A snack with insufficient combined stock cannot partially deduct or record")
    }

    private static func checkToastPortions(on monday: PlanDay) {
        let toast = FoodCatalog.wholeWheatToast.name
        let mondayMenu = DailyMeals.atHome(on: monday)
        let tuesday = DailyMeals.atHome(on: monday.addingDays(1))
        expect(tuesday.first.foods.first(where: { $0.name == toast })?.amount == "100 克" &&
               tuesday.usingRuofan().first.foods.first(where: { $0.name == toast })?.amount == "50 克",
               "Regular and shake meals display toast in grams with the new portions")

        var leftover = PantryItem(name: toast, grams: 70, weight: .prepared)
        let available = PantryPlanner.meals(mondayMenu, remaining: [leftover])
        expect(available.first.foods.first(where: { $0.pantryID == leftover.id })?.grams == 50,
               "Seventy grams provides one 50 g serving without spending the remaining 20 g")
        leftover.grams = 40
        expect(PantryPlanner.meals(mondayMenu, remaining: [leftover]) == mondayMenu,
               "A remainder below 50 g does not add a fractional portion to a meal")

        let sweetPotato = PantryItem(name: "红薯", grams: 500, weight: .prepared)
        let exchanged = PantryPlanner.meals(tuesday, remaining: [sweetPotato])
        let plannedToast = exchanged.first.foods.filter { $0.name == toast }
        expect(plannedToast.count == 1 && plannedToast[0].grams == 50,
               "Other starch can replace 50 g of toast while leaving a complete 50 g serving")
        let base = PantryPlanner.nutrition(of: tuesday.first.foods + tuesday.second.foods)
        let actual = PantryPlanner.nutrition(of: exchanged.first.foods + exchanged.second.foods)
        expect(actual.energy <= base.energy + PantryPlanner.energyTolerance + 0.01 &&
               actual.protein >= min(base.protein, PantryPlanner.proteinReference) - 0.01,
               "Slice-based starch substitutions still satisfy the existing nutrition bounds")
    }

    @MainActor private static func checkCoffee(on day: PlanDay) {
        var preferences = CoffeePreferences()
        let nextDay = day.addingDays(1)
        expect(preferences.serving(on: day, today: day) == nil, "A coffee is never assumed before the user chooses")
        preferences.choose(.latte, on: day, today: day)
        expect(preferences.serving(on: day, today: day)?.requiredMilk == 200, "First latte starts with 200 g of milk")
        preferences.changeMilk(to: 225, on: day, today: day)
        preferences.usual = preferences.serving(on: day, today: day)
        expect(preferences.serving(on: nextDay, today: day)?.requiredMilk == 225, "The usual latte and its milk amount carry forward")
        preferences.choose(.americano, on: nextDay, today: day)
        expect(preferences.serving(on: nextDay, today: day)?.requiredMilk == 0, "An Americano overrides the usual latte for one day")
        preferences.choose(.skip, on: nextDay, today: day)
        expect(preferences.serving(on: nextDay, today: day)?.choice == .skip && preferences.usual?.choice == .latte,
               "Skipping coffee for one day keeps the usual preference")
        preferences.byDate.removeValue(forKey: nextDay.key)
        expect(preferences.serving(on: nextDay, today: day)?.choice == .latte, "The user can restore the usual coffee")

        let suite = "MealTraining.CoffeeTests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = CoffeeStore(defaults: defaults)
        let usual = CoffeeServing(choice: .latte, latteMilkGrams: 325)
        store.keepUsualWithMeal(on: day)
        expect(store.preferences.byDate.isEmpty, "Meals without a coffee selection keep an empty coffee history")
        store.setUsual(usual)
        store.keepUsualWithMeal(on: day)
        store.setUsual(CoffeeServing(choice: .americano))
        store.keepUsualWithMeal(on: day)
        expect(CoffeeStore(defaults: defaults).preferences.serving(on: day, today: nextDay) == usual,
               "Confirming a meal retains the default latte and grams across later default changes and relaunch")
        store.useUsual(on: day, withRecordedMeal: true)
        store.useUsual(on: nextDay, withRecordedMeal: false)
        expect(store.preferences.byDate[day.key]?.choice == .americano && store.preferences.byDate[nextDay.key] == nil,
               "Restoring the usual coffee snapshots a recorded day and keeps future dates following the default")

        let baseline = DailyMeals.atHome(on: day)
        let plannedMilk = baseline.second.foods.first { $0.name == "纯牛奶" }!
        let latte = CoffeeServing(choice: .latte)
        let plan = CoffeePlan(serving: latte, meals: baseline, isAway: false)
        expect(plan.milkFromMeals[.second]?[plannedMilk.id] == 200 && plan.extraMilk == 0 && plan.milkCalories == 100,
               "A 200 g latte uses 200 of the 250 g already planned, leaving 50 g")
        let large = CoffeePlan(serving: CoffeeServing(choice: .latte, latteMilkGrams: 300), meals: baseline, isAway: false)
        expect(large.allocatedMilk == 250 && large.extraMilk == 50 && large.milkCalories == 150,
               "A large cup accounts for the extra milk beyond the menu")
        let americano = CoffeePlan(serving: CoffeeServing(choice: .americano), meals: baseline, isAway: false)
        expect(americano.milkFromMeals.isEmpty && americano.extraMilk == 0 && americano.milkCalories == 0,
               "An Americano does not reserve milk")
        let away = CoffeePlan(serving: latte, meals: baseline, isAway: true)
        expect(away.milkFromMeals.isEmpty && away.extraMilk == 200, "Travel coffee is listed separately")

        let soy = PantryItem(name: "无糖豆浆", grams: 500, weight: .prepared)
        let soyMenu = PantryPlanner.meals(baseline, remaining: [soy], reservingMilk: latte.requiredMilk)
        let soyPlan = CoffeePlan(serving: latte, meals: soyMenu, isAway: false)
        expect(soyPlan.allocatedMilk == 200 && soyMenu.second.foods.contains { $0.pantryID == soy.id },
               "Soy milk can substitute only for the unreserved milk portion")

        let wholeMilk = PantryItem(name: "全脂牛奶", grams: 210, weight: .prepared)
        let stockMenu = PantryPlanner.meals(baseline, remaining: [wholeMilk], reservingMilk: latte.requiredMilk)
        let stockPlan = CoffeePlan(serving: latte, meals: stockMenu, isAway: false)
        expect(stockPlan.allocatedMilk == 200 && stockPlan.milkCalories == 122, "Latte milk is valued using the dairy actually assigned")
        var state = PantryState(items: [wholeMilk])
        expect(state.confirm(stockMenu.second, slot: .second, day: day), "Latte milk remains in the existing inventory confirmation")
        let confirmedMenu = state.menu(for: baseline, on: day, today: day, locations: MealLocations(isAway: false), reservingMilk: latte.requiredMilk)
        expect(state.items.first?.grams == 0 && CoffeePlan(serving: latte, meals: confirmedMenu.meals, isAway: false).allocatedMilk == 200,
               "Confirming inventory allocates the recorded milk exactly once")
    }

    private static func checkPantry(on monday: PlanDay) {
        let baseline = DailyMeals.atHome(on: monday)
        expect(PantryPlanner.meals(baseline, remaining: []) == baseline, "Empty pantry gives the exact original menu")
        expect(Set(FoodCatalog.search("酸奶").map(\.name)) == ["无糖酸奶", "无糖高蛋白酸奶"],
               "A partial yogurt query presents the appropriate varieties instead of guessing")
        expect(FoodCatalog.search("suan nai").first?.group == .yogurt, "Pinyin can find yogurt")
        expect(FoodCatalog.search("馬鈴薯").first?.name == "土豆", "Traditional Chinese matches a common alias")
        expect(FoodCatalog.search("雞胸").first?.name == "鸡胸肉", "A traditional alias ranks as an exact match")
        expect(FoodCatalog.search("生蘭花").contains { $0.name == "西兰花" }, "A single mistyped character can show a food to choose")
        expect(FoodCatalog.search("甜酸奶").isEmpty && FoodCatalog.search("奶茶").isEmpty,
               "Excluded foods do not produce eligible substitute search results")
        expect(FoodCatalog.search("").prefix(3).map(\.name) == ["土豆", "鸡蛋", "鸡胸肉"],
               "The unfiltered list starts with familiar foods")

        func item(_ name: String, _ grams: Int?, _ weight: FoodWeight = .prepared) -> PantryItem {
            PantryItem(name: name, grams: grams, weight: weight)
        }

        let ignored = [item("油炸鸡胸肉", 200), item("奶茶", 300), item("蛋糕", 100), item("剩白米饭", 200), item("没写做法的剩菜", 300)]
        expect(ignored.dropLast().allSatisfy { if case .excluded = $0.assessment { true } else { false } }, "Named exclusions are classified")
        expect(PantryPlanner.meals(baseline, remaining: ignored) == baseline, "Excluded and unclear foods never enter the menu")
        if case .suitable(let food, .prepared) = FoodCatalog.assess("剩的烤红薯") {
            expect(food.name == "红薯", "Cooked aliases keep the correct basis")
        } else {
            expect(false, "Recognize cooked leftovers")
        }

        let tomato = item("小番茄", 225)
        let salmon = item("鲑鱼（生重）", 180, .raw)
        let berries = item("蓝莓", nil)
        let state = PantryState(items: [tomato, salmon, berries] + ignored)
        let tuesday = monday.addingDays(1)
        let tuesdayMenu = DailyMeals.atHome(on: tuesday)
        let today = state.menu(for: tuesdayMenu, on: tuesday, today: tuesday, locations: MealLocations(isAway: false)).meals
        let portions = today.first.foods + today.second.foods
        let totalTomato = portions.filter { $0.pantryID == tomato.id }.compactMap(\.grams).reduce(0, +)
        expect(totalTomato == 225, "A measured leftover can be shared and never double-booked")
        expect(today.second.foods.contains { $0.pantryID == salmon.id && $0.weight == .raw && $0.name == "三文鱼" }, "Raw labels and recognized names appear in the meal")
        expect(portions.filter { $0.pantryID == berries.id }.count == 1, "Unweighed stock fills only one slot per day")
        expect(state.menu(for: tuesdayMenu, on: tuesday, today: tuesday, locations: MealLocations(isAway: true)).meals == tuesdayMenu, "Travel does not use home stock")
        expect(state.menu(for: baseline, on: monday, today: tuesday, locations: MealLocations(isAway: false)).meals == baseline, "Past dates do not promise current leftovers")

        var consumed = state
        expect(consumed.confirm(today.first, slot: .first, day: tuesday), "Confirming deducts measured stock")
        expect(!consumed.confirm(today.first, slot: .first, day: tuesday), "Repeating a confirmation cannot deduct twice")
        let updated = consumed.menu(for: tuesdayMenu, on: tuesday, today: tuesday, locations: MealLocations(isAway: false))
        expect(updated.meals.first == today.first && updated.confirmed == [.first], "Confirmed meal stays visible while the remaining meal recalculates")
        expect(consumed.items.first(where: { $0.id == tomato.id })?.grams == 75, "A confirmed first meal leaves the exact measured remainder")
        expect(consumed.undo(slot: .first, day: tuesday), "A confirmation can be undone")
        expect(consumed.items.first(where: { $0.id == tomato.id })?.grams == 225, "Undo restores stock")

        var stale = state
        stale.items.removeAll { $0.id == tomato.id }
        expect(!stale.confirm(today.first, slot: .first, day: tuesday) && stale.records.isEmpty,
               "An outdated meal does not record or partially deduct a missing ingredient")

        let substitute = [item("原味核桃", 500), item("豆腐", 500), item("西瓜", 500), item("芒果", 500), item("无糖酸奶", 500), item("熟香菇", 500), item("鳕鱼", 500, .raw), item("红薯", 500)]
        for day in monday.weekDays {
            let normal = DailyMeals.atHome(on: day)
            let original = PantryPlanner.nutrition(of: normal.first.foods + normal.second.foods)
            let adjusted = PantryPlanner.meals(normal, remaining: substitute)
            let foods = adjusted.first.foods + adjusted.second.foods
            let total = PantryPlanner.nutrition(of: foods)
            expect(total.energy <= original.energy + 25.01, "Substitutions stay within the original calorie band")
            expect(total.protein >= min(110, original.protein) - 0.01, "Substitutions keep the plan's protein floor")
            expect(foods.reduce(0) { $0 + ($1.pantryID == nil ? 0 : ($1.grams ?? 0)) } > 0, "Compatible leftovers enter the schedule")
        }

        do {
            let restored = try JSONDecoder().decode(PantryState.self, from: JSONEncoder().encode(consumed))
            expect(restored.items == consumed.items, "Pantry grams and weighing basis survive a restart")
        } catch {
            expect(false, "Pantry state serializes successfully")
        }
    }

    private static func checkMixedMealLocations(on monday: PlanDay) {
        let homeFirst = MealLocations(first: .home, second: .out)
        let outFirst = MealLocations(first: .out, second: .home)
        let allHome = MealLocations(isAway: false)
        let allOut = MealLocations(isAway: true)
        let coffee = CoffeePreferences(usual: CoffeeServing(choice: .latte))
        let profile = NutritionProfile(age: 43, heightCM: 167, weightKG: 73.6, goalWeightKG: 67.2,
                                       equation: .female, activity: .moderate, goal: .lose)
        guard let personal = try? PersonalMealPlan(profile: profile) else {
            expect(false, "Generate the synthetic personalized menu for mixed meals")
            return
        }
        let shake = PantryItem(name: RuofanShake.name, grams: 90, weight: .prepared)
        let chicken = PantryItem(name: "鸡胸肉", grams: 250, weight: .prepared)
        let cucumber = PantryItem(name: "黄瓜", grams: 350, weight: .prepared)
        let initial = PantryState(items: [shake, chicken, cucumber])
        func details(_ state: PantryState, _ locations: MealLocations, trip: Bool = false) -> DayDetails {
            let awayDays: Set<PlanDay> = trip ? [monday] : []
            let plan = TrainingPlan(awayDays: awayDays, indoorDays: []).week(containing: monday)[0]
            return DayDetails(plan: plan, today: monday, pantry: state, coffee: coffee, awayDays: awayDays,
                              personalMeals: personal, mealLocations: [monday.key: locations])
        }

        let lunch = details(initial, homeFirst)
        let diningOut = DailyMeals.diningOut(on: monday)
        expect(lunch.locations == homeFirst && lunch.menu.meals.first.usesRuofan && lunch.menu.meals.first.usesStock &&
               lunch.menu.meals.second == diningOut.second && !lunch.menu.meals.second.usesStock &&
               lunch.mealEstimate == nil && lunch.coffee.extraMilk == CoffeeServing.defaultMilkGrams,
               "An at-home first meal uses the shake and only weighed milk can be shared with coffee")
        expect(lunch.referenceMeals.first == personal.menus(on: monday).ruofan.first &&
               lunch.measurementGuide.contains("熟重") && lunch.measurementGuide.contains("餐盘"),
               "Mixed plans preserve personalized home portions and give both weighing and dining guidance")
        let dinner = details(initial, outFirst, trip: true)
        expect(dinner.plan.isAway && dinner.menu.meals.first == dinner.plan.meals.first &&
               dinner.menu.meals.second.usesStock && dinner.coffee.allocatedMilk == CoffeeServing.defaultMilkGrams &&
               !dinner.menu.meals.first.usesRuofan && dinner.referenceMeals.second == personal.menus(on: monday).regular.second,
               "A home dinner on a trip uses its personalized recipe and allows actual dinner milk for the latte")
        expect(!MealAlternatives.options(for: "鸡胸肉", in: .second, details: dinner, pantry: initial).choices.isEmpty &&
               MealAlternatives.options(for: "鸡胸肉", in: .first, details: dinner, pantry: initial).choices.isEmpty,
               "A trip allows ingredient swaps only for its at-home meal")
        expect(details(initial, allOut).menu.meals == diningOut && !details(initial, allOut).menu.usesStock &&
               details(initial, allHome, trip: true).menu.meals.first.usesRuofan &&
               Set((0..<4).map { DailyMeals.diningOut(on: monday.addingDays($0)).first.title }).count == 4,
               "Whole-day overrides retain the four rotating everyday dining options and normal home planning")

        var saved = initial
        let custom = Meal(title: "牛肉配土豆", foods: [FoodPortion("瘦牛肉", grams: 120), FoodPortion("土豆", grams: 200)])
        expect(saved.customize(custom, slot: .second, on: monday) &&
               details(saved, outFirst).menu.meals.second == custom &&
               details(saved, homeFirst).menu.meals.second == diningOut.second &&
               details(saved, homeFirst).menu.customized.isEmpty && details(saved, outFirst).menu.meals.second == custom,
               "A saved home replacement is dormant while dining out and restored when switching back")
        var history = initial
        expect(history.confirm(lunch.menu.meals.first, slot: .first, day: monday) &&
               history.items[0].grams == 0 && history.items[1].grams == 250 &&
               details(history, allOut).locations == homeFirst &&
               details(history, allOut).menu.meals.first == lunch.menu.meals.first &&
               history.confirm(diningOut.second, slot: .second, day: monday), "Confirmed home and dining records keep their original location")
        let recorded = details(history, allHome)
        expect(recorded.locations == homeFirst && recorded.menu.confirmed.count == 2 &&
               recorded.lateSnack?.intake == nil && recorded.lateSnack?.choices.isEmpty == false &&
               recorded.mealEstimate == nil && !recorded.menu.meals.second.usesStock &&
               history.undo(slot: .first, day: monday) && history.items[0].grams == 90 &&
               details(history, allOut).locations == allOut,
               "Only home portions deduct or restore inventory, and mixed records never invent a daily intake")

        // A travel day can consume home breakfast stock. An out breakfast on a home day must leave it for tomorrow.
        let toast = PantryItem(name: "全麦吐司", grams: 100, weight: .prepared)
        let tomorrow = monday.addingDays(1)
        func projected(_ location: MealLocations, trip: Bool) -> DayDetails {
            let awayDays: Set<PlanDay> = trip ? [monday] : []
            let plan = TrainingPlan(awayDays: awayDays, indoorDays: []).week(containing: tomorrow)[tomorrow.weekdayIndex]
            return DayDetails(plan: plan, today: monday, pantry: PantryState(items: [toast]), coffee: coffee,
                              awayDays: awayDays, mealLocations: [monday.key: location])
        }
        expect(!projected(homeFirst, trip: true).menu.usesStock && projected(outFirst, trip: false).menu.meals.first.usesStock,
               "Future home stock accounts for each intervening meal location independently of travel")
    }

    private static func checkRestocking(on monday: PlanDay) {
        let cucumber = PantryItem(name: "黄瓜", grams: 120, weight: .prepared)
        let chicken = PantryItem(name: "鸡胸肉", grams: 160, weight: .prepared)
        let toastName = FoodCatalog.wholeWheatToast.name
        var pantry = PantryState(items: [cucumber, chicken])
        let away = [monday.addingDays(2)]
        let training = TrainingPlan(awayDays: Set(away), indoorDays: [])
        func details(on day: PlanDay) -> DayDetails {
            let plan = training.week(containing: day)[day.weekdayIndex]
            return DayDetails(plan: plan, today: monday, pantry: pantry, coffee: CoffeePreferences(),
                              awayDays: training.awayDays)
        }
        let original = details(on: monday).menu.meals
        expect(original.second.foods.contains { $0.pantryID == cucumber.id } &&
               original.second.foods.contains { $0.pantryID == chicken.id },
               "Cucumber and chicken are used in the original meal")
        expect(pantry.confirm(original.second, slot: .second, day: monday), "Finishing the meal records the old stock")
        let afterConfirmation = details(on: monday).menu.meals
        expect(pantry.saveItem(name: toastName, grams: 400, weight: .prepared, editing: nil, on: monday),
               "Restocking a later ingredient succeeds")
        let toast = pantry.items.last!
        expect(toast.deferredLabel(on: monday) == "明天起排" && details(on: monday).menu.meals == afterConfirmation,
               "New stock does not change either meal on the already recorded day")

        let plannedGrams = (0...7).map { offset -> Int in
            let day = monday.addingDays(offset)
            let detail = details(on: day)
            let meals = detail.menu.meals
            let usesToast = meals.first.foods.filter { $0.pantryID == toast.id }
            expect(!meals.second.foods.contains { $0.name == toastName }, "Toast stays in the first meal")
            if !detail.plan.isAway && offset > 0 {
                let regular = detail.plan.meals.first.foods + detail.plan.meals.second.foods
                let base = PantryPlanner.nutrition(of: regular)
                let planned = PantryPlanner.nutrition(of: meals.first.foods + meals.second.foods)
                expect(planned.energy <= base.energy + 25.01 && planned.protein >= min(110, base.protein) - 0.01,
                       "Spread-out pantry substitutions stay within the nutrition requirements")
            }
            return usesToast.compactMap(\.grams).reduce(0, +)
        }
        expect(plannedGrams == [0, 100, 0, 100, 100, 100, 0, 0],
               "Four hundred grams spans four home days in full 100 g servings and skips the trip")
        expect(pantry.items.last?.grams == 400 && pantry.records.count == 1, "Forecasts never deduct actual stock")

        let tomorrow = monday.addingDays(1)
        let todayPage = LANPage.render(details(on: monday), week: training.week(containing: monday),
                                       pantry: pantry.items, path: "/test/")
        let tomorrowPage = LANPage.render(details(on: tomorrow), week: training.week(containing: tomorrow),
                                          pantry: pantry.items, path: "/test/")
        expect(todayPage.contains("库存从明天起排") && todayPage.contains("明天起排") &&
               tomorrowPage.contains("全麦吐司 <small class=\"pill stock\">库存</small></span><span>100 克"),
               "The phone displays the same start date and planned portion")
        let earlyToast = Meal(title: toastName, foods: [FoodPortion(toastName, grams: 100, pantryID: toast.id)])
        expect(!pantry.confirm(earlyToast, slot: .first, day: monday), "A stale confirmation cannot spend deferred stock")
        expect(pantry.confirm(details(on: tomorrow).menu.meals.first, slot: .first, day: tomorrow) &&
               pantry.items.last?.grams == 300, "Confirming a 100 g serving deducts exactly that amount")

        // A replacement chosen before shopping should start using matching stock when it arrives.
        var shopping = PantryState()
        let replacement = Meal(title: "牛肉", foods: [FoodPortion("瘦牛肉", grams: 120)])
        expect(shopping.customize(replacement, slot: .second, on: monday) &&
               shopping.saveItem(name: "瘦牛肉", grams: 200, weight: .raw, editing: nil, on: monday) &&
               shopping.saveItem(name: "瘦牛肉", grams: 80, weight: .prepared, editing: nil, on: monday),
               "Save a swap, then add the same food weighed in two different states")
        let cooked = shopping.items[1].id
        func shoppingMenu() -> DailyMeals {
            shopping.menu(for: .atHome(on: monday), on: monday, today: monday, locations: MealLocations(isAway: false)).meals
        }
        expect(shopping.setDeferred(true, for: cooked, on: monday) && shoppingMenu().second == replacement &&
               shopping.setDeferred(false, for: cooked, on: monday),
               "A custom cooked portion cannot spend deferred stock or treat raw weight as cooked")
        let matched = shoppingMenu().second
        expect(matched.foods == [FoodPortion("瘦牛肉", grams: 80, pantryID: cooked), FoodPortion("瘦牛肉", grams: 40)] &&
               shopping.confirm(matched, slot: .second, day: monday) &&
               shopping.items.map(\.grams) == [200, 0] && shopping.undo(slot: .second, day: monday) &&
               shopping.items.map(\.grams) == [200, 80],
               "A custom meal binds new stock, deducts its actual portion and restores that portion on undo")

        let largeBag = PantryItem(name: toastName, grams: 2000, weight: .prepared)
        let stocked = PantryState(items: [largeBag])
        let allHome = TrainingPlan(awayDays: [], indoorDays: [])
        func preview(_ days: Int) -> DayDetails {
            let day = monday.addingDays(days)
            let plan = allHome.week(containing: day)[day.weekdayIndex]
            return DayDetails(plan: plan, today: monday, pantry: stocked, coffee: CoffeePreferences())
        }
        expect(preview(14).menu.usesStock && !preview(15).menu.usesStock &&
               preview(42).measurementGuide.contains("14 天") && !preview(366).menu.usesStock &&
               stocked.items[0].grams == 2000 && stocked.records.isEmpty,
               "Dates beyond the inventory forecast show a regular meal and explain the horizon without spending real stock")

        let tomato = PantryItem(name: "番茄", grams: 225, weight: .prepared)
        var refills = PantryState(items: [tomato, cucumber])
        expect(refills.markUsedUp(cucumber.id, on: monday) &&
               refills.saveItem(name: "小番茄", grams: 75, weight: .prepared, editing: nil, on: monday) &&
               refills.items[0].id == tomato.id && refills.items[0].grams == 300 &&
               refills.items[0].available(on: monday)?.grams == 225 &&
               refills.items[0].available(on: tomorrow)?.grams == 300,
               "Adding a measured refill preserves the old grams and defers only the new grams")
        expect(!refills.saveItem(name: "番茄", grams: nil, weight: .prepared, editing: nil, on: monday) &&
               !refills.saveItem(name: "番茄", grams: 50, weight: .prepared, editing: cucumber.id, on: monday) &&
               refills.items.count == 2 && refills.items[0].grams == 300,
               "An ambiguous unweighed addition or a colliding rename cannot overwrite inventory")
        let eggs = PantryItem(name: "鸡蛋", grams: 70, weight: .prepared)
        let eggMeal = PantryPlanner.meals(DailyMeals.atHome(on: tomorrow), remaining: [eggs]).first
        expect(eggMeal.foods.filter { $0.name == eggs.name }.allSatisfy { $0.grams == 50 } &&
               eggMeal.foods.contains(FoodPortion(eggs.name, grams: 50, pantryID: eggs.id)),
               "A partial egg inventory supplies whole portions, leaving the remainder available")
        var partial = PantryState(items: [tomato])
        let baseline = DailyMeals.atHome(on: tomorrow)
        let first = partial.menu(for: baseline, on: tomorrow, today: tomorrow, locations: MealLocations(isAway: false)).meals.first
        expect(partial.confirm(first, slot: .first, day: tomorrow) && partial.items[0].grams == 75,
               "A used ingredient can have a measured remainder")
        expect(partial.saveItem(name: "小番茄", grams: 175, weight: .prepared, editing: tomato.id, on: tomorrow) &&
               partial.items[0].available(on: tomorrow)?.grams == 75 &&
               partial.items[0].deferredLabel(on: tomorrow) == "100 克从明天起排",
               "A refill of the same ingredient leaves the older portion available")
        expect(partial.undo(slot: .first, day: tomorrow) &&
               partial.items[0].available(on: tomorrow)?.grams == 225 &&
               partial.items[0].grams == 325, "Undo restores the original grams while keeping the newer portion deferred")

        var held = PantryState(items: [tomato])
        let serving = Meal(title: tomato.name, foods: [FoodPortion(tomato.name, grams: 100, pantryID: tomato.id)])
        expect(held.confirm(serving, slot: .first, day: monday) && held.setDeferred(true, for: tomato.id, on: monday) &&
               held.undo(slot: .first, day: monday) && held.availableItems(on: monday).isEmpty &&
               held.availableItems(on: tomorrow).first?.grams == 225,
               "Undoing a meal honors a manual hold on the entire item through its chosen start date")

        var snackHistory = PantryState(items: [tomato])
        let meals = DailyMeals.atHome(on: monday)
        let snack = LateSnack(title: tomato.name, foods: serving.foods)
        expect(snackHistory.confirm(meals.first, slot: .first, day: monday) &&
               snackHistory.confirm(meals.second, slot: .second, day: monday) &&
               snackHistory.recordLateSnack(snack, on: monday) &&
               snackHistory.setDeferred(true, for: tomato.id, on: tomorrow),
               "Record yesterday's weighed snack and defer the remaining item today")
        if let data = try? JSONEncoder().encode(snackHistory),
           var reopened = try? JSONDecoder().decode(PantryState.self, from: data) {
            expect(reopened.undoLateSnack(on: monday) && reopened.availableItems(on: tomorrow).isEmpty &&
                   reopened.availableItems(on: tomorrow.addingDays(1)).first?.grams == 225 &&
                   reopened.records.count == 2 && reopened.lateSnack(on: monday) == nil,
                   "Undo after a relaunch respects a later manual hold and preserves the two confirmed meals")
        } else { expect(false, "The deferred item and snack history survive a relaunch") }

        var manual = PantryState(items: [cucumber])
        expect(manual.markUsedUp(cucumber.id, on: monday) && manual.items[0].grams == 0, "Stock can be marked used up by hand")
        expect(manual.saveItem(name: RuofanShake.name, grams: 90, weight: .prepared, editing: nil, on: monday),
               "Manual completion defers newly recorded shake powder too")
        expect(manual.saveItem(name: "奶茶", grams: 400, weight: .prepared, editing: nil, on: monday) &&
               !manual.items.last!.canBePlanned, "Unsuitable food stays out of the forecast")
        let home = DailyMeals.atHome(on: monday)
        expect(!manual.menu(for: home, on: monday, today: monday, locations: MealLocations(isAway: false)).meals.first.usesRuofan &&
               manual.menu(for: baseline, on: tomorrow, today: monday, locations: MealLocations(isAway: false)).meals.first.usesRuofan,
               "A full shake serving is considered only after its activation date")

        var migratedStock = PantryState(items: [PantryItem(name: toastName, grams: 400, weight: .prepared)])
        let legacyToast = migratedStock.items[0].id
        expect(migratedStock.setDeferred(true, for: legacyToast, on: monday) &&
               migratedStock.items[0].available(on: monday) == nil,
               "An item recorded before the update can be moved to tomorrow")
        expect(migratedStock.saveItem(name: toastName, grams: 100, weight: .prepared, editing: nil, on: monday) &&
               migratedStock.items[0].available(on: monday) == nil && migratedStock.items[0].grams == 500,
               "A refill of manually deferred stock also respects its selected start date")
        expect(migratedStock.setDeferred(false, for: legacyToast, on: monday) &&
               migratedStock.items[0].available(on: monday)?.grams == 500,
               "The user can restore an item's eligibility")

        do {
            let saved = try JSONDecoder().decode(PantryState.self, from: JSONEncoder().encode(manual))
            expect(saved.newStockStartsTomorrow(on: monday) && saved.items == manual.items,
                   "The cutoff and deferred quantities survive a relaunch")
            let legacy = try JSONDecoder().decode(PantryState.self, from: Data(#"{"items":[],"records":[]}"#.utf8))
            expect(!legacy.newStockStartsTomorrow(on: monday), "Version 1.4 stock records load without a cutoff field")
        } catch {
            expect(false, "Pantry history and scheduling dates serialize successfully")
        }
    }

    private static func day(_ key: String) -> PlanDay { PlanDay(key: key)! }

    private static func strengthDays(in week: [DayPlan]) -> [Int] {
        week.indices.filter { week[$0].workout.kind == .strength }
    }

    private static func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
        if !condition() {
            FileHandle.standardError.write(Data("Failed: \(message)\n".utf8))
            exit(1)
        }
    }
}
