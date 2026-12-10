import Foundation
import Observation
@preconcurrency import UserNotifications

@MainActor @Observable
final class TrainingNotifications {
    private(set) var enabled: Bool
    private(set) var authorization: UNAuthorizationStatus = .notDetermined
    private(set) var problem: String?

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let center = UNUserNotificationCenter.current()
    @ObservationIgnored private var requestedPlan: TrainingPlan?
    @ObservationIgnored private var syncTask: Task<Void, Never>?
    @ObservationIgnored private var scheduled: [WorkoutReminder]?
    @ObservationIgnored private var lastEvaluation: (plan: TrainingPlan, zone: String, window: DateInterval)?
    @ObservationIgnored private var clearedPending = false

    private static let enabledKey = "trainingNotifications.v1"
    private static let noticeDayKey = "weatherChangeNotice.v1"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        enabled = defaults.object(forKey: Self.enabledKey) as? Bool ?? true
    }

    var hasPermission: Bool { authorization == .authorized || authorization == .provisional }

    var statusText: String {
        if let problem { return problem }
        if !enabled { return "通知已暂停。" }
        if hasPermission { return "训练前 \(WorkoutSchedule.reminderTime) 提醒，临近开练再改课时补发通知。" }
        if authorization == .denied { return "在系统设置的「通知」中允许 Meals & Training。" }
        return "允许通知后，将在 \(WorkoutSchedule.reminderTime) 提醒当天训练。"
    }

    func enable() async {
        enabled = true
        defaults.set(true, forKey: Self.enabledKey)
        if authorization == .notDetermined {
            do {
                _ = try await center.requestAuthorization(options: [.alert, .sound])
                problem = nil
            } catch {
                problem = "暂时无法申请通知权限。"
            }
        }
        authorization = (await center.notificationSettings()).authorizationStatus
    }

    func disable() {
        enabled = false
        problem = nil
        defaults.set(false, forKey: Self.enabledKey)
    }

    func sync(for plan: TrainingPlan) {
        requestedPlan = plan
        guard syncTask == nil else { return }
        syncTask = Task { @MainActor [weak self] in
            guard let self else { return }
            while let plan = self.requestedPlan {
                self.requestedPlan = nil
                await self.apply(plan)
            }
            self.syncTask = nil
        }
    }

    private func apply(_ plan: TrainingPlan) async {
        authorization = (await center.notificationSettings()).authorizationStatus
        guard enabled, hasPermission else {
            guard !clearedPending else { return }
            let old = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(WorkoutReminder.prefix) }
            if !old.isEmpty { center.removePendingNotificationRequests(withIdentifiers: old) }
            scheduled = nil
            lastEvaluation = nil
            clearedPending = true
            return
        }

        clearedPending = false
        let now = Date()
        let calendar = PlanDay.calendar
        let zone = calendar.timeZone.identifier
        if let lastEvaluation, lastEvaluation.plan == plan, lastEvaluation.zone == zone,
           now >= lastEvaluation.window.start, now < lastEvaluation.window.end { return }
        lastEvaluation = nil

        let reminders = WorkoutReminder.schedule(for: plan, now: now, calendar: calendar)
        let previous = scheduled ?? []
        if let sent = previous.first(where: { $0.day == PlanDay(now) && $0.at <= now && $0.automaticIndoor }) {
            defaults.set(sent.day.key, forKey: Self.noticeDayKey)
        }
        let wanted = Set(reminders.map(\.id))
        let pending = await center.pendingNotificationRequests()
        let obsolete = pending.map(\.identifier).filter { $0.hasPrefix(WorkoutReminder.prefix) && !wanted.contains($0) }
        if !obsolete.isEmpty { center.removePendingNotificationRequests(withIdentifiers: obsolete) }

        do {
            for reminder in reminders {
                if let existing = pending.first(where: { $0.identifier == reminder.id }),
                   let trigger = existing.trigger as? UNCalendarNotificationTrigger,
                   trigger.nextTriggerDate() == reminder.at,
                   existing.content.title == reminder.title, existing.content.body == reminder.body,
                   existing.content.userInfo["automaticIndoor"] as? Bool == reminder.automaticIndoor { continue }
                let trigger = UNCalendarNotificationTrigger(
                    dateMatching: calendar.dateComponents([.timeZone, .year, .month, .day, .hour, .minute],
                                                          from: reminder.at), repeats: false)
                try await center.add(UNNotificationRequest(identifier: reminder.id, content: content(for: reminder),
                                                           trigger: trigger))
            }
            scheduled = reminders
            problem = nil
        } catch {
            problem = "训练提醒暂时排不进去，App 会自动重试。"
        }

        if let replacement = WorkoutReminder.lateChange(for: plan, now: now, calendar: calendar) {
            await announceLateChange(replacement)
        }
        if problem == nil, let window = WorkoutReminder.evaluationWindow(at: now, calendar: calendar) {
            lastEvaluation = (plan, zone, window)
        }
    }

    private func announceLateChange(_ replacement: WorkoutReminder) async {
        guard defaults.string(forKey: Self.noticeDayKey) != replacement.day.key else { return }
        let delivered = await center.deliveredNotifications()
        if delivered.contains(where: {
            $0.request.identifier == replacement.id && ($0.request.content.userInfo["automaticIndoor"] as? Bool) == true
        }) {
            defaults.set(replacement.day.key, forKey: Self.noticeDayKey)
            return
        }
        do {
            try await center.add(UNNotificationRequest(identifier: "training.weather." + replacement.day.key,
                                                        content: content(for: replacement), trigger: nil))
            defaults.set(replacement.day.key, forKey: Self.noticeDayKey)
        } catch {
            problem = "改课通知暂时发不出去，App 会自动重试。"
        }
    }

    private func content(for reminder: WorkoutReminder) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = reminder.title
        content.body = reminder.body
        content.sound = .default
        content.userInfo = ["automaticIndoor": reminder.automaticIndoor]
        return content
    }
}
