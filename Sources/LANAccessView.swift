import AppKit
import CoreImage.CIFilterBuiltins
import SwiftUI

struct LANAccessView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var copied = false

    let server: LANServer
    let start: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            PlannerSectionTitle("局域网查看", icon: "wifi",
                                subtitle: "手机或平板连接同一局域网后，可用浏览器查看餐单、咖啡、训练和库存。请保持 Mac App 运行。")

            Group {
                switch server.status {
                case .stopped:
                    Label("共享已关闭", systemImage: "wifi.slash")
                        .foregroundStyle(Theme.muted)
                case .starting:
                    ProgressView("正在开启共享…")
                        .controlSize(.small)
                case .unavailable(let message):
                    Label(message, systemImage: "exclamationmark.circle")
                        .foregroundStyle(Theme.accentInk)
                case .sharing(let url):
                    sharingLink(url)
                }
            }
            .font(.callout)
            .padding(14)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .plannerSurface()

            HStack(spacing: 10) {
                Spacer()
                switch server.status {
                case .sharing, .starting:
                    Button("停止共享") { server.stop() }
                        .plannerButton()
                case .stopped, .unavailable:
                    Button("开启共享", action: start)
                        .plannerButton(prominent: true)
                }
                Button("完成") { dismiss() }
                    .plannerButton()
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(22)
        .frame(width: 500, height: 330)
        .background(Theme.canvas)
        .onChange(of: server.status) { _, _ in copied = false }
    }

    private func sharingLink(_ url: URL) -> some View {
        HStack(spacing: 16) {
            SharingQRCode(url: url, label: "局域网链接二维码").equatable()

            VStack(alignment: .leading, spacing: 9) {
                Text(url.absoluteString)
                    .font(.callout.monospaced())
                    .textSelection(.enabled)
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Text("持有链接的同网设备可查看。")
                    .font(.caption)
                    .foregroundStyle(Theme.muted)
                Button(copied ? "已复制链接" : "复制链接") {
                    NSPasteboard.general.clearContents()
                    copied = NSPasteboard.general.setString(url.absoluteString, forType: .string)
                }
                .plannerButton()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct SharingQRCode: View, Equatable {
    let url: URL
    let label: String

    var body: some View {
        if let code = Self.qrCode(for: url) {
            let scale = max(1, floor(144 / (code.size.width + 8)))
            Image(nsImage: code)
                .interpolation(.none)
                .resizable()
                .frame(width: code.size.width * scale, height: code.size.height * scale)
                .padding(4 * scale)
                .background(.white, in: RoundedRectangle(cornerRadius: 9))
                .frame(width: 144, height: 144)
                .accessibilityLabel(label)
        }
    }

    private static let imageContext = CIContext()

    private static func qrCode(for url: URL) -> NSImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(url.absoluteString.utf8)
        filter.correctionLevel = "M"
        guard let result = filter.outputImage,
              let image = imageContext.createCGImage(result, from: result.extent) else { return nil }
        return NSImage(cgImage: image, size: result.extent.size)
    }
}
