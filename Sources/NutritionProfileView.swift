import SwiftUI

struct NutritionProfileView: View {
    let store: NutritionProfileStore
    let syncing: Bool

    @Environment(\.dismiss) private var dismiss
    @State private var age: String
    @State private var height: String
    @State private var weight: String
    @State private var goalWeight: String
    @State private var equation: EnergyEquation?
    @State private var activity: ActivityLevel
    @State private var goal: NutritionGoal
    @State private var problem: String?
    @State private var originalProfile: NutritionProfile?
    @State private var deleting = false

    init(store: NutritionProfileStore, syncing: Bool = false) {
        self.store = store
        self.syncing = syncing
        let profile = store.profile
        _originalProfile = State(initialValue: profile)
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
                                subtitle: (syncing ? "资料会同步到你的 NAS。" : "资料保存在这台 Mac。")
                                    + "适用于 20–78 岁的一般成年人，孕期和哺乳期需要另外评估。")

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
                    Button(syncing ? "删除个人资料" : "删除本机资料", role: .destructive) { deleting = true }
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
        .alert("删除个人资料？", isPresented: $deleting) {
            Button("取消", role: .cancel) {}
            Button("删除", role: .destructive) {
                guard profileUnchanged() else { return }
                store.clear()
                dismiss()
            }
        } message: {
            Text(syncing ? "删除会同步到 NAS。已有用餐记录和历史备份会保留。" : "删除后将恢复示例份量，已有用餐记录会保留。")
        }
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
        guard profileUnchanged() else { return }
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

    private func profileUnchanged() -> Bool {
        guard store.profile == originalProfile else {
            problem = "个人资料已更新。请关闭后重新打开，核对最新内容。"
            return false
        }
        return true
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
