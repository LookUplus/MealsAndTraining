import AppKit
import Observation
import ServiceManagement
@preconcurrency import UserNotifications

enum AppIconPlacement: String, CaseIterable, Identifiable {
    case automatic, menuBar, dock, both, hidden

    var id: Self { self }
    var showsMenuBarIcon: Bool { self != .dock && self != .hidden }

    func showsDockIcon(whenPlannerOpen isOpen: Bool) -> Bool {
        switch self {
        case .automatic: isOpen
        case .dock, .both: true
        case .menuBar, .hidden: false
        }
    }

    var title: String {
        switch self {
        case .automatic: "自动"
        case .menuBar: "仅菜单栏"
        case .dock: "仅 Dock 栏"
        case .both: "两处都显示"
        case .hidden: "两处都隐藏"
        }
    }
}

@MainActor @Observable
final class PlannerRuntime {
    let calendar = CalendarStore()
    let forecast = ForecastStore()
    let notifications = TrainingNotifications()
    let pantry = PantryStore()
    let coffee = CoffeeStore()
    let nutrition = NutritionProfileStore()
    @ObservationIgnored lazy var sync = PlannerSync(stores: NASStores(
        calendar: calendar, pantry: pantry, coffee: coffee, nutrition: nutrition,
        forecast: { [forecast] in (forecast.latestForecasts, forecast.updatedAt) },
        onReceive: { [weak self] in self?.syncNotifications() }
    ))

    private(set) var loginStatus = SMAppService.mainApp.status
    private(set) var loginProblem: String?
    private(set) var iconPlacement = UserDefaults.standard.string(forKey: PlannerRuntime.iconPlacementKey)
        .flatMap(AppIconPlacement.init(rawValue:)) ?? .both
    private(set) var iconPlacementProblem: String?

    private static let iconPlacementKey = "iconPlacement.v1"

    @ObservationIgnored var reopenPlanner: (() -> Void)?
    @ObservationIgnored private weak var plannerWindow: NSWindow?
    @ObservationIgnored private var plannerWindowIsOpen = false
    @ObservationIgnored private var plannerWindowObservers: [NSObjectProtocol] = []
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var syncTimer: Timer?
    @ObservationIgnored private var wakeObserver: NSObjectProtocol?
    @ObservationIgnored private var timeZoneObserver: NSObjectProtocol?

    var training: TrainingPlan {
        TrainingPlan(awayDays: calendar.awayDays, indoorDays: calendar.indoorDays, temperatures: calendar.temperatures,
                     forecasts: forecast.forecasts, sickDays: calendar.sickDays)
    }

    func start() {
        guard timer == nil else { return }
        setIconPlacement(iconPlacement)
        forecast.onChange = { [weak self] in self?.syncNotifications() }
        let timer = Timer(timeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        timer.tolerance = 10
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        let syncTimer = Timer(timeInterval: 20, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.sync.poll(active: NSApp.isActive) }
        }
        syncTimer.tolerance = 3
        RunLoop.main.add(syncTimer, forMode: .common)
        self.syncTimer = syncTimer
        sync.poll(active: NSApp.isActive, force: true)
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.refresh()
                self?.sync.poll(active: NSApp.isActive, force: true)
            }
        }
        timeZoneObserver = NotificationCenter.default.addObserver(
            forName: .NSSystemTimeZoneDidChange, object: nil, queue: .main
        ) { [weak self] _ in Task { @MainActor in self?.refresh() } }
        refresh()
    }

    func refresh(force: Bool = false) {
        forecast.refresh(force: force)
        loginStatus = SMAppService.mainApp.status
        syncNotifications()
    }

    func setCalendarMark(_ mark: CalendarMark, enabled: Bool, from start: PlanDay, through end: PlanDay) {
        calendar.setMark(mark, enabled: enabled, from: start, through: end)
        syncNotifications()
    }

    func setWeather(_ conditions: WorkoutWeather, on day: PlanDay) {
        calendar.setWeather(conditions, on: day)
        syncNotifications()
    }

    func setNotificationEnabled(_ enabled: Bool) async {
        if enabled { await notifications.enable() }
        else { notifications.disable() }
        syncNotifications()
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
            loginProblem = nil
        } catch {
            loginProblem = "登录项设置暂时更新不了，可以在系统设置中查看。"
        }
        loginStatus = SMAppService.mainApp.status
    }

    func setIconPlacement(_ placement: AppIconPlacement) {
        guard applyActivationPolicy(for: placement, keepFocus: true) else { return }
        iconPlacement = placement
        UserDefaults.standard.set(placement.rawValue, forKey: Self.iconPlacementKey)
    }

    func observePlannerWindow(_ window: NSWindow) {
        guard plannerWindow !== window else { return }
        let center = NotificationCenter.default
        for observer in plannerWindowObservers { center.removeObserver(observer) }
        plannerWindow = window
        plannerWindowObservers = [
            center.addObserver(forName: NSWindow.didBecomeKeyNotification, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.setPlannerWindowOpen(true) }
            },
            center.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.setPlannerWindowOpen(false) }
            }
        ]
        setPlannerWindowOpen(true)
    }

    private func setPlannerWindowOpen(_ isOpen: Bool) {
        guard isOpen != plannerWindowIsOpen else { return }
        plannerWindowIsOpen = isOpen
        guard iconPlacement == .automatic else { return }
        // Apply after AppKit finishes changing the window, using its latest state.
        Task { @MainActor [weak self] in
            guard let self, self.iconPlacement == .automatic else { return }
            _ = self.applyActivationPolicy(for: .automatic, keepFocus: self.plannerWindowIsOpen)
        }
    }

    private func applyActivationPolicy(for placement: AppIconPlacement, keepFocus: Bool) -> Bool {
        let policy: NSApplication.ActivationPolicy =
            placement.showsDockIcon(whenPlannerOpen: plannerWindowIsOpen) ? .regular : .accessory
        if NSApp.activationPolicy() != policy {
            let restoreFocus = keepFocus && NSApp.isActive
            guard NSApp.setActivationPolicy(policy) else {
                iconPlacementProblem = "图标显示位置暂时无法切换，请重试。"
                return false
            }
            if restoreFocus { NSApp.activate() }
        }
        iconPlacementProblem = nil
        return true
    }

    func setMenuBarIconInserted(_ inserted: Bool) {
        guard inserted != iconPlacement.showsMenuBarIcon else { return }
        setIconPlacement(inserted ? .both : .dock)
    }

    private func syncNotifications() {
        notifications.sync(for: training)
    }
}

@MainActor
final class MealTrainingDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    let runtime = PlannerRuntime()

    func applicationDidFinishLaunching(_ notification: Notification) {
        UNUserNotificationCenter.current().delegate = self
        runtime.start()
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        runtime.refresh()
        runtime.sync.poll(active: true, force: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        let iconsAreHidden = runtime.iconPlacement == .hidden
        guard !flag || iconsAreHidden, let reopenPlanner = runtime.reopenPlanner else { return true }
        if iconsAreHidden { sender.activate() }
        reopenPlanner()
        return false
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                           withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound])
    }
}
