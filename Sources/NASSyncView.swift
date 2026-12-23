import SwiftUI
import WebKit

struct NASSyncView: View {
    let sync: PlannerSync
    @State private var target = ""
    @State private var login: SignIn?
    @State private var prompt: Prompt?
    @State private var copied = false

    private enum Prompt: Identifiable, Equatable {
        case disconnect, useLocal, useRemote, restore(URL)

        var id: String { title }
        var title: String {
            switch self {
            case .disconnect: "断开 NAS 同步？"
            case .useLocal: "用这台 Mac 的计划替换 NAS 上的计划？"
            case .useRemote: "用 NAS 的计划替换本机计划？"
            case .restore: "从备份恢复本机计划？"
            }
        }
        var detail: String {
            switch self {
            case .disconnect: "停止同步并清除此 App 里的飞牛登录状态。两端的计划和备份都会保留。"
            case .useLocal: "手机下次刷新时会看到这台 Mac 的版本。替换前会在本机备份 NAS 版本。"
            case .useRemote: "本机会先备份当前计划，再载入 NAS 版本。"
            case .restore: "会先备份本机当前计划。已连接的 NAS 如有不同版本，需核对后再同步。"
            }
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                PlannerSectionTitle("NAS 同步", icon: sync.icon, subtitle: sync.status)
                if let issue = sync.issue {
                    Label(issue.message, systemImage: "exclamationmark.circle")
                        .font(.callout).foregroundStyle(Theme.accentInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let address = sync.address {
                    connection(address)
                    if let conflict = sync.conflict { versions(conflict) }
                    if sync.account?.lastSync != nil { mobile(address) }
                } else {
                    setup
                }
                if !sync.copies.isEmpty { history }
            }
            .padding(22)
        }
        .background(Theme.canvas)
        .frame(minWidth: 470, minHeight: 412)
        .sheet(item: $login) { signIn in
            SignInView(session: signIn) {
                guard login?.bridge === signIn.bridge else { return }
                login = nil
                guard !signIn.reconnect || sync.account?.storeID == signIn.id else { return }
                sync.connect(to: signIn.bridge.address, storeID: signIn.id, using: signIn.bridge)
            }
            .onAppear { sync.loginWindowOpen = true }
            .onDisappear { sync.loginWindowOpen = false }
        }
        .alert(item: $prompt) { action in
            Alert(title: Text(action.title), message: Text(action.detail),
                  primaryButton: .destructive(Text(action == .disconnect ? "断开" : "确认替换")) {
                      switch action {
                      case .disconnect:
                          copied = false
                          target = ""
                          sync.disconnect()
                      case .restore(let url): sync.restore(url)
                      case .useLocal: sync.request(choice: .local)
                      case .useRemote: sync.request(choice: .remote)
                      }
                  },
                  secondaryButton: .cancel(Text("取消")))
        }
    }

    private var setup: some View {
        Group {
            card("连接你的飞牛", icon: "externaldrive") {
                TextField("输入 FN ID 或 FN Connect 网址", text: $target)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityLabel("飞牛 FN ID 或 HTTPS 地址")
                    .onSubmit(connect)
                if let address = NASAddress(target) {
                    note("将登录 \(address.host)，请确认这是你自己的 NAS。")
                } else {
                    note(target.isEmpty ? "请先在 NAS 上安装 Meals & Training，再用飞牛账号登录。" : "请输入有效的 FN ID，或以 .fnos.net 结尾的飞牛 HTTPS 网址。")
                }
                Button("登录飞牛…", action: connect)
                    .plannerButton(prominent: true)
                    .disabled(NASAddress(target) == nil)
            }
            card("同步哪些内容", icon: "lock.shield") {
                note("个人资料、饮食目标、库存、用餐记录、咖啡、日历和训练安排会在设备间同步。晚间预报从 Mac 发往 NAS，不包含城市和定位坐标。")
                note("开启后，关闭主窗口仍可同步。退出 Mac App 后，手机可独立使用，下次启动时再同步。")
                note("NAS 保留上一版计划。替换本机计划前会在 Mac 备份，最多保留 10 份。")
            }
        }
    }

    private func connection(_ address: NASAddress) -> some View {
        card(address.host, icon: "externaldrive.connected.to.line.below") {
            note("修改会自动同步。离线时可以继续在 Mac 上记录。")
            HStack(spacing: 10) {
                if sync.issue == .login || sync.issue == .denied {
                    Button("重新登录…") { login = SignIn(address, id: sync.account?.storeID) }
                        .plannerButton(prominent: true)
                } else {
                    Button("立即同步") { sync.request() }
                        .plannerButton(prominent: true)
                }
                if sync.busy { ProgressView().controlSize(.small) }
                Spacer()
                Button("断开同步…") { prompt = .disconnect }.plannerButton()
            }
            .disabled(sync.busy)
        }
    }

    private func mobile(_ address: NASAddress) -> some View {
        card("在手机上打开", icon: "iphone") {
            HStack(spacing: 14) {
                SharingQRCode(url: address.mobile, label: "NAS 手机版二维码").equatable()
                VStack(alignment: .leading, spacing: 10) {
                    note("在登录过飞牛的浏览器打开，再添加到主屏幕。链接不含登录凭据。")
                    Text(address.mobile.absoluteString)
                        .font(.caption.monospaced())
                        .foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                    Button(copied ? "已复制链接" : "复制链接") {
                        NSPasteboard.general.clearContents()
                        copied = NSPasteboard.general.setString(address.mobile.absoluteString, forType: .string)
                    }
                    .plannerButton()
                }
            }
        }
    }

