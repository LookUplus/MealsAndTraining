import AppKit
import SwiftUI

@main
struct MealTrainingApp: App {
    @NSApplicationDelegateAdaptor(MealTrainingDelegate.self) private var delegate
    @State private var lan = LANServer()
    @AppStorage("appearance.v1") private var appearance: PlannerAppearance = .system

    var body: some Scene {
        let runtime = delegate.runtime
        let showsMenuBarIcon = runtime.iconPlacement.showsMenuBarIcon

        Window("Meals & Training", id: "planner") {
            PlannerView(runtime: runtime, pantry: runtime.pantry, coffee: runtime.coffee,
                        nutrition: runtime.nutrition, lan: lan)
                .environment(\.locale, Locale(identifier: "zh_CN"))
                .tint(Theme.accentInk)
                .preferredColorScheme(appearance.colorScheme)
                .frame(minWidth: 620, minHeight: 540)
        }
        .defaultSize(width: 1140, height: 810)
        .windowToolbarStyle(.unified)
        .windowResizability(.contentMinSize)
        .commands {
            CommandMenu("外观") {
                Picker("界面模式", selection: $appearance) {
                    Text("跟随系统").tag(PlannerAppearance.system)
                    Text("浅色模式").tag(PlannerAppearance.light)
                    Text("深色模式").tag(PlannerAppearance.dark)
                }
                .pickerStyle(.inline)
            }
        }

        Window("NAS 同步", id: "nas-sync") {
            NASSyncView(sync: runtime.sync)
                .environment(\.locale, Locale(identifier: "zh_CN"))
                .tint(Theme.accentInk)
                .preferredColorScheme(appearance.colorScheme)
        }
        .defaultSize(width: 532, height: 556)
        .windowResizability(.contentMinSize)

        MenuBarExtra("Meals & Training", systemImage: "fork.knife.circle",
                     isInserted: Binding(get: { showsMenuBarIcon }, set: { runtime.setMenuBarIconInserted($0) })) {
            PlannerStatusMenu(runtime: runtime)
        }

        Settings {
            PlannerSettings(runtime: runtime)
                .environment(\.locale, Locale(identifier: "zh_CN"))
                .tint(Theme.accentInk)
                .preferredColorScheme(appearance.colorScheme)
        }
    }
}

private enum PlannerAppearance: String {
    case system, light, dark

    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

private struct PlannerView: View {
    let runtime: PlannerRuntime
    let pantry: PantryStore
    let coffee: CoffeeStore
    let nutrition: NutritionProfileStore
    let lan: LANServer

    @Environment(\.openSettings) private var openSettings
    @Environment(\.openWindow) private var openWindow

    private var store: CalendarStore { runtime.calendar }

    @State private var today: PlanDay = .today
    @State private var selection: PlanDay = .today
    @State private var month = PlanDay.today.monthStart
    @State private var showsDateRange = false
    @State private var showsPantry = false
    @State private var showsLANAccess = false
    @State private var showsNutritionProfile = false
    @State private var showsCompactCalendar = false

    var body: some View {
        let week = runtime.training.week(containing: selection)
        let day = week[selection.weekdayIndex]
        let details = DayDetails(plan: day, today: today, pantry: pantry.state, coffee: coffee.preferences,
                                 awayDays: store.awayDays, ruofanByDate: store.ruofanByDate,
                                 personalMeals: nutrition.mealPlan, mealLocations: store.mealLocations)
        let coffeeCard = CoffeeCard(plan: details.coffee, store: coffee, day: day.day, today: today,
                                    isAway: details.locations.allOut, hasRecordedMeal: !details.menu.confirmed.isEmpty)

        GeometryReader { geometry in
            let compact = geometry.size.width < 920
            HStack(spacing: 0) {
                if !compact {
                    calendarSidebar(week)
                    Divider()
                }
                DayDetailView(details: details, coffee: coffeeCard, managePantry: { showsPantry = true },
                              editGoals: { showsNutritionProfile = true }, setWeather: { runtime.setWeather($0, on: day.day) },
                              setMealLocation: { location, slot in
                                  guard day.day >= .today, !details.menu.confirmed.contains(slot) else { return }
                                  store.setMealLocation(location, for: slot, on: day.day)
                              },
                              setRuofan: { enabled in
                                  if details.menu.customized.contains(.first) {
                                      guard pantry.customize(nil, slot: .first, on: day.day) else { return }
                                  }
                                  store.setRuofan(enabled, on: day.day)
                              }, confirmMeal: { slot in
                                  if pantry.confirm(slot, in: details) {
                                      coffee.keepUsualWithMeal(on: day.day)
                                  }
                              }, undoMeal: { slot in
                                  pantry.undo(slot: slot, day: day.day)
                              }, mealAlternatives: { name, slot in
                                  MealAlternatives.options(for: name, in: slot, details: details, pantry: pantry.state)
                              }, applyMealAlternative: { name, choice, slot in
                                  applyMealAlternative(choice, replacing: name, slot: slot, plan: day)
                              }, restoreMeal: { slot in
                                  pantry.customize(nil, slot: slot, on: day.day)
                              }, recordLateSnack: { snack in
                                  pantry.recordLateSnack(snack, on: day.day)
                              }, undoLateSnack: {
                                  pantry.undoLateSnack(on: day.day)
                              })
                .id(day.day)
            }
            .toolbar {
                ToolbarItemGroup(placement: .primaryAction) {
                    if compact || geometry.size.width < 1040 {
                        toolbarActions.labelStyle(.iconOnly)
                    } else {
                        toolbarActions.labelStyle(.titleAndIcon)
                    }
                }
                if compact {
                    ToolbarItem(placement: .navigation) {
                        Button { showsCompactCalendar.toggle() } label: {
                            Label("日历", systemImage: "calendar")
                        }
                        .help("选择日期或标记出门和休息")
                        .popover(isPresented: $showsCompactCalendar) {
                            calendarSidebar(week)
                                .frame(height: min(geometry.size.height, 630))
                        }
                    }
                }
            }
            .onChange(of: compact) { _, isCompact in
                if !isCompact { showsCompactCalendar = false }
            }
        }
        .background(Theme.canvas)
        .background {
            PlannerWindowAnchor(onAttach: runtime.observePlannerWindow)
                .frame(width: 0, height: 0)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .onAppear { [openWindow] in
            runtime.reopenPlanner = { openWindow(id: "planner") }
        }
        .sheet(isPresented: $showsDateRange) {
            DateRangeEditor(day: selection) { mark, enabled, first, last in
                runtime.setCalendarMark(mark, enabled: enabled, from: first, through: last)
                select(first)
            }
        }
        .sheet(isPresented: $showsPantry) {
            PantryEditor(store: pantry, today: today)
        }
        .sheet(isPresented: $showsLANAccess) {
            LANAccessView(server: lan, start: startLANSharing)
        }
        .sheet(isPresented: $showsNutritionProfile) {
            NutritionProfileView(store: nutrition, syncing: runtime.sync.account != nil)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshToday()
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
            refreshToday()
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange)) { _ in
            refreshToday()
        }
    }

