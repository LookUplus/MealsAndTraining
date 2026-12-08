import SwiftUI

struct LateSnackCard: View {
    let plan: LateSnackPlan
    let record: (LateSnack) -> Void
    let undo: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: "moon.stars.fill")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                    .frame(width: 36, height: 36)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 10))
                    .accessibilityHidden(true)

                Text("晚间加餐")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                Text("\(LateSnackPlan.timeLabel) · 按需")
                    .font(.system(size: 12, weight: .medium).monospacedDigit())
                    .foregroundStyle(Theme.ink)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(Theme.card, in: Capsule())
            }

            if let snack = plan.recorded {
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 5) {
                        Label("已记录加餐", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(Theme.accentInk)
                            .font(.caption.weight(.semibold))
                        serving(snack)
                    }
                    Spacer(minLength: 0)
                    Button("撤销", action: undo)
                        .plannerButton()
                        .accessibilityLabel("撤销这份加餐记录")
                }
                if let total = plan.totalLabel { caption(total) }
            } else {
                if let intake = plan.intakeLabel {
                    Text(intake)
                        .font(.system(size: 12, weight: .semibold).monospacedDigit())
                        .foregroundStyle(Theme.ink)
                }
                caption(plan.message)
                if !plan.choices.isEmpty {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10, alignment: .topLeading), count: 2),
                              alignment: .leading, spacing: 10) {
                        ForEach(plan.choices) { snack in
                            option(snack, isFirst: snack.id == plan.choices.first?.id)
                        }
                    }
                }
            }
        }
        .padding(17)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.evening, in: RoundedRectangle(cornerRadius: 16))
        .overlay {
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(Theme.line, lineWidth: 1)
                .allowsHitTesting(false)
        }
    }

    private func option(_ snack: LateSnack, isFirst: Bool) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(snack.usesStock ? "库存优先" : (isFirst ? "备选搭配" : "合理搭配"))
                .font(.caption.weight(.semibold))
                .foregroundStyle(snack.usesStock ? Theme.accentInk : Theme.muted)
            serving(snack)
            Button { record(snack) } label: {
                Label("记为已吃", systemImage: "plus")
            }
            .plannerButton()
            .accessibilityLabel("记录\(snack.title)为已吃")
            .help(snack.usesStock ? "已登记克数的库存会按这份用量扣减。" : "将这份加餐计入当天记录。")
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 11))
    }

    private func serving(_ snack: LateSnack) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(snack.title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Theme.ink)
            caption(snack.portions)
            caption(snack.nutritionLabel)
            if let stock = snack.stockUsageText {
                Text(stock)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Theme.accentInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func caption(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12))
            .foregroundStyle(Theme.muted)
            .fixedSize(horizontal: false, vertical: true)
    }
}
