import SwiftUI

struct DayDetailView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let details: DayDetails
    let coffee: CoffeeCard
    let setWeather: (WorkoutWeather) -> Void
    let setRuofan: (Bool) -> Void
    let confirmMeal: (MealSlot) -> Void
    let undoMeal: (MealSlot) -> Void
    let mealAlternatives: (String, MealSlot) -> MealAlternatives
    let applyMealAlternative: (String, MealAlternative, MealSlot) -> Bool
    let restoreMeal: (MealSlot) -> Bool
    let recordLateSnack: (LateSnack) -> Void
    let undoLateSnack: () -> Void

    private enum Section { case meals, lateSnack }
    @State private var swapMeal: MealSlot?

    private var plan: DayPlan { details.plan }
    private var menu: PantryMenu { details.menu }
    private var isToday: Bool { plan.day == details.today }

    var body: some View {
        ScrollViewReader { scroll in
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    header(scroll: scroll)

                    WorkoutCard(plan: plan, setWeather: setWeather)

                    coffee

                    if !plan.isAway { ruofanToggle }

                    VStack(alignment: .leading, spacing: 11) {
                        mealHeading
                        if details.mealTargets != nil || (!plan.isAway && plan.day >= details.today) { mealNutrition }
                        if let note = details.stockNote { stockNote(note) }
                        ViewThatFits(in: .horizontal) {
                            HStack(alignment: .top, spacing: 14) { meals }
                            VStack(spacing: 14) { meals }
                        }
                    }
                    .id(Section.meals)

                    if let snack = details.lateSnack {
                        LateSnackCard(plan: snack, record: recordLateSnack, undo: undoLateSnack)
                            .id(Section.lateSnack)
                    }

                    measurementGuide
                }
                .frame(maxWidth: 930, alignment: .leading)
                .padding(.horizontal, 32)
                .padding(.vertical, 27)
                .frame(maxWidth: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.canvas)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(plan.day.dateTitle)的饮食与训练")
        .sheet(item: $swapMeal) { slot in
            MealSwapView(ingredients: MealAlternatives.ingredients(in: menu.meals[slot]),
                         canRestore: menu.customized.contains(slot),
                         alternatives: { mealAlternatives($0, slot) },
                         apply: { applyMealAlternative($0, $1, slot) },
                         restore: { restoreMeal(slot) })
        }
    }

    private var mealHeading: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("两餐记录")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                    .accessibilityAddTraits(.isHeader)

                if details.lateSnack != nil {
                    HStack(spacing: 5) {
                        ForEach(MealSlot.allCases, id: \.self) { slot in
                            let done = menu.confirmed.contains(slot)
                            Image(systemName: done ? "checkmark.circle.fill" : "circle.dotted")
                                .foregroundStyle(done ? Theme.accentInk : Theme.muted)
                                .accessibilityHidden(true)
                        }
                        Text("\(menu.confirmed.count)/\(MealSlot.allCases.count) 餐已确认")
                            .foregroundStyle(Theme.muted)
                            .monospacedDigit()
                    }
                    .font(.system(size: 12, weight: .medium))
                    .accessibilityElement(children: .combine)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 2)
    }

    private var measurementGuide: some View {
        Label {
            Text(details.measurementGuide)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: plan.isAway ? "fork.knife" : "scalemass")
                .accessibilityHidden(true)
        }
        .font(.system(size: 12))
        .foregroundStyle(Theme.muted)
    }

    @ViewBuilder
    private var mealNutrition: some View {
        if let targets = details.mealTargets {
            VStack(alignment: .leading, spacing: 4) {
                Text(targets.summary)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                if menu.recordedSnackBudget != nil {
                    Text("两餐均已确认，加餐沿用这一天的饮食目标。")
                        .font(.caption)
                        .foregroundStyle(Theme.muted)
                }
                if let estimate = details.mealEstimate {
                    Text("这两餐约 \(estimate.roundedCalories) 大卡 · 蛋白质约 \(estimate.roundedProtein) 克")
                        .font(.caption)
                        .foregroundStyle(Theme.muted)
                } else {
                    Text("有餐食按份数记录，两餐总量暂时无法估算。")
                        .font(.caption)
                        .foregroundStyle(Theme.muted)
                }
            }
        } else {
            Text(menu.confirmed.count == MealSlot.allCases.count
                 ? "当天两餐按示例份量记录。" : "当前为示例份量。可在「饮食目标」中启用个性化排餐。")
                .font(.caption)
                .foregroundStyle(Theme.muted)
        }
    }

    private func header(scroll: ScrollViewProxy) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .lastTextBaseline, spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(isToday ? "今天 · \(plan.day.weekdayTitle)" : plan.day.weekdayTitle)
                        .foregroundStyle(Theme.muted)
                        .font(.system(size: 14, weight: .medium))
                    Text(plan.day.year == details.today.year ? plan.day.dateTitle : "\(plan.day.year)年\(plan.day.dateTitle)")
                        .font(.system(size: 43, weight: .semibold).monospacedDigit())
                        .foregroundStyle(Theme.ink)
                        .accessibilityAddTraits(.isHeader)
                }
                Spacer(minLength: 12)
                Label(plan.isAway ? "出门在外" : "在家", systemImage: plan.isAway ? "suitcase.rolling" : "house")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(plan.isAway ? Theme.accentInk : Theme.muted)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6)
                    .background(plan.isAway ? Theme.accentWash : Theme.neutralWash, in: Capsule())
            }
            HStack(spacing: 10) {
                jumpButton("查看两餐", icon: "fork.knife", target: .meals, scroll: scroll)
                if details.lateSnack != nil {
                    jumpButton("\(LateSnackPlan.timeLabel) 加餐", icon: "moon.stars", target: .lateSnack, scroll: scroll)
                }
            }
        }
    }

    private func jumpButton(_ title: String, icon: String, target: Section, scroll: ScrollViewProxy) -> some View {
        Button {
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.24)) {
                scroll.scrollTo(target, anchor: .top)
            }
        } label: {
            Label(title, systemImage: icon)
        }
        .plannerButton()
        .controlSize(.small)
    }

    private func stockNote(_ note: String) -> some View {
        Label(note, systemImage: "calendar.badge.clock")
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(Theme.accentInk)
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.accentWash, in: RoundedRectangle(cornerRadius: 10))
    }

    private var ruofanToggle: some View {
        let recorded = menu.confirmed.contains(.first)
        return Toggle(isOn: Binding(get: { menu.meals.first.usesRuofan }, set: { setRuofan($0) })) {
            VStack(alignment: .leading, spacing: 3) {
                Text("第一餐用若饭代餐")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                Text(recorded ? "第一餐已确认。" : (menu.customized.contains(.first)
                     ? "切换代餐会重新安排第一餐。" : RuofanShake.variant))
                    .font(.caption)
                    .foregroundStyle(Theme.muted)
            }
        }
        .toggleStyle(.switch)
        .controlSize(.small)
        .disabled(recorded)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.line, lineWidth: 1).allowsHitTesting(false)
        }
    }

    @ViewBuilder
    private var meals: some View {
        mealCard(.first)
        mealCard(.second)
    }

    private func mealCard(_ slot: MealSlot) -> some View {
        let meal = menu.meals[slot]
        let canSwap = isToday && !plan.isAway && !menu.confirmed.contains(slot) &&
            !MealAlternatives.ingredients(in: meal).isEmpty
        return MealCard(meal: meal, isFirst: slot == .first, isAway: plan.isAway,
                        coffeeMilk: coffee.plan.milkFromMeals[slot] ?? [:], mealAction: mealAction(for: slot),
                        swapFood: canSwap ? { swapMeal = slot } : nil)
    }

    private func mealAction(for slot: MealSlot) -> MealAction? {
        if menu.confirmed.contains(slot) {
            return .confirmed(undo: isToday ? { undoMeal(slot) } : nil)
        }
        if isToday {
            return .confirm { confirmMeal(slot) }
        }
        return nil
    }
}

