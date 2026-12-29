#if DEBUG
import AppKit
import ImageIO
import UniformTypeIdentifiers

/// Debug builds only (DEBUG_BUILD=1 ./build.sh): scripted renders of the app's own windows for tools/screenshots.sh.
/// ICQ_SNAPSHOT=<dir> writes every step's windows as PNG and quits; ICQ_ONLY=a,b limits the steps; ICQ_THEME / ICQ_SCALE / ICQ_LIGHT / ICQ_PACK / ICQ_STEP pick the look.
enum DebugHooks {
    // Only the unattended debug process consumes its own input. No event tap
    // or global monitor, and no impact on the interactive demo or normal app.
    private static var inputMonitor: Any?
    private static func isolateScriptedInput() {
        guard inputMonitor == nil else { return }
        let input: NSEvent.EventTypeMask = [
            .keyDown, .keyUp, .leftMouseDown, .leftMouseUp, .leftMouseDragged,
            .rightMouseDown, .rightMouseUp, .rightMouseDragged, .otherMouseDown,
            .otherMouseUp, .otherMouseDragged, .scrollWheel, .mouseMoved
        ]
        inputMonitor = NSEvent.addLocalMonitorForEvents(matching: input) { event in
            // Keep the normal Quit shortcut available to stop a long QA run.
            if event.type == .keyDown, event.modifierFlags.contains(.command),
               event.charactersIgnoringModifiers == "q" { return event }
            return nil
        }
        guard inputMonitor != nil else {
            print("Cannot isolate input in the debug application.")
            exit(2)
        }
    }

    /// Made-up data for screenshots (the debug build always runs on a throw-away store): random ICQ-style nicknames and random first names for iMessage contacts.
    static let nicks = ["PixelPanda", "NightOwl99", "Sk8erGal", "ByteBandit", "MoonWalker", "Pretzel_X", "NeoTrinity", "RetroRita", "CyberCat42", "SunnyDay_", "LazerLemon", "TurboToast", "Glitter_Fox", "Zero_Cool_", "WaveRider", "Dr_Modem"]
    static let firstNames = ["Lena", "Jonas", "Mara", "Felix", "Nora", "Ben", "Ida", "Theo", "Mia", "Paul", "Clara", "Emil", "Hanna", "Leon", "Sofia", "Luca"]
    /// ICQ_OPTS=tabs,search,showIMessage switches those main-window options off (to check that the settings take effect).
    static func offOpts() {
        if ProcessInfo.processInfo.environment["ICQ_SIMPLE"] != nil { Store.shared.simpleMode = true }
        guard let v = ProcessInfo.processInfo.environment["ICQ_OPTS"], var d = (try? JSONEncoder().encode(Store.shared.opts)).flatMap({ try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }) else { return }
        for k in v.split(separator: ",") { d[String(k)] = false }
        if let data = try? JSONSerialization.data(withJSONObject: d), let o = try? JSONDecoder().decode(MainOpts.self, from: data) { Store.shared.opts = o }
    }
    static func dummyData() {
        let s = Store.shared; guard s.contacts.isEmpty else { return }
        if Theme.isXP {
            s.nick = "NightOwl99"; s.uin = "30109234"
            s.contacts = ["PixelPanda", "RetroRita", "Sk8erGal", "MoonWalker", "NeoTrinity", "CyberCat42", "WaveRider", "Dr_Modem"].enumerated().map { Contact(name: $0.element, uin: String(31000000 + $0.offset)) }
            s.online = Set(s.contacts.prefix(5).map(\.uin))
            for name in ["Lena", "Jonas", "Mara"] { _ = s.addBridgeContact(name, handle: name.lowercased() + "@example.invalid", importRecent: false) }
            _ = s.addBot("Pixel", persona: "A friendly chat buddy.", preset: "friend")
            s.aiEnabled = true; s.bridgeEnabled = true
            return
        }
        var pool = nicks.shuffled(), names = firstNames.shuffled()
        s.uin = String(Int.random(in: 10_000_000...99_999_999)); s.nick = pool.removeLast()
        s.contacts = (0..<8).map { _ in Contact(name: pool.removeLast(), uin: Store.newUin()) }
        s.simulatePresence(); s.online.insert(s.contacts[0].uin)
        for _ in 0..<3 { _ = s.addBridgeContact(names.removeLast(), handle: "+4915\(Int.random(in: 10_000_000...99_999_999))") }
        _ = s.addBot("Pixel", persona: "A friendly chat buddy.", preset: "friend"); s.aiEnabled = true; s.bridgeEnabled = true
    }
    static func dummyChat() {
        let s = Store.shared
        guard let c = s.contacts.first(where: { !$0.isLive && s.online.contains($0.uin) }) ?? s.contacts.first else { return }
        let now = Date()
        s.log(c.uin, "in", "hey, wassup?", now.addingTimeInterval(-420)); s.log(c.uin, "out", "not much, just downloaded the new Winamp :-)", now.addingTimeInterval(-360))
        s.log(c.uin, "in", "nice! a/s/l? lol, kidding", now.addingTimeInterval(-300))
        s.deliver(to: c, text: "r u coming to the LAN party on saturday?")
        ICQ.openIncoming(c.uin)
    }
    static func sampleGIFs() throws -> [Attach.GifHit] {
        try FileManager.default.createDirectory(at: Persist.dir, withIntermediateDirectories: true)
        return ["smile", "wink", "nudge", "hill", "avatar", "flower"].compactMap { name in
            guard let url = Bundle.main.url(forResource: "xp_" + name, withExtension: "png", subdirectory: "img"),
                  let src = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let frame = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
            let target = Persist.dir.appendingPathComponent("sample-" + name + ".gif")
            if !FileManager.default.fileExists(atPath: target.path) {
                guard let dest = CGImageDestinationCreateWithURL(target as CFURL, UTType.gif.identifier as CFString, 1, nil) else { return nil }
                CGImageDestinationAddImage(dest, frame, nil)
                guard CGImageDestinationFinalize(dest) else { return nil }
            }
            return Attach.GifHit(id: name, thumb: target, full: target)
        }
    }

