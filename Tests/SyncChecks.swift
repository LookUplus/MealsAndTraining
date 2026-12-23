import Foundation

@main
struct SyncChecks {
    @MainActor
    private final class FakeNAS: NASTransport {
        var remote = NASRemote(revision: 0, updatedAt: 0, document: nil)
        var readFailure: NASFailure?
        var beforeReadReturns: (() -> Void)?
        var beforeWriteReturns: (() -> Void)?
        var writeCollision: SyncDocument?
        var reads = 0
        var writes = 0

        func edit(_ plan: SyncDocument) {
            let revision = max(1_806_000_000_000, remote.revision + 1)
            remote = NASRemote(revision: revision, updatedAt: Int64(revision), document: plan)
        }

        func read(after revision: Int?) async throws -> NASRemote? {
            reads += 1
            if let readFailure { throw readFailure }
            beforeReadReturns?()
            beforeReadReturns = nil
            return revision == remote.revision ? nil : remote
        }

        func write(_ upload: NASUpload) async throws -> NASRemote {
            if let collision = writeCollision {
                writeCollision = nil
                edit(collision)
            }
            guard upload.revision == remote.revision else { throw NASFailure.changed }
            writes += 1
            edit(upload.document)
            beforeWriteReturns?()
            beforeWriteReturns = nil
            return remote
        }
    }