private struct WorkoutCard: View {
    let plan: DayPlan
    let setWeather: (WorkoutWeather) -> Void

    @State private var showsWeather = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: plan.workout.icon)
                    .font(.system(size: 23, weight: .medium))
                    .foregroundStyle(Theme.accent)
                    .frame(width: 49, height: 49)
                    .background(.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 13))
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 6) {
                    Text(plan.isAway || plan.workout.kind == .rest ? "运动" : "运动 · \(WorkoutSchedule.hours)")
                        .font(.system(size: 12, weight: .medium).monospacedDigit())
                        .foregroundStyle(Theme.workoutMuted)

                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(plan.workout.title)
                            .font(.system(size: 26, weight: .semibold))
                            .accessibilityAddTraits(.isHeader)
                        if let minutes = plan.workout.minutes {
                            Text("\(minutes) 分钟")
                                .font(.system(size: 14, weight: .medium).monospacedDigit())
                                .foregroundStyle(Theme.workoutMuted)
                        }
                    }

                    Text(plan.workout.detail)
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.workoutMuted)
                        .lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)

                    if let note = plan.weatherNote {
                        Label(note, systemImage: "house")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Theme.workoutMuted)
                    }

                    if plan.hasIndoorOption, let forecast = plan.forecast {
                        HStack(spacing: 9) {
                            Text(forecast.summary)
                            Link("Open-Meteo", destination: OpenMeteo.sourceURL)
                                .underline()
                        }
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.workoutMuted)
                    } else if plan.hasIndoorOption && plan.day >= .today && plan.weather.temperature == nil
                                && !plan.weather.isRaining {
                        Text("晚间预报待更新，可在「天气与通知」里选择位置。")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.workoutMuted)
                    }
                }
                Spacer(minLength: 0)
            }

            if let lessonURL = plan.workout.lessonURL {
                Link(destination: lessonURL) {
                    Label("查看 Fitness+ 课程", systemImage: "arrow.up.right")
                }
                .buttonStyle(WorkoutActionStyle())
                .padding(.leading, 63)
            }
            if plan.hasIndoorOption {
                Button {
                    showsWeather = true
                } label: {
                    Label("手动调整天气", systemImage: "cloud.sun")
                }
                .buttonStyle(WorkoutActionStyle())
                .padding(.leading, 63)
                .popover(isPresented: $showsWeather, arrowEdge: .bottom) {
                    let manual = plan.forecast == nil ? plan.weather : WorkoutWeather(isRaining: false, temperature: nil)
                    WorkoutWeatherEditor(weather: manual) { weather in
                        setWeather(weather)
                        showsWeather = false
                    }
                }
            }
        }
        .foregroundStyle(.white)
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.workoutGradient, in: RoundedRectangle(cornerRadius: 17))
    }
}

