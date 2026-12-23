import AppKit
import WebKit

@main
struct SyncIntegration {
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
        let bridge = NASWebBridge(address: address, storeID: UUID())
        defer {bridge.cancel(clearWebsiteData:true)}
        let fixture = try JSONDecoder().decode(SyncDocument.self, from:Data(contentsOf:URL(fileURLWithPath:args[2])))
        let initial = try await bridge.read(after:nil)
        guard initial?.revision == 0, initial?.document == nil else { throw Failure.wrongValue("initial") }
        let first = try await bridge.write(NASUpload(revision:0, document:fixture))
        guard first.revision > 0,try first.document?.planIdentity()==fixture.planIdentity(),
              try await bridge.read(after:first.revision)==nil else {throw Failure.wrongValue("upload")}
        print("PASS actual native bridge read, upload and 204 poll")
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .nonPersistent()
        let page = WKWebView(frame:CGRect(x:0,y:0,width:390,height:844),configuration:cfg)
        page.appearance = NSAppearance(named:.aqua)
        let win = NSWindow(contentRect:page.frame,styleMask:[.borderless],backing:.buffered,defer:false)
        win.contentView = page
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
