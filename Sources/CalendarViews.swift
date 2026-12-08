import SwiftUI

struct PlannerSidebar: View {
    @Binding var month: PlanDay
    let today: PlanDay
    let selection: PlanDay
    let awayDays: Set<PlanDay>
    let sickDays: Set<PlanDay>
    let week: [DayPlan]
    let select: (PlanDay) -> Void
    let openDateRange: () -> Void
    @Binding var isAway: Bool
    @Binding var isSick: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack {
                    Label("日历", systemImage: "calendar")
                        .font(.headline)
                        .foregroundStyle(Theme.ink)
                    Spacer()
                    Button("今天") { select(today) }
                        .plannerButton()
                        .controlSize(.small)
                        .keyboardShortcut("t", modifiers: [.command, .shift])
                        .help("回到今天")
                }

                MonthCalendar(month: $month, today: today, selection: selection,
                              awayDays: awayDays, sickDays: sickDays, select: select)

                VStack(alignment: .leading, spacing: 10) {
                    dayToggle("这天出门在外", icon: "suitcase.rolling", isOn: $isAway)
                    dayToggle("这天生病休息", icon: "cross.fill", isOn: $isSick)

                    Button(action: openDateRange) {
                        Label("批量标记日期…", systemImage: "calendar.badge.plus")
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .plannerButton()
                    .controlSize(.large)
                    .help("标记或取消一段出门或生病休息日期")
                }

                Rectangle().fill(Theme.line).frame(height: 1)

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("一周训练")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Theme.ink)
                        Spacer()
                        Text("\(selection.weekStart.month)/\(selection.weekStart.day)–\(week[6].day.month)/\(week[6].day.day)")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(Theme.muted)
                    }
                    .padding(.bottom, 3)

                    ForEach(week) { plan in
                        weekRow(plan)
                    }
                }
            }
            .padding(.horizontal, 21)
            .padding(.vertical, 22)
        }
        .frame(width: 280)
        .frame(maxHeight: .infinity)
        .background(Theme.sidebar)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("日历和一周训练")
    }

    private func dayToggle(_ title: String, icon: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            Label(title, systemImage: icon)
                .font(.system(size: 13, weight: .medium))
        }
        .toggleStyle(.switch)
        .tint(Theme.accentInk)
        .controlSize(.small)
        .foregroundStyle(Theme.ink)
    }

    private func weekRow(_ plan: DayPlan) -> some View {
        Button { select(plan.day) } label: {
            HStack(spacing: 9) {
                Text(plan.day.shortWeekdayTitle)
                    .foregroundStyle(Theme.muted)
                    .frame(width: 27, alignment: .leading)
                Image(systemName: plan.isSick ? "cross.fill" : plan.workout.icon)
                    .foregroundStyle(plan.isAway || plan.isSick ? Theme.accentInk : Theme.muted)
                    .frame(width: 15)
                    .accessibilityHidden(true)
                Text(plan.weeklyWorkoutTitle)
                    .fontWeight(plan.day == selection ? .semibold : .regular)
                    .foregroundStyle(Theme.ink)
                Spacer(minLength: 4)
                if let minutes = plan.workout.minutes, !plan.isAway {
                    Text("\(minutes) 分")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(Theme.muted)
                }
            }
            .font(.system(size: 12))
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(plan.day == selection ? Theme.accentWash : .clear,
                        in: RoundedRectangle(cornerRadius: 7))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(plan.day == selection ? .isSelected : [])
    }
}

private struct MonthCalendar: View {
    @Binding var month: PlanDay
    let today: PlanDay
    let selection: PlanDay
    let awayDays: Set<PlanDay>
    let sickDays: Set<PlanDay>
    let select: (PlanDay) -> Void