private struct WorkoutWeatherEditor: View {
    @State private var isRaining: Bool
    @State private var temperatureText: String
    let apply: (WorkoutWeather) -> Void

    init(weather: WorkoutWeather, apply: @escaping (WorkoutWeather) -> Void) {
        _isRaining = State(initialValue: weather.isRaining)
        _temperatureText = State(initialValue: weather.temperatureText ?? "")
        self.apply = apply
    }

    private var input: String {
        temperatureText.folding(options: .widthInsensitive, locale: Locale(identifier: "zh_CN"))
            .replacingOccurrences(of: "−", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var weather: WorkoutWeather { WorkoutWeather(isRaining: isRaining, temperature: Double(input)) }

    var body: some View {
        let validTemperature = input.isEmpty || weather.temperature != nil
        VStack(alignment: .leading, spacing: 12) {
            Text("天气调整")
                .font(.headline)
                .foregroundStyle(Theme.ink)
                .accessibilityAddTraits(.isHeader)

            Toggle("下雨", isOn: $isRaining)
            HStack(spacing: 8) {
                Text("户外气温")
                TextField("可留空", text: $temperatureText)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 90)
                    .accessibilityLabel("户外气温")
                Text("°C").foregroundStyle(Theme.muted)
            }
            Text(validTemperature ? "下雨或低于 10°C 时，换成 Apple Fitness+。" : "请输入有效的摄氏温度。")
                .font(.caption)
                .foregroundStyle(validTemperature ? Theme.muted : Theme.accentInk)
                .fixedSize(horizontal: false, vertical: true)

            HStack {
                Button("恢复自动预报") { apply(WorkoutWeather(isRaining: false, temperature: nil)) }
                    .plannerButton()
                Spacer()
                Button("应用") { apply(weather) }
                    .plannerButton(prominent: true)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!validTemperature)
            }
        }
        .padding(17)
        .frame(width: 295)
        .background(Theme.canvas)
    }
}

private struct WorkoutActionStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(.white.opacity(configuration.isPressed ? 0.24 : 0.13), in: Capsule())
    }
}

