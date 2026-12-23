import Foundation
import Observation

/// Reads and changes the very same stores observed by the planner, LAN view and notification scheduler.
@MainActor
struct NASStores {
    let calendar: CalendarStore
    let pantry: PantryStore
    let coffee: CoffeeStore
    let nutrition: NutritionProfileStore
    var forecast: () -> ([String: EveningForecast], Date?) = { ([:], nil) }
    var onReceive: () -> Void = {}

    func capture() -> SyncDocument {
        var value = SyncDocument()
        value.awayDays = calendar.awayDays.sorted().map(\.key)
        value.sickDays = calendar.sickDays.sorted().map(\.key)
        value.indoorDays = calendar.indoorDays.sorted().map(\.key)
        value.temperatures = calendar.temperatures
        value.mealLocations = calendar.mealLocations
        value.ruofanByDate = calendar.ruofanByDate
        value.pantry = pantry.state
        value.coffee = coffee.preferences
        value.profile = nutrition.profile
        let (weather, date) = forecast()
        if let date, !weather.isEmpty {
            value.forecasts = weather
            value.forecastTime = floor(date.timeIntervalSince1970)
        }
        return value
    }

    func receive(_ value: SyncDocument) throws {
        try value.validate()
        let encoder = JSONEncoder()
        let meals = try encoder.encode(value.pantry)
        let cups = try encoder.encode(value.coffee)
        let locations = try encoder.encode(value.mealLocations)
        if let profile = value.profile { try nutrition.save(profile) } else { nutrition.clear() }
        pantry.replacePlan(value.pantry, encoded: meals)
        coffee.replacePlan(value.coffee, encoded: cups)
        calendar.replacePlan(away: Set(value.awayDays.compactMap(PlanDay.init(key:))),
                             sick: Set(value.sickDays.compactMap(PlanDay.init(key:))),
                             indoor: Set(value.indoorDays.compactMap(PlanDay.init(key:))),
                             temperatures: value.temperatures, ruofan: value.ruofanByDate,
                             locations: value.mealLocations, locationsData: locations)
        onReceive()
    }
}

struct NASAccount: Codable {
    let host: String
    let storeID: UUID
    var checkpoint: NASCheckpoint?
    var lastSync: Date?
    var restored: Bool?
}

struct NASConflict {
    let local: SyncDocument
    let remote: NASRemote

    enum Choice { case local, remote }

    /// Show enough context to choose a version even when both summaries have identical counts.
    var differences: [String] {
        guard let other = remote.document else { return [] }
        var lines: [String] = []
        let mac = Dictionary(uniqueKeysWithValues: local.pantry.items.map { ($0.id, $0) })
        let nas = Dictionary(uniqueKeysWithValues: other.pantry.items.map { ($0.id, $0) })
        let ids = local.pantry.items.map(\.id) + other.pantry.items.map(\.id).filter { mac[$0] == nil }
        func describe(_ item: PantryItem?) -> String {
            guard let item else { return "未添加" }
            let hold = item.deferredStock.map { " · \($0.fromDay) 起排" } ?? ""
            return "\(item.name) \(item.amountText)\(hold)"
        }
        for id in ids where mac[id] != nas[id] {
            lines.append("\(describe(mac[id]))  /  \(describe(nas[id]))")
            if lines.count == 4 { break }
        }
        if local.profile != other.profile { lines.append("个人资料或饮食目标不同") }
        if local.coffee.usual != other.coffee.usual { lines.append("日常咖啡选择不同") }
        func changedDates<T: Equatable>(_ lhs: [String: T], _ rhs: [String: T]) -> Set<String> {
            Set(lhs.keys).union(rhs.keys).filter { lhs[$0] != rhs[$0] }
        }
        var dates = Set(local.awayDays).symmetricDifference(other.awayDays)
        dates.formUnion(Set(local.sickDays).symmetricDifference(other.sickDays))
        dates.formUnion(Set(local.indoorDays).symmetricDifference(other.indoorDays))
        dates.formUnion(changedDates(local.temperatures, other.temperatures))
        dates.formUnion(changedDates(local.mealLocations, other.mealLocations))
        dates.formUnion(changedDates(local.ruofanByDate, other.ruofanByDate))
        dates.formUnion(changedDates(local.coffee.byDate, other.coffee.byDate))
        dates.formUnion(changedDates(local.pantry.mealOverrides ?? [:], other.pantry.mealOverrides ?? [:]))
        dates.formUnion(changedDates(local.pantry.lateSnacks ?? [:], other.pantry.lateSnacks ?? [:]))
        func recorded(_ plan: SyncDocument) -> [String: [MealSlot: Meal]] {
            var result: [String: [MealSlot: Meal]] = [:]
            for entry in plan.pantry.records { result[entry.day, default: [:]][entry.slot] = entry.meal }
            return result
        }
        dates.formUnion(changedDates(recorded(local), recorded(other)))
        if !dates.isEmpty {
            lines.append("计划或记录有差异的日期 · " + dates.sorted().suffix(3).joined(separator: "、"))
        }
        return lines
    }
}