    private var toolbarActions: some View {
        Group {
            Button { showsNutritionProfile = true } label: {
                Label("饮食目标", systemImage: "target")
            }
            .help("设置个人资料与饮食目标")

            Button { openSettings() } label: {
                Label("天气与通知", systemImage: "cloud.sun")
            }
            .help("设置自动预报、通知和登录时启动")

            Button { openWindow(id: "nas-sync") } label: {
                Label("NAS 同步", systemImage: runtime.sync.icon)
            }
            .help("NAS 同步 · \(runtime.sync.status)")

            Button {
                lan.checkAddress()
                showsLANAccess = true
            } label: {
                Label("局域网查看", systemImage: "wifi")
            }
            .help("在手机或平板浏览器查看")

            Button { showsPantry = true } label: {
                Label("家里食材", systemImage: "basket")
            }
            .help("管理库存和排餐日期")
        }
    }

    private func select(_ day: PlanDay) {
        showsCompactCalendar = false
        selection = day
        month = day.monthStart
    }

    private var calendarLocations: [String: MealLocations] {
        // Resolve the visible dates in one pass over saved meals, including the adjacent months.
        let days = Dictionary(uniqueKeysWithValues: month.monthGrid.map { ($0.key, $0) })
        var locations = store.mealLocations
        for record in pantry.state.records {
            guard let day = days[record.day] else { continue }
            locations[record.day, default: MealLocations(isAway: store.awayDays.contains(day))][record.slot] = record.location
        }
        return locations
    }

    private func calendarSidebar(_ week: [DayPlan]) -> some View {
        PlannerSidebar(month: $month, today: today, selection: selection,
                       awayDays: store.awayDays, sickDays: store.sickDays, mealLocations: calendarLocations, week: week,
                       select: select, openDateRange: {
                           showsCompactCalendar = false
                           showsDateRange = true
                       },
                       isAway: Binding(get: { store.awayDays.contains(selection) }, set: { enabled in
                           runtime.setCalendarMark(.away, enabled: enabled, from: selection, through: selection)
                       }),
                       isSick: Binding(get: { store.sickDays.contains(selection) }, set: { enabled in
                           runtime.setCalendarMark(.sick, enabled: enabled, from: selection, through: selection)
                       }))
    }

    private func applyMealAlternative(_ choice: MealAlternative, replacing name: String, slot: MealSlot,
                                      plan: DayPlan) -> Bool {
        guard plan.day == .today else { return false }
        let state = pantry.state
        let details = DayDetails(plan: plan, today: plan.day, pantry: state, coffee: coffee.preferences,
                                 awayDays: store.awayDays, ruofanByDate: store.ruofanByDate,
                                 personalMeals: nutrition.mealPlan, mealLocations: store.mealLocations)
        guard details.locations[slot] == .home else { return false }
        let current = MealAlternatives.options(for: name, in: slot, details: details, pantry: state)
        guard current.choices.contains(where: { $0.meal == choice.meal }) else { return false }
        return pantry.customize(choice.meal, slot: slot, on: plan.day)
    }

    private func startLANSharing() {
        lan.start { [runtime, pantry, coffee, nutrition] requested, path in
            let today = PlanDay.today
            let day = requested ?? today
            let week = runtime.training.week(containing: day)
            let inventory = pantry.state
            let details = DayDetails(plan: week[day.weekdayIndex], today: today, pantry: inventory,
                                     coffee: coffee.preferences, awayDays: runtime.calendar.awayDays,
                                     ruofanByDate: runtime.calendar.ruofanByDate, personalMeals: nutrition.mealPlan,
                                     mealLocations: runtime.calendar.mealLocations)
            return LANPage.render(details, week: week, pantry: inventory.items, path: path)
        }
    }

    private func refreshToday() {
        let current = PlanDay.today
        if current != today {
            if selection == today { select(current) }
            today = current
        }
    }
}

private struct PlannerWindowAnchor: NSViewRepresentable {
    let onAttach: (NSWindow) -> Void

    func makeNSView(context: Context) -> AnchorView {
        let view = AnchorView()
        view.onAttach = onAttach
        return view
    }

    func updateNSView(_ view: AnchorView, context: Context) {
        view.onAttach = onAttach
    }

    final class AnchorView: NSView {
        var onAttach: ((NSWindow) -> Void)?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let window { onAttach?(window) }
        }
    }
}
