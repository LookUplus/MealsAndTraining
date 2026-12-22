import SwiftUI

struct DayDetailView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let details: DayDetails
    let coffee: CoffeeCard
    let managePantry: () -> Void
    let editGoals: () -> Void
    let setWeather: (WorkoutWeather) -> Void
    let setMealLocation: (MealLocation, MealSlot) -> Void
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
                VStack(alignment: .leading, spacing: 16) {
                    header(scroll: scroll)

                    WorkoutCard(plan: plan, setWeather: setWeather)

                    VStack(alignment: .leading, spacing: 12) {
                        coffee
                        if details.locations.first == .home && plan.day >= details.today && !menu.confirmed.contains(.first) {
                            Divider()
                            ruofanToggle
                        }
                    }
                    .padding(18)
                    .plannerSurface()

                    VStack(alignment: .leading, spacing: 12) {
                        mealHeading
                        if let note = details.stockNote, !details.locations.allOut { stockNote(note) }
                        ViewThatFits(in: .horizontal) {
                            HStack(alignment: .top, spacing: 14) { meals }
                                .fixedSize(horizontal: false, vertical: true)
                            VStack(spacing: 14) { meals }
                        }
                        measurementGuide
                    }
                    .id(Section.meals)

                    if let snack = details.lateSnack {
                        LateSnackCard(plan: snack, record: recordLateSnack, undo: undoLateSnack)
                            .id(Section.lateSnack)
                    }
                }
                .frame(maxWidth: 930, alignment: .leading)
                .padding(.horizontal, 26)
                .padding(.vertical, 22)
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
        HStack(spacing: 10) {
            PlannerSectionTitle(plan.day > details.today ? "两餐计划" : "两餐记录",
                                icon: "fork.knife", subtitle: mealSummary)
            Spacer(minLength: 0)
            if plan.day >= details.today, !details.locations.allOut, menu.confirmed.count < 2 {
                Button(action: editGoals) {
                    Label("饮食目标", systemImage: "target")
                }
                .plannerButton()
                .controlSize(.small)
                .help("查看或调整在家餐的能量和蛋白质目标")
            }
            if plan.day <= details.today {
                Label("\(menu.confirmed.count)/2 餐已确认",
                      systemImage: menu.confirmed.count == 2 ? "checkmark.circle.fill" : "circle.dotted")
                    .font(.system(size: 12, weight: .medium).monospacedDigit())
                    .foregroundStyle(menu.confirmed.count == 2 ? Theme.accentInk : Theme.muted)
                    .fixedSize()
            }
        }
        .padding(.horizontal, 2)
        .padding(.top, 6)
    }

    private var mealSummary: String? {
        if details.locations.allOut { return "外食按餐盘估份，不扣家里库存。" }
        if details.locations.isMixed { return "在家餐按克数计算，外食按份量估计，暂不合计全天热量。" }
        if let targets = details.mealTargets {
            guard let estimate = details.mealEstimate else { return targets.summary }
            return "\(targets.summary)\n两餐约 \(estimate.roundedCalories) 大卡 · 蛋白质 \(estimate.roundedProtein) 克"
        }
        if plan.day < details.today || menu.confirmed.count == 2 { return nil }
        return "当前使用示例份量。设置饮食目标后，可按个人需要排餐。"
    }

    private var measurementGuide: some View {
        Label {
            Text(details.locations.isMixed ? details.homeGuide : details.measurementGuide)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: details.locations.allOut ? "fork.knife" : "scalemass")
                .accessibilityHidden(true)
        }
        .font(.system(size: 12))
        .foregroundStyle(Theme.muted)
    }

    private func header(scroll: ScrollViewProxy) -> some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 8) {
                    Text(isToday ? "今天 · \(plan.day.weekdayTitle)" : plan.day.weekdayTitle)
                    if plan.isAway { Label("出门在外", systemImage: "suitcase.rolling") }
                    if plan.isSick { Label("休息", systemImage: "cross.fill") }
                }
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Theme.muted)
                Text(plan.day.year == details.today.year ? plan.day.dateTitle : "\(plan.day.year)年\(plan.day.dateTitle)")
                    .font(.system(size: 35, weight: .bold).monospacedDigit())
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .accessibilityAddTraits(.isHeader)
                HStack(spacing: 8) {
                    jumpButton("查看两餐", icon: "fork.knife", target: .meals, scroll: scroll)
                    if details.lateSnack != nil {
                        jumpButton("\(LateSnackPlan.timeLabel) 加餐", icon: "moon.stars", target: .lateSnack, scroll: scroll)
                    }
                }
            }
            Spacer(minLength: 0)
            VStack(spacing: 9) {
                ForEach(MealSlot.allCases) { slot in locationRow(slot) }
            }
            .padding(.horizontal, 15)
            .padding(.vertical, 13)
            .frame(width: 270)
            .plannerSurface()
            .accessibilityElement(children: .contain)
            .accessibilityLabel("用餐地点")
        }
    }

    private func locationRow(_ slot: MealSlot) -> some View {
        let location = details.locations[slot]
        let confirmed = menu.confirmed.contains(slot)
        return HStack(spacing: 8) {
            Label(slot.title, systemImage: slot == .first ? "sun.max" : "sunset")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.ink)
                .fixedSize()
            Spacer(minLength: 0)
            if confirmed || plan.day < details.today {
                if confirmed {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(Theme.accentInk)
                        .accessibilityLabel("已确认")
                }
                Label(location.title, systemImage: location.icon)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.muted)
                    .frame(height: 24)
                    .help(confirmed && isToday ? "在餐单中撤销记录后可更改地点。" : "当日用餐地点")
            } else {
                Picker("\(slot.title)用餐地点", selection: Binding(
                    get: { location }, set: { setMealLocation($0, slot) }
                )) {
                    ForEach(MealLocation.allCases) { option in
                        Text(option.title).tag(option)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .fixedSize()
                .help("只更改\(slot.title)的餐单，保留当天训练。")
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
        Button(action: managePantry) {
            HStack {
                Label(note, systemImage: "calendar.badge.clock")
                Spacer()
                Text("家里食材")
                Image(systemName: "chevron.right")
            }
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(Theme.accentInk)
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(Theme.accentWash, in: RoundedRectangle(cornerRadius: 10))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("管理库存和排餐日期")
    }

    private var ruofanToggle: some View {
        Toggle(isOn: Binding(get: { menu.meals.first.usesRuofan }, set: { setRuofan($0) })) {
            HStack(spacing: 12) {
                PlannerIcon("takeoutbag.and.cup.and.straw")
                VStack(alignment: .leading, spacing: 3) {
                    Text("第一餐用若饭代餐")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Theme.ink)
                    Text(menu.customized.contains(.first) ? "切换代餐会重新安排第一餐。" : RuofanShake.variant)
                        .font(.caption)
                        .foregroundStyle(Theme.muted)
                }
                Spacer()
            }
        }
        .toggleStyle(.switch)
        .controlSize(.small)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var meals: some View {
        mealCard(.first)
        mealCard(.second)
    }

    private func mealCard(_ slot: MealSlot) -> some View {
        let meal = menu.meals[slot]
        let location = details.locations[slot]
        let canSwap = isToday && location == .home && !menu.confirmed.contains(slot) &&
            !MealAlternatives.ingredients(in: meal).isEmpty
        return MealCard(meal: meal, slot: slot, location: location,
                        guide: details.locations.isMixed && location == .out ? DayDetails.diningOutGuide : nil,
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
    @Environment(\.openSettings) private var openSettings
    let plan: DayPlan
    let setWeather: (WorkoutWeather) -> Void

    @State private var showsWeather = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                PlannerSectionTitle(plan.workout.title, icon: plan.isSick ? "cross.fill" : plan.workout.icon,
                                    subtitle: plan.workout.detail)
                Spacer(minLength: 12)
                if let minutes = plan.workout.minutes {
                    VStack(alignment: .trailing, spacing: 4) {
                        Text("\(minutes) 分钟")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Theme.accentInk)
                        if !plan.isAway {
                            Text(WorkoutSchedule.hours)
                                .font(.callout)
                                .foregroundStyle(Theme.muted)
                        }
                    }
                    .monospacedDigit()
                    .fixedSize()
                }
            }

            if let note = plan.weatherNote {
                Label(note, systemImage: "house")
                    .font(.callout.weight(.medium))
                    .foregroundStyle(Theme.accentInk)
            }

            if plan.hasIndoorOption, let forecast = plan.forecast {
                HStack(spacing: 9) {
                    Label(forecast.summary, systemImage: "cloud.sun")
                    Link("Open-Meteo", destination: OpenMeteo.sourceURL).underline()
                }
                .font(.callout)
                .foregroundStyle(Theme.muted)
            } else if plan.hasIndoorOption && plan.day >= .today && plan.weather.temperature == nil && !plan.weather.isRaining {
                HStack(spacing: 8) {
                    Label("晚间预报待更新", systemImage: "cloud.sun")
                        .foregroundStyle(Theme.muted)
                    Button("天气与通知") { openSettings() }
                        .buttonStyle(.link)
                        .help("设置预报位置或刷新天气")
                }
                .font(.callout)
            }

            if plan.workout.lessonURL != nil || plan.hasIndoorOption {
                HStack(spacing: 10) {
                    if let lessonURL = plan.workout.lessonURL {
                        Link(destination: lessonURL) {
                            Label("查看 Fitness+ 课程", systemImage: "arrow.up.right")
                        }
                        .plannerButton()
                    }
                    if plan.hasIndoorOption {
                        Button { showsWeather = true } label: {
                            Label("手动调整天气", systemImage: "cloud.sun")
                        }
                        .plannerButton()
                        .popover(isPresented: $showsWeather, arrowEdge: .bottom) {
                            let manual = plan.forecast == nil ? plan.weather : WorkoutWeather(isRaining: false, temperature: nil)
                            WorkoutWeatherEditor(weather: manual) { weather in
                                setWeather(weather)
                                showsWeather = false
                            }
                        }
                    }
                }
                .controlSize(.small)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .plannerSurface()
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
            PlannerSectionTitle("天气调整", icon: "cloud.sun")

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

private enum MealAction {
    case confirm(() -> Void)
    case confirmed(undo: (() -> Void)?)
}

private struct MealCard: View {
    let meal: Meal
    let slot: MealSlot
    let location: MealLocation
    let guide: String?
    let coffeeMilk: [String: Int]
    let mealAction: MealAction?
    let swapFood: (() -> Void)?

    private var slotTitle: String { slot.title }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 9) {
                PlannerIcon(location.icon)
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(slotTitle) · \(location.title)")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Theme.ink)
                    Text(location == .out ? "按餐盘估份" : (slot == .first ? "12:00–13:00" : "17:00 左右"))
                        .font(.system(size: 12).monospacedDigit())
                        .foregroundStyle(Theme.muted)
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

            if let guide {
                Text(guide)
                    .font(.callout)
                    .lineSpacing(2)
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.canvas, in: RoundedRectangle(cornerRadius: 10))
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

            Spacer(minLength: 0)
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
        .frame(minWidth: 300, maxWidth: .infinity, alignment: .topLeading)
        .plannerSurface()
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