    @MainActor
    static func main() async throws {
        let address = try require(NASAddress("HTTPS://example.fnos.net/app/meals/"))
        precondition(address == NASAddress("example"))
        precondition(address.bridge.absoluteString == "https://example.fnos.net/app/meals/bridge.html")
        precondition(address.mobile.absoluteString == "https://example.fnos.net/app/meals/")
        for bad in ["", "http://example.fnos.net", "example.fnos.net.evil.invalid", "file:///tmp/f",
                    "evil@me.fnos.net", "a.b.fnos.net", "//example.fnos.net", "example.fnos.net:80",
                    "example.fnos.net?token=bad", "-example", "example-", "example.fnos.net/#fragment"] {
            precondition(NASAddress(bad) == nil)
        }
        precondition(!address.contains(URL(string: "https://other.fnos.net/")))
        precondition(!address.contains(URL(string: "https://example.fnos.net:123/")))
        precondition(address.contains(URL(string: "https://example.fnos.net/login")))

        let name = "test.meals.\(UUID().uuidString)"
        let prefs = try require(UserDefaults(suiteName: name))
        let folder = FileManager.default.temporaryDirectory.appending(path: name)
        defer {
            prefs.removePersistentDomain(forName: name)
            try? FileManager.default.removeItem(at: folder)
        }
        let archive = NASArchive(folder: folder)
        let calendar = CalendarStore(defaults: prefs)
        let pantry = PantryStore(defaults: prefs)
        let coffee = CoffeeStore(defaults: prefs)
        let nutrition = NutritionProfileStore(defaults: prefs)
        var changes = 0
        let stores = NASStores(calendar: calendar, pantry: pantry, coffee: coffee, nutrition: nutrition,
                               onReceive: { changes += 1 })
        let sync = PlannerSync(stores: stores, preferences: prefs, archive: archive)
        let day = PlanDay.today
        let next = day.addingDays(1)
        let third = next.addingDays(1)
        let api = FakeNAS()

        sync.poll(active: true, force: true)
        precondition(sync.account == nil && !sync.busy)
        precondition(pantry.saveItem(name: "全麦吐司", grams: 400, weight: .prepared, editing: nil))
        try nutrition.save(NutritionProfile(age: 33, heightCM: 172, weightKG: 70, goalWeightKG: 65,
                                            equation: .male, activity: .moderate, goal: .lose))
        let sessionID = UUID()
        sync.connect(to: address, storeID: sessionID, using: api)
        try await settled(sync)
        precondition(api.writes == 1 && api.remote.document?.pantry.items.first?.grams == 400)
        precondition(api.remote.document?.profile == nutrition.profile)
        precondition(sync.account?.checkpoint?.revision == api.remote.revision)

        var phone = try require(api.remote.document)
        let bread = try require(phone.pantry.items.first)
        let breakfast = Meal(title: "全麦吐司", foods: [FoodPortion("全麦吐司", grams: 100, pantryID: bread.id)])
        precondition(phone.pantry.confirm(breakfast, slot: .first, day: day))
        phone.coffee.choose(.americano, on: day, today: day)
        phone.awayDays = [next.key]
        phone.mealLocations = [next.key: MealLocations(first: .home, second: .out)]
        phone.sickDays = [third.key]
        phone.indoorDays = [day.key]
        phone.temperatures = [day.key: 7.5]
        phone.ruofanByDate = [next.key: true]
        api.edit(phone)
        sync.request()
        try await settled(sync)
        precondition(pantry.state.items.first?.grams == 300 && changes == 1)
        precondition(calendar.awayDays == [next] && calendar.sickDays == [third])
        precondition(calendar.indoorDays == [day] && calendar.temperatures[day.key] == 7.5)
        precondition(calendar.ruofanByDate[next.key] == true && calendar.mealLocations[next.key]?.isMixed == true)
        precondition(coffee.preferences.serving(on: day, today: day)?.choice == .americano)
        precondition(archive.files.count == 1)
        let reloaded = NASStores(calendar: CalendarStore(defaults: prefs), pantry: PantryStore(defaults: prefs),
                                 coffee: CoffeeStore(defaults: prefs), nutrition: NutritionProfileStore(defaults: prefs))
        let saved = try reloaded.capture().planIdentity()
        let fromPhone = try phone.planIdentity()
        precondition(saved == fromPhone)
        sync.request(full: false)
        try await settled(sync)
        precondition(api.writes == 1 && pantry.state.items.first?.grams == 300 && changes == 1)

        api.readFailure = .unavailable
        pantry.undo(slot: .first, day: day)
        sync.request()
        try await settled(sync)
        precondition(sync.issue == .unavailable && pantry.state.items.first?.grams == 400)
        api.readFailure = nil
        api.beforeWriteReturns = { coffee.choose(.latte, on: day, today: day) }
        sync.request(full: false)
        try await settled(sync)
        precondition(api.writes == 2 && api.remote.document?.pantry.items.first?.grams == 400)
        precondition(coffee.preferences.byDate[day.key]?.choice == .latte)
        sync.request()
        try await settled(sync)
        precondition(api.writes == 3 && api.remote.document?.coffee.byDate[day.key]?.choice == .latte)

        var mobileEdit = try require(api.remote.document)
        mobileEdit.coffee.choose(.skip, on: day, today: day)
        api.edit(mobileEdit)
        api.beforeReadReturns = { calendar.setMark(.sick, enabled: true, from: day, through: day) }
        sync.request()
        try await settled(sync)
        precondition(sync.conflict != nil && calendar.sickDays.contains(day))
        precondition(sync.conflict?.differences.contains(where: { $0.contains(day.key) }) == true)
        precondition(coffee.preferences.byDate[day.key]?.choice == .latte)
        // Another edit after displaying the prompt invalidates that decision.
        mobileEdit.temperatures[day.key] = 11
        api.edit(mobileEdit)
        sync.request(choice: .local)
        try await settled(sync)
        precondition(sync.conflict != nil && api.writes == 3)
        sync.request(choice: .remote)
        try await settled(sync)
        precondition(sync.conflict == nil && !calendar.sickDays.contains(day))
        precondition(calendar.temperatures[day.key] == 11)

        // Mobile edits between GET and POST cause a 409. Never silently overwrite either side.
        calendar.setMark(.away, enabled: true, from: third, through: third)
        mobileEdit.temperatures[day.key] = 14
        api.writeCollision = mobileEdit
        sync.request()
        try await settled(sync)
        precondition(sync.conflict != nil && api.writes == 3 && calendar.awayDays.contains(third))
        sync.request(choice: .local)
        try await settled(sync)
        precondition(sync.conflict == nil && api.writes == 4 && api.remote.document?.temperatures[day.key] == 11)
        precondition(archive.files.contains { $0.lastPathComponent.contains("-NAS-") })

        var damaged = try require(api.remote.document)
        damaged.pantry.items.append(bread)
        api.edit(damaged)
        sync.request()
        try await settled(sync)
        precondition(sync.issue == .invalid && pantry.state.items.count == 1)
        api.remote = NASRemote(revision: 0, updatedAt: 0, document: nil)
        sync.request()
        try await settled(sync)
        precondition(sync.conflict != nil && pantry.state.items.first?.grams == 400)
        sync.request(choice: .local)
        try await settled(sync)
        precondition(api.remote.document != nil && sync.conflict == nil)
        api.readFailure = .login
        sync.request()
        try await settled(sync)
        let reads = api.reads
        sync.poll(active: true, force: true)
        precondition(sync.issue == .login && api.reads == reads)
        api.readFailure = nil
        sync.connect(to: address, storeID: sessionID, using: api)
        try await settled(sync)
        precondition(sync.issue == nil && sync.account?.checkpoint != nil)

        let secondSync = PlannerSync(stores: reloaded, preferences: prefs, archive: archive)
        precondition(secondSync.account?.checkpoint?.revision == api.remote.revision)
        try archive.save(SyncDocument(), source: "NAS")
        let emptyCopy = try require(archive.files.first)
        let reconnect = PlannerSync(stores: stores, preferences: prefs, archive: archive)
        reconnect.connect(to: address, storeID: sessionID, using: api)
        try await settled(reconnect)
        reconnect.restore(emptyCopy)
        try await settled(reconnect)
        precondition(reconnect.conflict != nil && pantry.state.items.isEmpty)
        precondition(reconnect.conflict?.differences.contains(where: { $0.contains("400") }) == true)
        reconnect.request(choice: .remote)
        try await settled(reconnect)
        precondition(reconnect.conflict == nil && pantry.state.items.first?.grams == 400)
        reconnect.disconnect()
        sync.disconnect()
        precondition(sync.account == nil && pantry.state.items.first?.grams == 400)
        for _ in 0..<12 { try archive.save(phone, source: "Mac") }
        precondition(archive.files.count == 10)
        let savedCopy = try require(archive.files.first)
        let attributes = try FileManager.default.attributesOfItem(atPath: savedCopy.path)
        precondition(attributes[.posixPermissions] as? Int == 0o600)
        let fresh = PlannerSync(stores: stores, preferences: prefs, archive: archive)
        fresh.restore(savedCopy)
        precondition(fresh.account == nil && pantry.state.items.first?.grams == 300)
        print("NAS sync checks passed")
    }

    private enum Failed: Error { case missing, timeout }

    private static func require<T>(_ value: T?) throws -> T {
        guard let value else { throw Failed.missing }
        return value
    }

    @MainActor private static func settled(_ sync: PlannerSync) async throws {
        for _ in 0..<150 {
            if !sync.busy { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        throw Failed.timeout
    }
}