    private let columns = Array(repeating: GridItem(.flexible(minimum: 25), spacing: 2), count: 7)

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 3) {
                Text(month.monthTitle)
                    .font(.system(size: 18, weight: .semibold).monospacedDigit())
                    .foregroundStyle(Theme.ink)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                monthButton("chevron.left", label: "上个月", offset: -1)
                monthButton("chevron.right", label: "下个月", offset: 1)
            }

            LazyVGrid(columns: columns, spacing: 3) {
                ForEach(PlanDay.weekdays, id: \.self) { weekday in
                    Text(weekday)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Theme.muted)
                        .frame(height: 22)
                        .accessibilityHidden(true)
                }

                ForEach(month.monthGrid) { day in
                    dayButton(day)
                }
            }

            HStack(spacing: 12) {
                HStack(spacing: 5) {
                    Circle().fill(Theme.accentInk).frame(width: 5, height: 5)
                    Text("已标记出门")
                }
                Label("生病休息", systemImage: "cross.fill")
            }
            .font(.caption)
            .foregroundStyle(Theme.muted)
            .padding(.top, 2)
            .accessibilityHidden(true)
        }
    }

    private func monthButton(_ symbol: String, label: String, offset: Int) -> some View {
        Button { month = month.addingMonths(offset) } label: {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Theme.muted)
                .frame(width: 23, height: 26)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .help(label)
    }

    private func dayButton(_ day: PlanDay) -> some View {
        let isSelected = day == selection
        let isToday = day == today
        let isAway = awayDays.contains(day)
        let isSick = sickDays.contains(day)
        let hasMark = isAway || isSick
        let location = isAway ? "出门在外" : "在家"
        let status = isSick ? "\(location) · 生病休息" : location

        return Button { select(day) } label: {
            ZStack(alignment: .bottom) {
                if isSelected {
                    Circle().fill(Theme.accent)
                } else if isAway {
                    Circle().fill(Theme.accentWash)
                } else if isSick {
                    Circle().fill(Theme.neutralWash)
                }
                if isToday && !isSelected {
                    Circle().strokeBorder(Theme.accentInk, lineWidth: 1)
                }
                Text("\(day.day)")
                    .font(.system(size: 13, weight: isSelected || isToday ? .semibold : .medium).monospacedDigit())
                    .foregroundStyle(isSelected ? Theme.onAccent : (day.month == month.month ? Theme.ink : Theme.muted.opacity(0.7)))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.bottom, hasMark ? 5 : 0)
                if hasMark {
                    HStack(spacing: 3) {
                        if isAway { Circle().frame(width: 4, height: 4) }
                        if isSick {
                            Image(systemName: "cross.fill")
                                .font(.system(size: 7, weight: .semibold))
                        }
                    }
                    .foregroundStyle(isSelected ? Theme.onAccent : Theme.accentInk)
                    .padding(.bottom, 2)
                    .accessibilityHidden(true)
                }
            }
            .frame(width: 31, height: 31)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(day.accessibilityTitle)
        .accessibilityValue(status)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .help("\(day.dateTitle) · \(status)")
    }
}

struct DateRangeEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var mark = CalendarMark.away
    @State private var enabled = true
    @State private var start: Date
    @State private var end: Date

    private let apply: (CalendarMark, Bool, PlanDay, PlanDay) -> Void

    init(day: PlanDay, apply: @escaping (CalendarMark, Bool, PlanDay, PlanDay) -> Void) {
        _start = State(initialValue: day.date)
        _end = State(initialValue: day.date)
        self.apply = apply
    }

    var body: some View {
        let first = PlanDay(start)
        let last = PlanDay(end)
        let isValid = first <= last

        VStack(alignment: .leading, spacing: 19) {
            Text("批量标记日期")
                .font(.title2.weight(.semibold))
                .foregroundStyle(Theme.ink)

            VStack(spacing: 9) {
                Picker("标记类型", selection: $mark) {
                    Text("出门在外").tag(CalendarMark.away)
                    Text("生病休息").tag(CalendarMark.sick)
                }
                Picker("标记操作", selection: $enabled) {
                    Text(mark == .away ? "标记出门" : "标记休息").tag(true)
                    Text(mark == .away ? "改为在家" : "取消休息标记").tag(false)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            Grid(alignment: .leading, horizontalSpacing: 28, verticalSpacing: 14) {
                GridRow {
                    Text("开始日期")
                    DatePicker("开始日期", selection: $start, displayedComponents: .date)
                        .labelsHidden()
                }
                GridRow {
                    Text("结束日期")
                    DatePicker("结束日期", selection: $end, displayedComponents: .date)
                        .labelsHidden()
                }
            }
            .onChange(of: first) { _, value in
                if value > PlanDay(end) { end = value.date }
            }

            if !isValid {
                Text("结束日期应为开始当天或之后。")
                    .font(.caption)
                    .foregroundStyle(Theme.accentInk)
            }

            HStack(spacing: 10) {
                Spacer()
                Button("取消") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("保存") {
                    apply(mark, enabled, first, last)
                    dismiss()
                }
                .plannerButton(prominent: true)
                .keyboardShortcut(.defaultAction)
                .disabled(!isValid)
            }
        }
        .padding(25)
        .frame(width: 370)
    }
}
