import AppKit
import CoreLocation
import ServiceManagement
import SwiftUI
import UserNotifications

struct PlannerSettings: View {
    let runtime: PlannerRuntime
    @Environment(\.openWindow) private var openWindow

    @State private var cityQuery = ""
    @State private var suggestions: [ForecastPlace] = []
    @State private var citySearch: Task<Void, Never>?
    @State private var searchNote: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                PlannerSectionTitle("天气与通知", icon: "cloud.sun")

                section("晚间天气", icon: "cloud.sun") {
                    Text(runtime.forecast.title)
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(Theme.ink)
                    caption(runtime.forecast.statusText)

                    HStack(spacing: 8) {
                        Button("使用本机定位") { runtime.forecast.useDeviceLocation() }
                            .plannerButton()
                        Button("刷新预报") { runtime.refresh(force: true) }
                            .plannerButton()
                            .disabled(runtime.forecast.isUpdating)
                        if [.denied, .restricted].contains(runtime.forecast.authorization) {
                            Button("系统设置", action: openSystemSettings)
                                .plannerButton()
                        }
                    }

                    HStack(spacing: 8) {
                        TextField("城市名或拼音", text: $cityQuery)
                            .textFieldStyle(.roundedBorder)
                            .accessibilityLabel("搜索预报城市")
                            .onSubmit(searchCities)
                            .onChange(of: trimmedQuery) { _, _ in resetSearch() }
                        Button("搜索", action: searchCities)
                            .plannerButton()
                            .disabled(citySearch != nil || trimmedQuery.count < 2)
                    }
                    if let searchNote { caption(searchNote) }
                    ForEach(suggestions) { place in
                        Button {
                            runtime.forecast.selectCity(place)
                            suggestions = []
                            searchNote = nil
                        } label: {
                            HStack {
                                Text(place.displayName)
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(Theme.accentInk)
                                    .accessibilityHidden(true)
                            }
                            .padding(.vertical, 6)
                            .padding(.horizontal, 9)
                            .background(Theme.neutralWash, in: RoundedRectangle(cornerRadius: 8))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(Theme.ink)
                    }

                    HStack(spacing: 8) {
                        Link("天气数据由 Open-Meteo 提供", destination: OpenMeteo.sourceURL)
                        if !suggestions.isEmpty {
                            Link("地名数据 GeoNames", destination: URL(string: "https://www.geonames.org/")!)
                        }
                    }
                    .font(.caption)
                }

                section("运动通知", icon: "bell") {
                    caption(runtime.notifications.statusText)
                    if runtime.notifications.enabled && runtime.notifications.hasPermission {
                        Button("暂停运动通知") { Task { await runtime.setNotificationEnabled(false) } }
                            .plannerButton()
                    } else if runtime.notifications.authorization == .denied {
                        Button("打开系统设置", action: openSystemSettings)
                            .plannerButton()
                    } else {
                        Button("启用运动通知") { Task { await runtime.setNotificationEnabled(true) } }
                            .plannerButton(prominent: true)
                    }
                }

                section("NAS 同步", icon: runtime.sync.icon) {
                    HStack {
                        caption(runtime.sync.status)
                        Spacer()
                        Button(runtime.sync.account == nil ? "连接飞牛…" : "管理同步…") {
                            openWindow(id: "nas-sync")
                        }
                        .plannerButton()
                    }
                }

                section("后台运行", icon: "menubar.rectangle") {
                    Text("图标显示位置")
                        .font(.callout.weight(.medium))
                    Picker("图标显示位置", selection: Binding(get: { runtime.iconPlacement },
                                                             set: { runtime.setIconPlacement($0) })) {
                        ForEach(AppIconPlacement.allCases) { placement in
                            Text(placement.title).tag(placement)
                        }
                    }
                    .labelsHidden()
                    .accessibilityLabel("图标显示位置")
                    .pickerStyle(.segmented)
                    if runtime.iconPlacement == .automatic {
                        caption("菜单栏图标常驻，Dock 栏图标随主窗口开关。")
                    } else if runtime.iconPlacement == .hidden {
                        caption("可从访达的「应用程序」重新打开 Meals & Training 主窗口。")
                    }
                    if let problem = runtime.iconPlacementProblem { caption(problem) }
                    caption("关闭主窗口后，后台仍会更新预报和提醒。")
                    if let problem = runtime.loginProblem { caption(problem) }
                    switch runtime.loginStatus {
                    case .enabled:
                        Button("关闭登录时启动") { runtime.setLaunchAtLogin(false) }
                            .plannerButton()
                    case .requiresApproval:
                        Button("在系统设置批准登录项") { SMAppService.openSystemSettingsLoginItems() }
                            .plannerButton()
                    default:
                        Button("开启登录时启动") { runtime.setLaunchAtLogin(true) }
                            .plannerButton()
                    }
                }
            }
            .padding(22)
        }
        .frame(width: 514, height: 520)
        .background(Theme.canvas)
        .onDisappear { resetSearch() }
    }

    private var trimmedQuery: String { cityQuery.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func searchCities() {
        let query = trimmedQuery
        guard query.count >= 2, citySearch == nil else { return }
        suggestions = []
        searchNote = "正在搜索城市…"
        citySearch = Task { @MainActor in
            defer { if !Task.isCancelled { citySearch = nil } }
            do {
                let cleaned = query.hasSuffix("市") && query.count > 2 ? String(query.dropLast()) : query
                let results = try await OpenMeteo.search(cleaned)
                guard !Task.isCancelled, trimmedQuery == query else { return }
                suggestions = results
                searchNote = results.isEmpty ? "请试试城市的拼音或英文名。" : "选择用于晚间预报的城市。"
            } catch {
                guard !Task.isCancelled, trimmedQuery == query else { return }
                searchNote = "暂时搜不到城市，请稍后重试。"
            }
        }
    }

    private func resetSearch() {
        citySearch?.cancel()
        citySearch = nil
        suggestions = []
        searchNote = nil
    }

    private func openSystemSettings() {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.systempreferences") {
            NSWorkspace.shared.open(url)
        }
    }

    private func section<Content: View>(_ title: String, icon: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 9) {
                PlannerIcon(icon, size: 29)
                    .accessibilityHidden(true)
                Text(title)
                    .font(.headline)
                    .foregroundStyle(Theme.ink)
                    .accessibilityAddTraits(.isHeader)
            }
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .plannerSurface()
    }

    private func caption(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(Theme.muted)
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct PlannerStatusMenu: View {
    let runtime: PlannerRuntime

    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        let today = PlanDay.today
        let plan = runtime.training.week(containing: today)[today.weekdayIndex]
        Text("今天 · \(plan.workout.title)")
        if let weather = plan.forecast { Text(weather.summary) }
        Button("打开计划") {
            NSApp.activate(ignoringOtherApps: true)
            openWindow(id: "planner")
        }
        Button("刷新天气") { runtime.refresh(force: true) }
        Button("NAS 同步…") {
            NSApp.activate(ignoringOtherApps: true)
            openWindow(id: "nas-sync")
        }
        Button("天气与通知…") {
            NSApp.activate(ignoringOtherApps: true)
            openSettings()
        }
        Divider()
        Button("退出 Meals & Training") { NSApp.terminate(nil) }
    }
}