@MainActor @Observable
final class PlannerSync {
    private static let accountKey = "nasConnection.v1"
    private(set) var account: NASAccount?
    private(set) var issue: NASFailure?
    private(set) var conflict: NASConflict?
    private(set) var busy = false
    private(set) var pending = false
    private(set) var copies: [URL] = []

    @ObservationIgnored private let preferences: UserDefaults
    @ObservationIgnored private let stores: NASStores
    @ObservationIgnored private let archive: NASArchive
    @ObservationIgnored private var transport: (any NASTransport)?
    @ObservationIgnored private var scheduled: Task<Void, Never>?
    @ObservationIgnored private var watching = false
    @ObservationIgnored private var nextPoll = Date.distantPast
    @ObservationIgnored private var nextLoginCheck = Date.distantPast
    @ObservationIgnored var loginWindowOpen = false
    @ObservationIgnored private var generation = UUID()

    var address: NASAddress? { account.flatMap { NASAddress($0.host) } }

    var status: String {
        if busy { return "正在同步…" }
        if issue == .login { return "请登录飞牛" }
        if issue == .denied { return "飞牛账号无访问权限" }
        if issue != nil { return "同步未完成" }
        if conflict != nil { return "需要选择版本" }
        if pending { return "更改待同步" }
        if let time = account?.lastSync {
            return "上次同步 \(time.formatted(date: .abbreviated, time: .shortened))"
        }
        return account == nil ? "未连接" : "等待首次同步"
    }

    var icon: String {
        if conflict != nil || issue != nil { return "exclamationmark.icloud" }
        return account == nil ? "externaldrive.badge.plus" : "arrow.triangle.2.circlepath"
    }

    init(stores: NASStores, preferences: UserDefaults = .standard, archive: NASArchive = .standard) {
        self.stores = stores
        self.preferences = preferences
        self.archive = archive
        if let raw = preferences.data(forKey: Self.accountKey),
           let saved = try? JSONDecoder().decode(NASAccount.self, from: raw),
           let target = NASAddress(saved.host), target.host == saved.host {
            account = saved
        }
        copies = archive.files
    }

    private func persist() {
        if let account { preferences.set(try? JSONEncoder().encode(account), forKey: Self.accountKey) }
        else { preferences.removeObject(forKey: Self.accountKey) }
    }

    func connect(to address: NASAddress, storeID: UUID, using service: any NASTransport) {
        guard account == nil || (account?.host == address.host && account?.storeID == storeID) else { return }
        invalidate(clearWebsiteData: false)
        transport = service
        if account == nil { account = NASAccount(host: address.host, storeID: storeID) }
        persist()
        request()
    }

    func disconnect() {
        invalidate(clearWebsiteData: true)
        account = nil
        persist()
    }

    private func invalidate(clearWebsiteData: Bool) {
        generation = UUID()
        scheduled?.cancel()
        scheduled = nil
        (transport as? NASWebBridge)?.cancel(clearWebsiteData: clearWebsiteData)
        transport = nil
        conflict = nil
        pending = false
        busy = false
        issue = nil
    }

    /// Called by the application delegate even when no planner window is open.
    func poll(active: Bool, force: Bool = false) {
        guard let account, !busy, !loginWindowOpen, issue != .denied, conflict == nil else { return }
        if issue == .login {
            guard account.checkpoint != nil, active, Date() >= nextLoginCheck else { return }
        }
        guard force || Date() >= nextPoll else { return }
        nextPoll = Date().addingTimeInterval(active ? 18 : 58)
        request(full: force)
    }