private enum MealAction {
    case confirm(() -> Void)
    case confirmed(undo: (() -> Void)?)
}

private struct MealCard: View {
    let meal: Meal
    let isFirst: Bool
    let isAway: Bool
    let coffeeMilk: [String: Int]
    let mealAction: MealAction?
    let swapFood: (() -> Void)?

    private var slotTitle: String { isFirst ? "第一餐" : "第二餐" }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 9) {
                Image(systemName: isFirst ? "sun.max" : "fork.knife")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(isFirst ? Theme.accentInk : Theme.muted)
                    .frame(width: 34, height: 34)
                    .background(isFirst ? Theme.accentWash : Theme.neutralWash,
                                in: RoundedRectangle(cornerRadius: 9))
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 3) {
                    Text(slotTitle)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.ink)
                    if !isAway {
                        Text(isFirst ? "12:00–13:00" : "17:00 左右")
                            .font(.system(size: 12).monospacedDigit())
                            .foregroundStyle(Theme.muted)
                    }
                }

                Spacer(minLength: 4)

                if let swapFood {
                    Button("换食材", action: swapFood)
                        .plannerButton()
                        .controlSize(.small)
                        .accessibilityLabel("\(slotTitle)换食材")
                }
            }

            Text(meal.title)
                .font(.system(size: 21, weight: .semibold))
                .foregroundStyle(Theme.ink)
                .accessibilityAddTraits(.isHeader)

            if let estimate = meal.measuredNutrition {
                Text("约 \(estimate.roundedCalories) 大卡 · 蛋白质 \(estimate.roundedProtein) 克")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(Theme.muted)
            }

            VStack(spacing: 0) {
                ForEach(meal.foods) { food in
                    Rectangle().fill(Theme.line).frame(height: 1)
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(food.name)
                            .fontWeight(.medium)
                            .foregroundStyle(Theme.ink)
                        if food.pantryID != nil {
                            Text("库存")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(Theme.accentInk)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(Theme.accentWash, in: Capsule())
                                .fixedSize(horizontal: true, vertical: false)
                        }
                        Spacer(minLength: 0)
                        amount(for: food)
                            .monospacedDigit()
                            .foregroundStyle(Theme.muted)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .font(.system(size: 13))
                    .padding(.vertical, 7)
                    .accessibilityElement(children: .combine)
                }
            }

            if meal.usesRuofan {
                VStack(alignment: .leading, spacing: 5) {
                    Text(RuofanShake.preparation).fontWeight(.medium)
                    Text(RuofanShake.nutrition)
                    Text(RuofanShake.otherNutrition)
                }
                .font(.caption)
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
                .background(Theme.accentWash, in: RoundedRectangle(cornerRadius: 9))
            }

            if let mealAction {
                switch mealAction {
                case .confirm(let action):
                    let includesLatte = meal.foods.contains { $0.pantryID != nil && coffeeMilk[$0.id] != nil }
                    Button(action: action) {
                        Label(includesLatte ? "确认吃完（含拿铁用量）" : "确认吃完", systemImage: "checkmark")
                    }
                    .plannerButton()
                    .accessibilityLabel("确认\(slotTitle)吃完")
                    .help(meal.usesStock ? "记录这餐并扣减已称重的库存。" : "按这餐显示的食物和份量记录。")
                case .confirmed(let undo):
                    HStack(spacing: 10) {
                        Label("已确认吃完", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(Theme.accentInk)
                        if let undo {
                            Button("撤销", action: undo)
                                .buttonStyle(.borderless)
                                .accessibilityLabel("撤销\(slotTitle)的用餐记录")
                        }
                    }
                    .font(.system(size: 12, weight: .medium))
                }
            }
        }
        .padding(18)
        .frame(minWidth: 300, maxWidth: .infinity, minHeight: isAway ? 250 : 336, alignment: .topLeading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 16))
        .overlay {
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(Theme.line, lineWidth: 1)
                .allowsHitTesting(false)
        }
    }

    @ViewBuilder
    private func amount(for food: FoodPortion) -> some View {
        if let used = coffeeMilk[food.id], let grams = food.grams {
            VStack(alignment: .trailing, spacing: 2) {
                if grams > used { Text("随餐 \(grams - used) 克") }
                Text("拿铁用 \(used) 克")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.accentInk)
            }
        } else {
            Text(food.amount)
        }
    }
}
