import Foundation
import Observation

@MainActor @Observable
final class PantryStore {
    private(set) var state: PantryState
    @ObservationIgnored private let defaults: UserDefaults
    private static let key = "pantry.v1"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.key), let saved = try? JSONDecoder().decode(PantryState.self, from: data) {
            state = saved
        } else {
            state = PantryState()
        }
    }

    func saveItem(name: String, grams: Int?, weight: FoodWeight, editing id: UUID?) -> Bool {
        var updated = state
        return updated.saveItem(name: name, grams: grams, weight: weight, editing: id, on: .today) && save(updated)
    }

    func markUsedUp(_ id: UUID) {
        var updated = state
        if updated.markUsedUp(id, on: .today) { save(updated) }
    }

    func setDeferred(_ deferred: Bool, for id: UUID) {
        var updated = state
        if updated.setDeferred(deferred, for: id, on: .today) { save(updated) }
    }

    func removeItem(_ id: UUID) {
        var updated = state
        updated.items.removeAll { $0.id == id }
        save(updated)
    }

    func confirm(_ slot: MealSlot, in details: DayDetails) -> Bool {
        let day = details.plan.day
        guard day == .today else { return false }
        var updated = state
        let budget = details.menu.confirmed.count == 1 ? details.snackBudget : nil
        return updated.confirm(details.menu.meals[slot], slot: slot, day: day, snackBudget: budget) && save(updated)
    }

    func undo(slot: MealSlot, day: PlanDay) {
        var updated = state
        if updated.undo(slot: slot, day: day) { save(updated) }
    }

    func customize(_ meal: Meal?, slot: MealSlot, on day: PlanDay) -> Bool {
        guard meal == nil || day == .today else { return false }
        var updated = state
        guard updated.customize(meal, slot: slot, on: day) else { return false }
        return save(updated)
    }

    func recordLateSnack(_ snack: LateSnack, on day: PlanDay) {
        guard !snack.usesStock || day == .today else { return }
        var updated = state
        if updated.recordLateSnack(snack, on: day) { save(updated) }
    }

    func undoLateSnack(on day: PlanDay) {
        var updated = state
        if updated.undoLateSnack(on: day) { save(updated) }
    }

    @discardableResult
    private func save(_ updated: PantryState) -> Bool {
        guard let data = try? JSONEncoder().encode(updated) else { return false }
        replacePlan(updated, encoded: data)
        return true
    }

    func replacePlan(_ updated: PantryState, encoded data: Data) {
        defaults.set(data, forKey: Self.key)
        state = updated
    }
}