    private func observeChanges() {
        guard account != nil, !watching else { return }
        watching = true
        withObservationTracking {
            _ = stores.capture()
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.watching = false
                guard self.account != nil else { return }
                self.observeChanges()
                self.pending = true
                self.schedule()
            }
        }
    }

    private func schedule() {
        scheduled?.cancel()
        scheduled = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(900))
            guard !Task.isCancelled, let self, self.issue != .login, self.issue != .denied,
                  self.conflict == nil, !self.busy else { return }
            self.request()
        }
    }

    func request(full: Bool = true, choice: NASConflict.Choice? = nil) {
        guard !busy, let account, let address else { return }
        scheduled?.cancel()
        observeChanges()
        if transport == nil { transport = NASWebBridge(address: address, storeID: account.storeID) }
        guard let transport else { return }
        busy = true
        issue = nil
        pending = false
        let token = generation
        Task { @MainActor in
            defer {
                if generation == token {
                    busy = false
                    if pending && issue == nil { schedule() }
                }
            }
            do {
                var mayRecover = account.checkpoint != nil
                var mayReconcile = true
                var first = true
                while generation == token {
                    do {
                        try await synchronize(transport, token: token, full: first ? full : true,
                                              choice: first ? choice : nil)
                        return
                    } catch NASFailure.changed where mayReconcile {
                        mayReconcile = false
                    } catch NASFailure.login where mayRecover && generation == token {
                        mayRecover = false
                        try await transport.recoverLogin()
                    }
                    // A lost reply can hide an accepted write. Never replay the POST
                    // or a previous conflict choice. Re-read and compare both plans.
                    first = false
                }
            } catch {
                guard generation == token else { return }
                issue = error as? NASFailure ?? .invalid
                if issue == .login { nextLoginCheck = Date().addingTimeInterval(300) }
            }
        }
    }

    private func synchronize(_ transport: any NASTransport, token: UUID, full: Bool,
                             choice: NASConflict.Choice?) async throws {
        guard generation == token, let account else { throw CancellationError() }
        let base = account.checkpoint
        let canSkip = !full && choice == nil && conflict == nil
        let remote = try await transport.read(after: canSkip ? base?.revision : nil)
        guard generation == token else { throw CancellationError() }

        // Never trust a pre-request snapshot. Editing a meal while waiting for the GET is common.
        let local = stores.capture()
        guard let remote else {
            guard canSkip, let base else { throw NASFailure.invalid }
            let localChanged = try base.identity != local.planIdentity()
            let fresherWeather = (local.forecastTime ?? 0) > (base.forecastTime ?? 0)
            if localChanged || fresherWeather {
                try await send(local, revision: base.revision, transport: transport, token: token)
            } else {
                acknowledge(base)
            }
            return
        }

        var action = try NASDecision.decide(local: local, remote: remote, base: base)
        if account.restored == true && action != .identical { action = .conflict }
        if action == .conflict, let choice, let conflict,
           try local.planIdentity() == conflict.local.planIdentity(),
           remote.revision == conflict.remote.revision,
           try remote.document?.planIdentity() == conflict.remote.document?.planIdentity() {
            action = choice == .local ? .upload : .receive
            if choice == .local, let displaced = remote.document {
                try backup(displaced, source: "NAS")
            }
        }

        switch action {
        case .conflict:
            conflict = NASConflict(local: local, remote: remote)
        case .upload:
            try await send(local, revision: remote.revision, transport: transport, token: token)
        case .receive, .identical:
            guard let incoming = remote.document else { throw NASFailure.invalid }
            if action == .receive {
                try backup(local, source: "Mac")
                try stores.receive(incoming)
            }
            acknowledge(try NASCheckpoint(incoming, revision: remote.revision))
            let updated = incoming.applyingForecast(from: local)
            if updated.forecastTime != incoming.forecastTime {
                try await send(updated, revision: remote.revision, transport: transport, token: token)
            }
        }
    }

    private func send(_ document: SyncDocument, revision: Int, transport: any NASTransport,
                      token: UUID) async throws {
        try document.validate()
        let reply = try await transport.write(NASUpload(revision: revision, document: document))
        guard token == generation else { throw CancellationError() }
        try reply.validate()
        guard let accepted = reply.document, reply.revision > revision,
              try accepted.planIdentity() == document.planIdentity() else { throw NASFailure.invalid }
        // A later local edit belongs to the *next* upload. Never replace it with a POST echo.
        acknowledge(try NASCheckpoint(accepted, revision: reply.revision))
        if try stores.capture().planIdentity() != accepted.planIdentity() { pending = true }
    }

    private func acknowledge(_ checkpoint: NASCheckpoint) {
        conflict = nil
        self.account?.checkpoint = checkpoint
        self.account?.restored = nil
        self.account?.lastSync = Date()
        persist()
    }

    private func backup(_ document: SyncDocument, source: String) throws {
        try archive.save(document, source: source)
        copies = archive.files
    }

    func restore(_ file: URL) {
        guard !busy, copies.contains(file) else { return }
        do {
            let saved = try JSONDecoder().decode(SyncDocument.self, from: Data(contentsOf: file))
            try saved.validate()
            try backup(stores.capture(), source: "Mac")
            try stores.receive(saved)
            issue = nil
            conflict = nil
            if account != nil {
                // A restored copy is a new branch. Ask before replacing an existing NAS snapshot.
                account?.checkpoint = nil
                account?.lastSync = nil
                account?.restored = true
                persist()
                request()
            }
        } catch {
            issue = error as? NASFailure ?? .invalid
        }
    }
}