    static func run() {
        if ProcessInfo.processInfo.environment["ICQ_XP_DEMO"] != nil {
            WinMgr.shared.closeAll()
            dummyData()
            if Store.shared.online.isEmpty { Store.shared.simulatePresence() }
            ICQ.openMain()
            if ProcessInfo.processInfo.environment["ICQ_SAMPLE_PROFILE"] == nil { dummyChat() }
            return
        }
        if ProcessInfo.processInfo.environment["ICQ_SELFTEST"] != nil { SelfTest.run() }
        if let t = ProcessInfo.processInfo.environment["ICQ_THEMELOOP"] {
            isolateScriptedInput()
            ThemeRegression.switchThemes(t)
            return
        }
        if ProcessInfo.processInfo.environment["ICQ_DARK"] != nil { NSApp.appearance = NSAppearance(named: .darkAqua) }
        if ProcessInfo.processInfo.environment["ICQ_LIGHT"] != nil { NSApp.appearance = NSAppearance(named: .aqua) }   // self-test only
        if let dir = ProcessInfo.processInfo.environment["ICQ_SNAPSHOT"] { // scripted self-test: ICQ_PACK=<theme folder> imports and selects it first
            isolateScriptedInput()
            if let pk = ProcessInfo.processInfo.environment["ICQ_PACK"] {
                do { let t = try Assets.importPack(from: URL(fileURLWithPath: pk)); Assets.select("pack:" + t.id); print("imported", t.name) } catch { print("import failed:", error.localizedDescription) }
            }
            var steps: [(String, () -> Void)] = [("main", { DebugHooks.dummyData(); DebugHooks.offOpts(); ICQ.openMain() }), ("live", { DebugHooks.dummyData(); ICQ.openMain(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { Store.shared.opts.tabs = false; Store.shared.opts.showIMessage = false } }), ("setup", { ICQ.start(force: true) }), ("conn", { ICQ.connecting() }), ("edit", { if let c = Store.shared.contacts.first { ICQ.openContactEdit(c.uin) } }),
                                       ("incoming", { DebugHooks.dummyChat() }), ("hidedemo", { Store.shared.hideDemo = true; ICQ.openMain() }),
                ("im-in", { let s = Store.shared; if let c = s.contacts.first(where: \.isLive) { s.log(c.uin, "in", "Are we still on for tonight?"); s.deliver(to: c, text: "See you at 8?"); ICQ.openIncoming(c.uin) } }),
                ("im-send", { let s = Store.shared; if let c = s.contacts.first(where: \.isLive) { s.aiDrafts[c.uin] = "Yes, 8 works for me. See you there!"; ICQ.openSend(c.uin) } }), ("send", { if let c = Store.shared.contacts.first { ICQ.openSend(c.uin) } }), ("about", { ICQ.openAbout() }), ("add", { ICQ.openAdd() }), ("p0", { ICQ.openPrefs(0) }), ("p1", { ICQ.openPrefs(1) }), ("p2", { ICQ.openPrefs(2) }), ("p3", { ICQ.openPrefs(3) }), ("p4", { ICQ.openPrefs(4) }), ("archive", { DebugHooks.dummyData(); DebugHooks.dummyChat(); ICQ.openArchive() }), ("find", { DebugHooks.dummyData(); DebugHooks.dummyChat(); ICQ.openFind() }), ("active", { DebugHooks.dummyData(); DebugHooks.dummyChat(); ICQ.openActive() }), ("gif", { DebugHooks.dummyData(); if let c = Store.shared.contacts.first { Attach.giphy(c.uin) } }), ("p5", { ICQ.openPrefs(5) }), ("p6", { ICQ.openPrefs(6) }), ("p7", { ICQ.openPrefs(7) }), ("p8", { ICQ.openPrefs(8) }), ("away", { if !Theme.isModern { ICQ.confirmDelete("x") } })]
            if Theme.isXP {
                steps.append(("games", { XPGames.open() }))
                steps.append(("draw", {
                    DebugHooks.dummyData()
                    guard let c = Store.shared.contacts.dropFirst().first else { return }
                    Delivery.forContact(c.uin).ink = XPInk.example
                    ICQ.openSession(c.uin)
                }))
                steps.append(("signin", {
                    WinMgr.shared.open("signin", "MSN Messenger", XPContacts.size.width, XPContacts.size.height, resizable: true) {
                        XPContacts(signedOut: true)
                    }
                }))
                steps.append(("presence", {
                    DebugHooks.dummyData()
                    let s = Store.shared
                    s.hideDemo = false; s.opts = MainOpts(); ICQ.openMain()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                        if let first = s.contacts.first { s.online.remove(first.uin) }
                    }
                }))
            }
            steps += ThemeRegression.steps()
            let only = ProcessInfo.processInfo.environment["ICQ_ONLY"]?.split(separator: ",").map(String.init)
            // Run serially. Slow first-time SwiftUI layouts can otherwise push a
            // capture past the next window's opening and mislabel the snapshot.
            let selected = steps.filter { only?.contains($0.0) ?? true }
            func render(_ index: Int) {
                guard index < selected.count else {
                    print("Window checks (\(Theme.current.rawValue)): \(SelfTest.checks) checks, \(SelfTest.failures) failed")
                    if SelfTest.failures > 0 { exit(1) }
                    NSApp.terminate(nil)
                    return
                }
                let (name, open) = selected[index]
                WinMgr.shared.closeAll()
                open()
                let delay = name == "long" ? 1.5 : (["live", "presence", "background"].contains(name) ? 0.8 : 0.42)
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                    ThemeRegression.beforeSnapshot(name) {
                        WinMgr.shared.snapshot(to: dir, prefix: name + "-")
                        DispatchQueue.main.async { render(index + 1) }
                    }
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { render(0) }
        }
    }
}
#endif
