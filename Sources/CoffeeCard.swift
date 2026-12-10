import SwiftUI

struct CoffeeCard: View {
    let plan: CoffeePlan
    let store: CoffeeStore
    let day: PlanDay
    let today: PlanDay
    let isAway: Bool
    let hasRecordedMeal: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 9) {
                Image(systemName: "cup.and.saucer")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Theme.accentInk)
                    .frame(width: 34, height: 34)
                    .background(Theme.accentWash, in: RoundedRectangle(cornerRadius: 9))
                    .accessibilityHidden(true)

                Text("咖啡")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                    .accessibilityAddTraits(.isHeader)

                Spacer(minLength: 8)

                HStack(spacing: 3) {
                    ForEach(CoffeeChoice.allCases) { choice in
                        option(choice)
                    }
                }
                .padding(3)
                .background(Theme.canvas, in: RoundedRectangle(cornerRadius: 9))

                if let serving = plan.serving {
                    let canSaveDefault = store.preferences.usual != serving
                    let canReset = day >= today && (!hasRecordedMeal || canSaveDefault) &&
                        store.preferences.usual != nil && store.preferences.byDate[day.key] != nil
                    if canSaveDefault || canReset {
                        Menu {
                            if canSaveDefault {
                                Button("设为每日默认") { store.setUsual(serving) }
                            }
                            if canReset {
                                Button("使用每日默认") { store.useUsual(on: day, withRecordedMeal: hasRecordedMeal) }
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                                .foregroundStyle(Theme.muted)
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                        .accessibilityLabel("咖啡默认设置")
                        .help("设置每天默认喝的咖啡")
                    } else if day >= today && store.preferences.usual == serving {
                        Text("每日默认")
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.muted)
                    }
                }
            }

            if let serving = plan.serving, serving.choice == .latte {
                HStack(spacing: 12) {
                    Stepper(value: Binding(get: { serving.latteMilkGrams }, set: { grams in
                        store.changeMilk(to: grams, on: day, today: today)
                    }), in: CoffeeServing.milkRange, step: 25) {
                        Text("牛奶 \(serving.latteMilkGrams) 克")
                            .font(.system(size: 12, weight: .medium).monospacedDigit())
                            .foregroundStyle(Theme.ink)
                    }
                    .controlSize(.small)
                    .fixedSize()
                    .accessibilityLabel("拿铁奶量")
                    .accessibilityValue("\(serving.latteMilkGrams) 克")

                    Text(plan.milkDetail(isAway: isAway))
                        .font(.system(size: 12).monospacedDigit())
                        .foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.leading, 43)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 14))
        .overlay {
            RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.line, lineWidth: 1).allowsHitTesting(false)
        }
    }

    private func option(_ choice: CoffeeChoice) -> some View {
        let selected = plan.serving?.choice == choice
        return Button { store.choose(choice, on: day, today: today) } label: {
            Text(choice.title)
                .font(.system(size: 12, weight: selected ? .semibold : .medium))
                .foregroundStyle(selected ? Theme.accentInk : Theme.muted)
                .padding(.vertical, 6)
                .padding(.horizontal, 8)
                .background(selected ? Theme.accentWash : .clear, in: RoundedRectangle(cornerRadius: 6))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