    private func versions(_ conflict: NASConflict) -> some View {
        card("两端的计划不同", icon: "arrow.triangle.branch") {
            note("自动同步已暂停。请选择要保留的完整计划，替换前会自动备份。")
            Text("这台 Mac").font(.callout.bold())
            note(conflict.local.summary)
            if let remote = conflict.remote.document {
                Text("NAS · \(Date(timeIntervalSince1970: Double(conflict.remote.updatedAt) / 1000).formatted())")
                    .font(.callout.bold())
                note(remote.summary)
                let changes = conflict.differences
                if !changes.isEmpty {
                    Divider()
                    Text("主要差异 · Mac / NAS").font(.callout.bold())
                    ForEach(changes.indices, id: \.self) { index in note(changes[index]) }
                }
            } else {
                note("NAS 上没有计划。可重新上传本机计划，或先断开同步。")
            }
            HStack {
                Button("保留 Mac 版本…") { prompt = .useLocal }.plannerButton()
                if conflict.remote.document != nil {
                    Button("保留 NAS 版本…") { prompt = .useRemote }.plannerButton()
                }
            }
            .disabled(sync.busy)
        }
    }

    private var history: some View {
        card("本机备份", icon: "clock.arrow.circlepath") {
            note("自动保存最近 10 份被替换的计划。备份可能包含个人资料。")
            HStack {
                Menu("恢复备份…") {
                    ForEach(sync.copies, id: \.self) { url in
                        Button(copyLabel(url)) { prompt = .restore(url) }
                    }
                }
                .fixedSize().disabled(sync.busy)
                Button("在访达中显示") { NSWorkspace.shared.activateFileViewerSelecting(sync.copies) }
                    .plannerButton()
            }
        }
    }

    private func copyLabel(_ url: URL) -> String {
        let fields = url.lastPathComponent.split(separator: "-")
        guard fields.count >= 3, let time = Double(fields[1]) else { return url.lastPathComponent }
        let stamp = Date(timeIntervalSince1970: time / 1000)
        return "\(fields[2]) · \(stamp.formatted(date: .abbreviated, time: .standard))"
    }

    private func connect() {
        if let address = NASAddress(target) { login = SignIn(address) }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.callout)
            .foregroundStyle(Theme.muted)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func card<Content: View>(_ title: String, icon: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 9) {
                PlannerIcon(icon, size: 28)
                Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            }
            content()
        }
        .foregroundStyle(Theme.ink)
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .plannerSurface()
    }
}

@MainActor
private struct SignIn: Identifiable {
    let id: UUID
    let reconnect: Bool
    let bridge: NASWebBridge
    let page: WKWebView

    init(_ address: NASAddress, id: UUID? = nil) {
        self.id = id ?? UUID()
        reconnect = id != nil
        bridge = NASWebBridge(address: address, storeID: self.id)
        page = bridge.loginPage()
    }
}

private struct SignInView: View {
    let session: SignIn
    let complete: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var finished = false
    @State private var notice: String?

    private func finish(_ connect: Bool) {
        guard !finished else { return }
        finished = true
        session.page.stopLoading()
        session.bridge.cancel(clearWebsiteData: !connect && !session.reconnect)
        if connect { complete() } else { dismiss() }
    }

    private func monitorLogin() async {
        guard session.reconnect else { return }
        for _ in 0..<60 {
            do {
                try await Task.sleep(for: .seconds(2))
                guard !finished else { return }
                try await session.bridge.verifyAccess()
                guard !Task.isCancelled else { return }
                finish(true)
                return
            } catch is CancellationError {
                return
            } catch NASFailure.login {
                continue
            } catch {
                notice = (error as? NASFailure ?? .unavailable).message
                return
            }
        }
        notice = "登录后请点「已登录，继续同步」。"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Label(session.bridge.address.host, systemImage: "lock")
                    .font(.headline)
                    .foregroundStyle(Theme.ink)
                Spacer()
                Button("重新加载") { session.page.reload() }.plannerButton()
                Button("取消") { finish(false) }.plannerButton()
            }
            LoginPage(view: session.page)
                .clipShape(RoundedRectangle(cornerRadius: 10))
            Text(session.reconnect
                 ? (notice ?? "请登录原来的飞牛账号。确认能访问餐单后，窗口会自动关闭并继续同步。")
                 : "请在上方飞牛页面登录本人的账号。启用后，资料、库存、用餐记录和日历会同步到此 NAS。NAS 保留上一版，Mac 替换计划前会备份。")
                .font(.callout).foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button(session.reconnect ? "已登录，继续同步" : "已登录，启用同步") { finish(true) }
                .plannerButton(prominent: true)
            }
        }
        .padding(18)
        .frame(width: 810, height: 570)
        .background(Theme.canvas)
        .interactiveDismissDisabled()
        .task { await monitorLogin() }
        .onDisappear {
            guard !finished else { return }
            session.page.stopLoading()
            session.bridge.cancel(clearWebsiteData: !session.reconnect)
        }
    }
}

private struct LoginPage: NSViewRepresentable {
    let view: WKWebView
    func makeNSView(context: Context) -> WKWebView { view }
    func updateNSView(_ nsView: WKWebView, context: Context) {}
}
