import AppKit
import WebKit

@main
struct SyncIntegration {
    // The test copy of NASAddress redirects only the fixture to httptest's port.
    static func loopback(for url: URL) -> URL? {
        guard url.absoluteString == "https://fixture.fnos.net/",
              let local = URL(string: CommandLine.arguments[1] + "/"),
              let port = local.port, (1...65535).contains(port),
              local.absoluteString == "http://127.0.0.1:\(port)/" else { return nil }
        return local
    }

    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        Task { @MainActor in
            do {
                try await run()
                print("PASS WebKit > local API > planner > mobile page > action > Mac")
                exit(0)
            } catch {
                print("Failed, \(error)")
                exit(1)
            }
        }
        app.run()
    }
    enum Failure: Error { case wrongValue(String) }
    @MainActor static func run() async throws {
        let args = CommandLine.arguments
        let address = NASAddress("fixture")!
        guard address.contains(address.mobile),
              !address.contains(URL(string: "http://127.0.0.1/")),
              !address.contains(URL(string: "https://127.0.0.1/")) else {
            throw Failure.wrongValue("loopback origin")
        }
        let bridge = NASWebBridge(address: address, storeID: UUID())
        defer {bridge.cancel(clearWebsiteData:true)}
        let fixture = try JSONDecoder().decode(SyncDocument.self, from:Data(contentsOf:URL(fileURLWithPath:args[2])))
        let initial = try await bridge.read(after:nil)
        guard initial?.revision == 0, initial?.document == nil else { throw Failure.wrongValue("initial") }
        let first = try await bridge.write(NASUpload(revision:0, document:fixture))
        guard first.revision > 0,try first.document?.planIdentity()==fixture.planIdentity(),
              try await bridge.read(after:first.revision)==nil else {throw Failure.wrongValue("upload")}
        print("PASS actual native bridge read, upload and 204 poll")
        // The fixture expires the Mac session after the first successful poll.
        do {
            _ = try await bridge.read(after: nil)
            throw Failure.wrongValue("expired session accepted")
        } catch NASFailure.login {}
        try await bridge.recoverLogin()
        try await bridge.verifyAccess()
        guard let recovered = try await bridge.read(after: nil),
              recovered.revision == first.revision,
              try recovered.document?.planIdentity() == fixture.planIdentity() else {
            throw Failure.wrongValue("session recovery changed the plan")
        }
        print("PASS expired Mac session recovered through the local homepage without a write")
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .nonPersistent()
        let page = WKWebView(frame:CGRect(x:0,y:0,width:390,height:844),configuration:cfg)
        page.appearance = NSAppearance(named:.aqua)
        let win = NSWindow(contentRect:page.frame,styleMask:[.borderless],backing:.buffered,defer:false)
        win.contentView = page
        win.orderBack(nil)
        defer { win.orderOut(nil) }
        page.load(URLRequest(url:address.mobile))
        func waitFor(_ js: String) async throws {
            for _ in 0..<75 {
                try await Task.sleep(for:.milliseconds(115))
                if let ready = try? await page.evaluateJavaScript("Boolean(" + js + ")") as? Bool, ready {return}
            }
            let text = try? await page.evaluateJavaScript("document.body.innerText.slice(0,180)")
            throw Failure.wrongValue("Timeout: " + String(describing:text))
        }
        func snap(_ name:String) async throws {
            if args[3].isEmpty {return}
            try await Task.sleep(for:.milliseconds(240))
            let img = try await page.takeSnapshot(configuration:nil)
            guard let data=img.tiffRepresentation,let rep=NSBitmapImageRep(data:data),let png=rep.representation(using:.png,properties:[:]) else {return}
            try png.write(to:URL(fileURLWithPath:args[3]+"/"+name+".png"))
        }
        try await waitFor("document.querySelector('[data-act=confirm][data-slot=first]')")
        let icons = try await page.callAsyncJavaScript("""
            const links = Array.from(document.querySelectorAll('link[rel=apple-touch-icon]'));
            const readable = await Promise.all(links.map(async (link) => {
                const img = new Image();
                img.src = link.href;
                await img.decode();
                return [img.naturalWidth, img.naturalHeight].join('x') === link.sizes.value ? img.naturalWidth : -1;
            }));
            return readable.join(',');
            """, arguments: [:], in: nil, contentWorld: .page) as? String
        guard icons == "120,152,167,180" else { throw Failure.wrongValue("icons") }
        print("PASS actual WebKit decoded 4 advertised touch icons at declared sizes")
        // A foreground mobile session can recover inside its own website store
        // while a second, independent WebKit session (the Mac) stays connected.
        _ = try await page.callAsyncJavaScript("""
            await fetch('/fixture/expire-mobile');
            document.querySelector('#status').click();
            document.querySelector('[data-act=reload]').click();
            """, arguments: [:], in: nil, contentWorld: .page)
        try await waitFor("document.querySelector('#nas-login iframe')")
        try await snap("reconnecting")
        try await waitFor("document.querySelector('[data-act=confirm][data-slot=first]')")
        guard try await bridge.read(after:first.revision) == nil else { throw Failure.wrongValue("mobile recovery wrote data") }
        print("PASS WebKit mobile session recovered in its own store without a write")
        try await snap("today")
        let _ = try await page.evaluateJavaScript("document.querySelector('[data-act=confirm][data-slot=first]').click()")
        try await waitFor("document.querySelector('[data-act=undo][data-slot=first]')")
        let second = try await bridge.read(after:first.revision)
        guard let second, let changed=second.document, changed.pantry.records.count==1, changed.pantry.items.first?.grams==300 else {throw Failure.wrongValue("meal")}
        do {
            _ = try await bridge.write(NASUpload(revision:first.revision,document:fixture))
            throw Failure.wrongValue("stale accepted")
        } catch NASFailure.changed {}
        let _ = try await page.evaluateJavaScript("document.querySelector('[data-act=undo][data-slot=first]').click()")
        try await waitFor("document.querySelector('[data-act=confirm][data-slot=first]')")
        guard let restored=try await bridge.read(after:second.revision)?.document,
              restored.pantry.records.isEmpty, restored.pantry.items[0].grams == 400 else {throw Failure.wrongValue("undo")}
        print("PASS double submission protection, 400 -> 300 -> 400 g")
        page.appearance = NSAppearance(named:.darkAqua)
        let _ = try await page.evaluateJavaScript("document.querySelector('#tabs [data-tab=basket]').click()")
        try await waitFor("document.querySelector('[data-act=add]')")
        try await snap("pantry")
        page.appearance = NSAppearance(named:.aqua)
        let _ = try await page.evaluateJavaScript("document.querySelector('#tabs button:nth-child(2)').click()")
        try await snap("schedule")
        withExtendedLifetime(win) {}
    }
}
