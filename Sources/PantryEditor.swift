import SwiftUI

struct PantryEditor: View {
    let store: PantryStore
    let today: PlanDay

    @Environment(\.dismiss) private var dismiss
    @FocusState private var focus: EntryField?
    @State private var name = ""
    @State private var quantity = ""
    @State private var editedID: UUID?
    @State private var originalItem: PantryItem?
    @State private var chosenWeight: FoodWeight?
    @State private var showsResults = true
    @State private var highlightedName: String?
    @State private var saveProblem: String?

    private enum EntryField { case name, grams }

    private var assessment: FoodAssessment { FoodCatalog.assess(name) }
    private var nameIsEmpty: Bool { name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private var gramsText: String {
        quantity.folding(options: .widthInsensitive, locale: Locale(identifier: "zh_CN"))
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
    private var grams: Int? { Int(gramsText) }
    private var validGrams: Bool { gramsText.isEmpty || (grams.map { $0 >= 0 } ?? false) }
    private var listedItems: [PantryItem] {
        let remaining = store.state.items.filter { $0.grams != 0 }
        return remaining.filter { $0.deferral(on: today) != nil }
             + remaining.filter { $0.deferral(on: today) == nil }
             + store.state.items.filter { $0.grams == 0 }
    }

    var body: some View {
        let items = listedItems
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 12) {
                PlannerSectionTitle("家里食材", icon: "basket",
                                    subtitle: "同名食材会累加新增克数。要修改剩余总量，点清单里的编辑。")
                Spacer(minLength: 4)
                Button("完成") { dismiss() }
                    .plannerButton()
                    .keyboardShortcut(.cancelAction)
            }

            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        schedulingNote
                        editor.id("pantry-editor")
                        VStack(alignment: .leading, spacing: 8) {
                            Text("库存清单")
                                .font(.headline)
                                .foregroundStyle(Theme.ink)
                                .accessibilityAddTraits(.isHeader)

                            if items.isEmpty {
                                Text("还没添加食材。")
                                    .font(.callout)
                                    .foregroundStyle(Theme.muted)
                                    .frame(maxWidth: .infinity, minHeight: 70)
                                    .plannerSurface()
                            } else {
                                LazyVStack(spacing: 0) {
                                    ForEach(items) { item in
                                        itemRow(item) { proxy.scrollTo("pantry-editor", anchor: .top) }
                                        if item.id != items.last?.id {
                                            Divider().padding(.horizontal, 14)
                                        }
                                    }
                                }
                                .padding(.vertical, 3)
                                .plannerSurface()
                            }
                        }
                    }
                    .padding(2)
                }
            }
        }
        .padding(22)
        .frame(width: 580, height: 490)
        .background(Theme.canvas)
    }

    private var schedulingNote: some View {
        let startsTomorrow = store.state.newStockStartsTomorrow(on: today)
        let title = startsTomorrow ? "新增食材从明天起排" : "新增食材可排入今天"
        let detail = startsTomorrow ? "今天继续使用先前剩下的份量。" : "确认本餐用量后，再补的食材会留到明天。"
        return HStack(alignment: .center, spacing: 11) {
            Image(systemName: startsTomorrow ? "calendar.badge.clock" : "calendar")
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(Theme.accentInk)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(Theme.ink)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(Theme.muted)
            }
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(startsTomorrow ? Theme.accentWash : Theme.neutralWash, in: RoundedRectangle(cornerRadius: 11))
        .accessibilityElement(children: .combine)
    }

    private var editor: some View {
        let results = showsResults ? FoodCatalog.search(name) : []
        let needsChoice = assessment == .unknown && !nameIsEmpty && !results.isEmpty
        let hasKeyboardChoice = highlightedName != nil && focus == .name

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .bottom, spacing: 11) {
                VStack(alignment: .leading, spacing: 5) {
                    fieldLabel("食材名称")
                    TextField("搜索，例如 酸奶、红薯", text: Binding(get: { name }, set: { newName in
                        name = newName
                        chosenWeight = nil
                        highlightedName = nil
                        showsResults = true
                    }))
                    .accessibilityLabel("食材名称")
                    .focused($focus, equals: .name)
                    .onKeyPress(.downArrow) { moveHighlight(by: 1, in: results) }
                    .onKeyPress(.upArrow) { moveHighlight(by: -1, in: results) }
                    .onKeyPress(.return) {
                        if let picked = results.first(where: { $0.name == highlightedName }) {
                            choose(picked)
                            return .handled
                        }
                        if needsChoice && results.count == 1 {
                            choose(results[0])
                            return .handled
                        }
                        return .ignored
                    }
                }
                VStack(alignment: .leading, spacing: 5) {
                    fieldLabel(editedID == nil ? "新增克数" : "剩余总克数")
                    TextField("可留空", text: $quantity)
                        .accessibilityLabel(editedID == nil ? "新增克数" : "剩余总克数")
                        .focused($focus, equals: .grams)
                }
                .frame(width: 102)

                if editedID != nil {
                    Button("取消编辑", action: reset)
                        .plannerButton()
                }
                Button(editedID == nil ? "添加" : "保存", action: save)
                    .plannerButton(prominent: true)
                    .keyboardShortcut(hasKeyboardChoice ? nil : .defaultAction)
                    .disabled(nameIsEmpty || !validGrams || needsChoice)
            }
            .textFieldStyle(.roundedBorder)
            .controlSize(.large)

            if !results.isEmpty {
                suggestions(results, needsChoice: needsChoice)
            }

            if case .suitable(let food, let suggested) = assessment, food.raw != nil {
                PlannerSegments("称重方式",
                                options: [FoodWeight.raw, FoodWeight.prepared],
                                selection: Binding(get: { chosenWeight ?? suggested }, set: { chosenWeight = $0 }),
                                title: { $0 == .raw ? (food.name == "荞麦面" ? "干重" : "生重") : "熟重" })
                    .frame(maxWidth: 305, alignment: .leading)
            }

            if let saveProblem {
                Text(saveProblem)
                    .font(.caption)
                    .foregroundStyle(Theme.accentInk)
            } else if !validGrams {
                Text("请输入大于或等于 0 的整数克数。")
                    .font(.caption)
                    .foregroundStyle(Theme.accentInk)
            } else if !nameIsEmpty && !needsChoice {
                assessmentNote(assessment)
            }
        }
        .onChange(of: name) { saveProblem = nil }
        .onChange(of: quantity) { saveProblem = nil }
        .onChange(of: chosenWeight) { saveProblem = nil }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .plannerSurface()
    }

    private func suggestions(_ foods: [PantryFood], needsChoice: Bool) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(needsChoice ? "选择实际有的食材" : "可选食材")
                .font(.caption.weight(.medium))
                .foregroundStyle(Theme.muted)

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 1) {
                        ForEach(foods, id: \.name) { food in
                            Button { choose(food) } label: {
                                HStack(spacing: 5) {
                                    Text(food.name)
                                        .font(.system(size: 13, weight: .medium))
                                        .foregroundStyle(Theme.ink)
                                    Spacer()
                                    if food.group == .yogurt {
                                        Text("蛋白质 \(food.prepared.protein.formatted()) 克 / 100 克")
                                            .font(.caption)
                                            .foregroundStyle(Theme.muted)
                                    }
                                    if food.group == .shake {
                                        Text(RuofanShake.variant)
                                            .font(.caption)
                                            .foregroundStyle(Theme.muted)
                                    }
                                    Image(systemName: "plus.circle")
                                        .font(.system(size: 13))
                                        .foregroundStyle(Theme.accentInk)
                                        .accessibilityHidden(true)
                                }
                                .padding(.horizontal, 9)
                                .frame(height: 31)
                                .background(highlightedName == food.name ? Theme.accentWash : .clear,
                                            in: RoundedRectangle(cornerRadius: 6))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(highlightedName == food.name ? .isSelected : [])
                            .id(food.name)
                        }
                    }
                    .padding(3)
                }
                .frame(height: CGFloat(min(foods.count, nameIsEmpty ? 2 : 4)) * 32 + 6)
                .background(Theme.canvas, in: RoundedRectangle(cornerRadius: 8))
                .onChange(of: highlightedName) { _, candidate in
                    if let candidate { proxy.scrollTo(candidate, anchor: .center) }
                }
            }
            .accessibilityLabel("食材搜索候选")
        }
    }

    private func moveHighlight(by offset: Int, in foods: [PantryFood]) -> KeyPress.Result {
        guard !foods.isEmpty else { return .ignored }
        if let index = foods.firstIndex(where: { $0.name == highlightedName }) {
            highlightedName = foods[(index + offset + foods.count) % foods.count].name
        } else {
            highlightedName = (offset > 0 ? foods.first : foods.last)?.name
        }
        return .handled
    }

    private func choose(_ food: PantryFood) {
        if case .suitable(let matched, let suggested) = assessment, matched.name == food.name {
            chosenWeight = chosenWeight ?? suggested
        } else {
            chosenWeight = nil
        }
        name = food.name
        highlightedName = nil
        showsResults = false
        focus = .grams
    }

    private func fieldLabel(_ title: String) -> some View {
        Text(title).font(.caption.weight(.medium)).foregroundStyle(Theme.muted)
    }

    private func itemRow(_ item: PantryItem, revealEditor: @escaping () -> Void) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                Text(item.name)
                    .font(.headline)
                    .foregroundStyle(Theme.ink)
                switch item.assessment {
                case .suitable:
                    EmptyView()
                case .excluded, .unknown:
                    assessmentNote(item.assessment)
                }
            }
            Spacer(minLength: 1)
            VStack(alignment: .trailing, spacing: 5) {
                Text(item.amountText)
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(Theme.muted)
                if let deferred = item.deferredLabel(on: today) {
                    Text(deferred)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Theme.accentInk)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Theme.accentWash, in: Capsule())
                }
            }
            .fixedSize(horizontal: true, vertical: false)

            Button {
                revealEditor()
                editedID = item.id
                originalItem = item
                name = item.name
                quantity = item.grams.map(String.init) ?? ""
                chosenWeight = item.weight
                showsResults = item.assessment == .unknown
                highlightedName = nil
                focus = .name
            } label: {
                Image(systemName: "pencil")
            }
            .accessibilityLabel("编辑\(item.name)")
            .help("编辑\(item.name)")

            Menu {
                if item.canBePlanned {
                    if item.deferral(on: today) != nil {
                        Button("改为今天起排", systemImage: "calendar") { store.setDeferred(false, for: item.id) }
                    } else {
                        Button("从明天起排", systemImage: "calendar.badge.clock") { store.setDeferred(true, for: item.id) }
                    }
                    Button("标记用完", systemImage: "checkmark.circle") {
                        store.markUsedUp(item.id)
                        if editedID == item.id { reset() }
                    }
                    Divider()
                }
                Button(role: .destructive) {
                    store.removeItem(item.id)
                    if editedID == item.id { reset() }
                } label: {
                    Label("移除", systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel("管理\(item.name)")
            .help("管理\(item.name)")
        }
        .accessibilityElement(children: .contain)
        .buttonStyle(.borderless)
        .foregroundStyle(Theme.muted)
        .padding(.horizontal, 13)
        .padding(.vertical, 10)
    }

    private func assessmentNote(_ assessment: FoodAssessment) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            switch assessment {
            case .suitable:
                Image(systemName: "checkmark.circle").foregroundStyle(Theme.accentInk).accessibilityHidden(true)
            case .excluded:
                Image(systemName: "nosign").foregroundStyle(Theme.accentInk).accessibilityHidden(true)
            case .unknown:
                Image(systemName: "questionmark.circle").foregroundStyle(Theme.muted).accessibilityHidden(true)
            }
            Text(assessment.message)
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.caption)
    }

    private func save() {
        guard !nameIsEmpty, validGrams else { return }
        if let editedID, store.state.items.first(where: { $0.id == editedID }) != originalItem {
            saveProblem = "这项库存已更新。请重新选择清单中的食材，再修改剩余总量。"
            return
        }
        if assessment == .unknown && !FoodCatalog.search(name).isEmpty { return }
        var weight = FoodWeight.prepared
        if case .suitable(let food, let suggested) = assessment, food.raw != nil {
            weight = chosenWeight ?? suggested
        }
        guard store.saveItem(name: name, grams: grams, weight: weight, editing: editedID) else {
            saveProblem = editedID == nil
                ? "无法累加这笔库存。请确认新旧两笔都有明确克数，或编辑清单中的食材并填写剩余总量。"
                : "无法保存。请检查清单中是否已有同名、同称重方式的食材。"
            return
        }
        reset()
        showsResults = false
        focus = .name
    }

    private func reset() {
        saveProblem = nil
        editedID = nil
        originalItem = nil
        name = ""
        quantity = ""
        chosenWeight = nil
        showsResults = true
        highlightedName = nil
    }
}
