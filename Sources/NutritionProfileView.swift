import SwiftUI

struct NutritionProfileView: View {
    let store: NutritionProfileStore

    @Environment(\.dismiss) private var dismiss
    @State private var age: String
    @State private var height: String
    @State private var weight: String
    @State private var goalWeight: String
    @State private var equation: EnergyEquation?
    @State private var activity: ActivityLevel
    @State private var goal: NutritionGoal
    @State private var problem: String?

    init(store: NutritionProfileStore) {
        self.store = store
        let profile = store.profile
        _age = State(initialValue: profile.map { String($0.age) } ?? "")
        _height = State(initialValue: Self.format(profile?.heightCM))
        _weight = State(initialValue: Self.format(profile?.weightKG))
        _goalWeight = State(initialValue: Self.format(profile?.goalWeightKG))
        _equation = State(initialValue: profile?.equation)
        _activity = State(initialValue: profile?.activity ?? .moderate)
        _goal = State(initialValue: profile?.goal ?? .maintain)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            PlannerSectionTitle("饮食目标", icon: "target",
                                subtitle: "资料保存在这台 Mac。适用于 20–78 岁的一般成年人，孕期和哺乳期需要另外评估。")

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(alignment: .top, spacing: 12) {
                            numberField("年龄（岁）", value: $age)
                            numberField("身高（厘米）", value: $height)
                            numberField("当前体重（公斤）", value: $weight)
                        }

                        Divider()

                        Picker("能量估算公式", selection: $equation) {
                            Text("请选择").tag(nil as EnergyEquation?)
                            ForEach(EnergyEquation.allCases) { entry in
                                Text(entry.title).tag(Optional(entry))
                            }
                        }
                        .pickerStyle(.segmented)

                        Picker("日常活动量", selection: $activity) {
                            ForEach(ActivityLevel.allCases) { entry in Text(entry.title).tag(entry) }
                        }
                        .pickerStyle(.menu)

                        Picker("体重目标", selection: $goal) {
                            ForEach(NutritionGoal.allCases) { entry in Text(entry.title).tag(entry) }
                        }
                        .pickerStyle(.segmented)

                        if goal != .maintain {
                            numberField("目标体重（公斤）", value: $goalWeight)
                                .frame(maxWidth: 165)
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .plannerSurface()

                    if let targets = draft.flatMap({ try? $0.targets() }) {
                        Label(targets.summary, systemImage: "fork.knife")
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(Theme.accentInk)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityLabel(targets.summary)
                            .padding(.horizontal, 4)
                    }
                }
                .padding(2)
            }

            if let problem {
                Label(problem, systemImage: "exclamationmark.circle")
                    .font(.callout)
                    .foregroundStyle(Theme.accentInk)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 10) {
                if store.profile != nil {
                    Button("删除本机资料", role: .destructive) {
                        store.clear()
                        dismiss()
                    }
                }
                Spacer()
                Button("取消") { dismiss() }
                    .plannerButton()
                    .keyboardShortcut(.cancelAction)
                Button("保存并排餐", action: save)
                    .plannerButton(prominent: true)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(width: 530, height: 452)
        .background(Theme.canvas)
    }

    private func numberField(_ title: String, value: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.caption)
                .foregroundStyle(Theme.muted)
            TextField("", text: value)
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
                .monospacedDigit()
                .accessibilityLabel(title)
        }
    }

    private var draft: NutritionProfile? {
        guard let age = Int(Self.number(age)), let height = Double(Self.number(height)),
              let weight = Double(Self.number(weight)), let equation else { return nil }
        let target = goal == .maintain ? nil : Double(Self.number(goalWeight))
        return NutritionProfile(age: age, heightCM: height, weightKG: weight, goalWeightKG: target,
                                equation: equation, activity: activity, goal: goal)
    }

    private func save() {
        guard let draft else {
            problem = "请填写年龄、身高和体重，并选择能量估算公式。"
            return
        }
        do {
            try store.save(draft)
            dismiss()
        } catch {
            problem = error.localizedDescription
        }
    }

    private static func number(_ value: String) -> String {
        value.folding(options: .widthInsensitive, locale: Locale(identifier: "zh_CN"))
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".")
    }

    private static func format(_ value: Double?) -> String {
        value?.formatted(.number.grouping(.never)) ?? ""
    }
}
