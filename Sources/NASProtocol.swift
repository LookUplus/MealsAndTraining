import Foundation
import CryptoKit

/// The sync service lives under one FN Connect site. Never accept credentials, paths with tokens,
/// arbitrary network targets or alternate protocols as a sync address.
struct NASAddress: Equatable {
    let origin: URL
    var bridge: URL { origin.appending(path: "app/meals/bridge.html") }
    var mobile: URL { origin.appending(path: "app/meals/", directoryHint: .isDirectory) }
    var host: String { origin.host()! }

    init?(_ value: String) {
        var input = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if input.hasPrefix("https://") { input.removeFirst(8) }
        if input.hasSuffix("/") { input.removeLast() }
        if input.hasSuffix("/app/meals") { input.removeLast(10) }
        if input.hasSuffix(".fnos.net") { input.removeLast(9) }
        guard (1...63).contains(input.utf8.count), input.first != "-", input.last != "-",
              input.utf8.allSatisfy({ (97...122).contains($0) || (48...57).contains($0) || $0 == 45 }),
              let url = URL(string: "https://\(input).fnos.net/") else { return nil }
        origin = url
    }

    func contains(_ url: URL?) -> Bool {
        guard let url else { return false }
        return url.scheme == "https" && url.host() == host && url.user() == nil && url.password() == nil
            && (url.port == nil || url.port == 443)
    }
}

enum NASFailure: Error {
    case login, denied, unavailable, changed, invalid, backup, incompatible, tooLarge

    var message: String {
        switch self {
        case .login: "请登录飞牛后继续同步。本机修改仍会保存。"
        case .denied: "此账号没有访问权限。请用安装应用时指定的账号登录。"
        case .unavailable: "暂时无法连接 NAS。修改保存在本机，恢复连接后自动重试。"
        case .changed: "另一台设备刚刚更新了计划。请重新同步，核对最新版本。"
        case .invalid: "计划数据未通过检查，已保留本机和 NAS 上的版本。"
        case .backup: "无法在本机保存备份，已暂停替换。请检查磁盘空间和文件权限。"
        case .incompatible: "未找到可用的同步服务，请检查 NAS 上的 Meals & Training 是否已启动。"
        case .tooLarge: "数据超过同步服务的大小限制，已保留在本机。"
        }
    }
}

struct NASRemote: Decodable {
    let revision: Int
    let updatedAt: Int64
    let document: SyncDocument?

    func validate() throws {
        guard revision >= 0, (revision == 0) == (document == nil), updatedAt >= 0 else { throw NASFailure.invalid }
        try document?.validate()
    }
}

struct NASUpload: Encodable {
    let revision: Int
    let document: SyncDocument
}

@MainActor
protocol NASTransport: AnyObject {
    func read(after revision: Int?) async throws -> NASRemote?
    func write(_ upload: NASUpload) async throws -> NASRemote
    func recoverLogin() async throws
}

/// The revision and the hash must describe one acknowledged document. Forecasts flow only from
/// the Mac and can change without an edit, so they never participate in conflict detection.
struct NASCheckpoint: Codable {
    let revision: Int
    let identity: Data
    let forecastTime: Double?

    init(_ document: SyncDocument, revision: Int) throws {
        self.revision = revision
        identity = try document.planIdentity()
        forecastTime = document.forecastTime
    }
}

extension SyncDocument {
    func planIdentity() throws -> Data {
        var plan = self
        plan.forecasts = [:]
        plan.forecastTime = nil
        return Data(SHA256.hash(data: try plan.canonicalData()))
    }

    var summary: String {
        let active = pantry.items.filter { $0.grams != 0 }.count
        let snacks = pantry.lateSnacks?.count ?? 0
        return "库存 \(active) 项 · 用餐 \(pantry.records.count) 次 · 加餐 \(snacks) 次 · 出门 \(awayDays.count) 天"
    }

    func applyingForecast(from local: SyncDocument) -> Self {
        guard let time = local.forecastTime, !local.forecasts.isEmpty, time > (forecastTime ?? 0) else { return self }
        var value = self
        value.forecasts = local.forecasts
        value.forecastTime = time
        return value
    }
}

enum NASDecision: Equatable {
    case upload, receive, identical, conflict

    /// Only upload into an empty store on a new connection. If a previously populated NAS resets,
    /// let the user decide whether they want to repopulate it.
    static func decide(local: SyncDocument, remote: NASRemote, base: NASCheckpoint?) throws -> Self {
        try local.validate()
        try remote.validate()
        guard let incoming = remote.document else { return base == nil ? .upload : .conflict }
        let current = try local.planIdentity()
        let remoteIdentity = try incoming.planIdentity()
        if current == remoteIdentity { return .identical }
        guard let base else {
            return current == (try SyncDocument().planIdentity()) ? .receive : .conflict
        }
        guard remote.revision >= base.revision else { return .conflict }
        if base.identity == current { return .receive }
        if base.identity == remoteIdentity { return .upload }
        return .conflict
    }
}

/// Private recovery copies live outside both the app bundle and the repository.
struct NASArchive {
    let folder: URL

    static let standard = NASArchive(folder: URL.applicationSupportDirectory
        .appending(path: "Meals & Training/NAS Backups/", directoryHint: .isDirectory))

    func save(_ document: SyncDocument, source: String) throws {
        do {
            let fs = FileManager.default
            try fs.createDirectory(at: folder, withIntermediateDirectories: true,
                                   attributes: [.posixPermissions: 0o700])
            let stamp = Int64(Date().timeIntervalSince1970 * 1000)
            let path = folder.appending(path: "plan-\(stamp)-\(source)-\(UUID().uuidString).json")
            try document.canonicalData().write(to: path, options: .atomic)
            try fs.setAttributes([.posixPermissions: 0o600], ofItemAtPath: path.path)
            for old in files.dropFirst(10) { try? fs.removeItem(at: old) }
        } catch {
            throw NASFailure.backup
        }
    }

    var files: [URL] {
        let all = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return all.filter {
            $0.lastPathComponent.range(of: #"^plan-\d{13}-(Mac|NAS)-[0-9A-F-]{36}\.json$"#,
                                       options: .regularExpression) != nil
        }.sorted { $0.lastPathComponent > $1.lastPathComponent }
    }
}
