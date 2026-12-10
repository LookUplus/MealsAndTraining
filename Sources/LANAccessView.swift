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
            Label("局域网查看", systemImage: "wifi")
                .font(.title2.weight(.semibold))
                .foregroundStyle(Theme.ink)

            Text("让手机或平板连接同一局域网，再用浏览器查看餐单、咖啡、训练和库存。访问时请保持 Mac App 运行。")
                .font(.callout)
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)

            switch server.status {
            case .stopped:
                Text("共享已关闭")
                    .font(.callout)
                    .foregroundStyle(Theme.muted)
            case .starting:
                ProgressView("正在开启共享…")
                    .controlSize(.small)
            case .unavailable(let message):
                Label(message, systemImage: "exclamationmark.circle")
                    .font(.callout)
                    .foregroundStyle(Theme.accentInk)
            case .sharing(let url):
                sharingLink(url)
            }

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
        .padding(24)
        .frame(width: 440)
        .background(Theme.canvas)
        .onChange(of: server.status) { _, _ in copied = false }
    }

    private func sharingLink(_ url: URL) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            SharingQRCode(url: url).equatable()

            Text(url.absoluteString)
                .font(.caption.monospaced())
                .textSelection(.enabled)
                .foregroundStyle(Theme.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(9)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 7))

            HStack(spacing: 10) {
                Button(copied ? "已复制链接" : "复制链接") {
                    NSPasteboard.general.clearContents()
                    copied = NSPasteboard.general.setString(url.absoluteString, forType: .string)
                }
                .plannerButton()
                Text("持有链接的同网设备可查看。")
                    .font(.caption)
                    .foregroundStyle(Theme.muted)
            }
        }
    }
}

private struct SharingQRCode: View, Equatable {
    let url: URL

    var body: some View {
        if let code = Self.qrCode(for: url) {
            Image(nsImage: code)
                .interpolation(.none)
                .resizable()
                .frame(width: code.size.width * 5, height: code.size.height * 5)
                .padding(20)
                .background(.white, in: RoundedRectangle(cornerRadius: 9))
                .frame(maxWidth: .infinity)
                .accessibilityLabel("局域网链接二维码")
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
