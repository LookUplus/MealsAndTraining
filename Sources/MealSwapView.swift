import SwiftUI

struct MealSwapView: View {
    let ingredients: [String]
    let canRestore: Bool
    let alternatives: (String) -> MealAlternatives
    let apply: (String, MealAlternative) -> Bool
    let restore: () -> Bool

    @Environment(\.dismiss) private var dismiss
    @State private var ingredient: String
    @State private var showProblem = false

    init(ingredients: [String], canRestore: Bool, alternatives: @escaping (String) -> MealAlternatives,
         apply: @escaping (String, MealAlternative) -> Bool, restore: @escaping () -> Bool) {
        self.ingredients = ingredients
        self.canRestore = canRestore
        self.alternatives = alternatives
        self.apply = apply
        self.restore = restore
        _ingredient = State(initialValue: ingredients.first ?? "")
    }

    var body: some View {
        let suggestions = alternatives(ingredient)

        VStack(alignment: .leading, spacing: 15) {
            Text("换食材")
                .font(.title2.weight(.semibold))
                .foregroundStyle(Theme.ink)
                .accessibilityAddTraits(.isHeader)

            Picker("想换掉", selection: $ingredient) {
                ForEach(ingredients, id: \.self) { Text($0).tag($0) }
            }
            .pickerStyle(.menu)
            .onChange(of: ingredient) { _, _ in showProblem = false }

            Text(suggestions.recordedDays > 0
                 ? "优先推荐过去 \(MealAlternatives.historyWindow) 天里记录吃得少的食材。"
                 : "过去 \(MealAlternatives.historyWindow) 天暂无确认记录，先按餐单和库存推荐。")
                .font(.caption)
                .foregroundStyle(Theme.muted)

            if suggestions.choices.isEmpty {
                Text("这项暂时没有符合当天份量和营养要求的替代食材。")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.ink)
                    .padding(.vertical, 14)
            } else {
                ScrollView {
                    VStack(spacing: 7) {
                        ForEach(suggestions.choices) { choice in
                            option(choice, showHistory: suggestions.recordedDays > 0)
                        }
                    }
                    .padding(2)
                }
                .frame(height: min(275, CGFloat(suggestions.choices.count) * 61 + 4))
            }

            if showProblem {
                Text("餐单有更新，请关闭后重新选择。")
                    .font(.caption)
                    .foregroundStyle(Theme.accentInk)
            }

            HStack {
                if canRestore {
                    Button("恢复自动排餐") { finish(restore()) }
                        .plannerButton()
                }
                Spacer()
                Button("取消") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(24)
        .frame(width: 418)
        .background(Theme.canvas)
    }

    private func option(_ choice: MealAlternative, showHistory: Bool) -> some View {
        let portion = choice.portion
        let stock = portion.pantryID == nil ? "需另备" : (choice.unweighedStock ? "库存 · 未称重" : "用库存")
        let history = showHistory ? " · 近 \(MealAlternatives.historyWindow) 天记录 \(choice.recentDays) 天" : ""

        return Button { finish(apply(ingredient, choice)) } label: {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(portion.name)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Theme.ink)
                    Text(stock + history)
                        .font(.caption)
                        .foregroundStyle(Theme.muted)
                }
                Spacer(minLength: 6)
                Text(portion.amount)
                    .font(.system(size: 13).monospacedDigit())
                    .foregroundStyle(Theme.ink)
                Image(systemName: "arrow.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.accentInk)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 9))
            .overlay {
                RoundedRectangle(cornerRadius: 9)
                    .strokeBorder(Theme.line, lineWidth: 1)
                    .allowsHitTesting(false)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("换成\(portion.name)，\(portion.amount)，\(stock + history)")
    }

    private func finish(_ success: Bool) {
        if success { dismiss() }
        else { showProblem = true }
    }
}
