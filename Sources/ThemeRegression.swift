#if DEBUG
import AppKit
import Combine

/// Exercise the real window manager and editors using only the isolated debug profile.
enum ThemeRegression {
    private static let store = Store.shared
    private static let windows = WinMgr.shared
    private static var id = ""
    private static var draft: Delivery { Delivery.forContact(id) }
    private static var editor: String { (Theme.isModern || Theme.isXP ? "sess" : "send") + id }
    private static let text = "First line\nSecond line :-)"
    private static let attachment = Persist.dir.appendingPathComponent("Example.txt", isDirectory: false)
    private static var readObserver: AnyCancellable?
    private static var readWhileVisible = false

    static func beforeSnapshot(_ name: String, capture: @escaping () -> Void) {
        let deadline = ProcessInfo.processInfo.systemUptime + 1
        func check() {
            // On focus gain, SwiftUI can still be completing its scroll. Wait
            // only while the real foreground view has work to finish.
            if name == "long", !readWhileVisible, VisibleChat.isActive("sess" + id),
               store.unread[id]?.last?.text == "Message 501 at the bottom",
               ProcessInfo.processInfo.systemUptime < deadline {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { check() }
                return
            }
            verifyWindow(name)
            capture()
        }
        check()
    }

    private static func verifyWindow(_ name: String) {
        if name == "background" {
            let active = VisibleChat.isActive("sess" + id)
            let retained = store.unread[id]?.last?.text == "Unread in a background window"
            SelfTest.check(!active && retained,
                           "background chat must stay unread (active=\(active), retained=\(retained))")
        }
        if name == "long" {
            readObserver = nil
            let active = VisibleChat.isActive("sess" + id)
            // A different app can take focus between delivery and the capture.
            // Check the window at the instant of the read, not only at capture time.
            SelfTest.check(readWhileVisible ? store.unread[id] == nil :
                            (!active && store.unread[id]?.last?.text == "Message 501 at the bottom"),
                           "message 501 visibility (read in foreground=\(readWhileVisible), active now=\(active), unread=\(store.unread[id]?.count ?? 0))")
            print("Message 501:", readWhileVisible ? "read in foreground" : "kept unread while inactive")
        }
    }

    static func steps() -> [(String, () -> Void)] {
        [
            ("offline", {
                DebugHooks.dummyData()
                guard let contact = store.contacts.first(where: { $0.isDemo }) else { return }
                id = contact.uin
                store.online.insert(id)
                store.status = .offline
                draft.text = text
                try! Data("Sample file".utf8).write(to: attachment)
                store.attachments[id] = [attachment]
                let before = store.history[id]?.last?.id
                ICQ.openSend(id)
                draft.send()
                SelfTest.check(draft.error != nil && store.history[id]?.last?.id == before, "offline send does not log success")
            }),
            ("reopened", {
                ICQ.openSend(id)
                SelfTest.check(windows.has(editor), "editor opens again")
                SelfTest.check(draft.text == text, "multiline text survives closing and reopening")
                SelfTest.check(store.attachments[id] == [attachment], "attached file survives closing and reopening")
                let old = windows.frame(editor)
                windows.resize(editor, 630, 510)
                SelfTest.check(windows.frame(editor)?.width != old?.width, "editor resizes")
            }),
            ("retry", {
                store.status = .online
                ICQ.openSend(id)
                draft.send()
                let parts = Array((store.history[id] ?? []).suffix(2))
                SelfTest.check(!draft.canSend && draft.error == nil && parts.first?.text == text &&
                               parts.last?.files == [attachment.path], "retry logs text and attachment in order exactly once")
                ICQ.openArchive(id)
            }),
            ("background", {
                store.unread[id] = nil
                store.hideDemo = false
                store.opts = MainOpts()
                ICQ.openSession(id, activate: false)
                ICQ.openMain()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                    windows.front("main")
                    if let contact = store.contact(id) { store.deliver(to: contact, text: "Unread in a background window") }
                }
            }),
            ("long", {
                SelfTest.check(store.unread[id]?.contains(where: { $0.text == "Unread in a background window" }) == true,
                               "closing all windows preserves unread messages during a theme change")
                store.unread[id] = nil
                store.history[id] = (1...500).map { Msg(dir: $0.isMultiple(of: 2) ? "in" : "out",
                                                        text: "History message \($0)", t: Date(timeIntervalSinceReferenceDate: Double($0))) }
                ICQ.openSession(id)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                    windows.front("sess" + id)
                    readWhileVisible = false
                    readObserver = store.$unread.dropFirst().sink { next in
                        if next[id] == nil, store.unread[id]?.last?.text == "Message 501 at the bottom" {
                            readWhileVisible = VisibleChat.isActive("sess" + id)
                        }
                    }
                    if let contact = store.contact(id) { store.deliver(to: contact, text: "Message 501 at the bottom") }
                }
            }),
            ("verified", {
                SelfTest.check(store.history[id]?.count == 500 && store.history[id]?.last?.text == "Message 501 at the bottom",
                               "message 501 advances the full history")
                let saved = Persist.load().flatMap { try? JSONDecoder().decode(Saved.self, from: $0) }
                SelfTest.check(saved?.history[id]?.last?.id == store.history[id]?.last?.id, "last message ID survives saving")
                SelfTest.check(Bridge.dbPath.hasPrefix(Persist.dir.path + "/") && Keychain.get().isEmpty,
                               "private Messages and Keychain data stay out of the preview")
                store.status = .away
                store.hideDemo = false
                store.opts = MainOpts()
                ICQ.openMain()
            })
        ]
    }

    /// The entire directed graph in one trail, including every cross-theme pair.
    static func switchThemes(_ selection: String) {
        let themes = Theme.allCases.map(\.rawValue)
        var path = [String]()
        if selection == "all" {
            var next = Dictionary(uniqueKeysWithValues: themes.map { source in (source, themes.filter { $0 != source }) })
            var stack = ["classic"]
            while let source = stack.last {
                if let target = next[source]?.popLast() { stack.append(target) }
                else { path.insert(stack.removeLast(), at: 0) }
            }
        } else {
            guard themes.contains(selection) else { exit(2) }
            path = [selection == "classic" ? "xp" : "classic", selection]
        }
        Assets.select(path[0])
        DebugHooks.dummyData()
        ICQ.openMain()
        ICQ.openPrefs(0)
        let contact = store.contacts[0]
        let example = Delivery.forContact(contact.uin)
        example.text = text

        func problems(_ index: Int) -> [String] {
            var failures: [String] = []
            let actual = Assets.currentChoiceId()
            if ICQ.relayouts != index { failures.append("expected \(index) relayouts, got \(ICQ.relayouts)") }
            if actual != path[index] { failures.append("expected theme \(path[index]), got \(actual)") }
            if !windows.has("main") { failures.append("contact list window missing") }
            if !windows.has("prefs") { failures.append("preferences window missing") }
            if PrefsView.relayouting { failures.append("preferences still rebuilding") }
            let current = Delivery.forContact(contact.uin)
            if current !== example { failures.append("original draft instance replaced") }
            if current.text != text {
                failures.append("multiline draft changed (expected \(text.count) characters, got \(current.text.count))")
            }
            return failures
        }

        // The preferences view debounces a change, then briefly locks further
        // relayouts. Wait for the real transition and a stable result instead
        // of firing the next event after a fixed delay. Never repost the event,
        // reopen windows, or restore a draft during verification.
        func awaitTransition(_ index: Int) {
            let deadline = ProcessInfo.processInfo.systemUptime + 8
            var readySince: TimeInterval?
            func inspect() {
                let now = ProcessInfo.processInfo.systemUptime
                let failures = problems(index)
                if failures.isEmpty {
                    if readySince == nil { readySince = now }
                } else { readySince = nil }
                let settled = readySince.map { now - $0 >= 0.3 } ?? false
                let invalid = ICQ.relayouts > index || Delivery.forContact(contact.uin) !== example || example.text != text
                if !settled && !invalid && now < deadline {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { inspect() }
                    return
                }
                let source = index == 0 ? "initial" : path[index - 1]
                if index > 0 || !settled {
                    print(source, "->", path[index], settled ? "OK" : "FAILED", "relayouts:", ICQ.relayouts)
                }
                for reason in failures { print("  Step \(index): \(reason)") }
                if !settled && failures.isEmpty { print("  Step \(index): result did not settle before timeout") }
                fflush(stdout)
                if !settled { exit(1) }
                change(index + 1)
            }
            inspect()
        }

        func change(_ index: Int) {
            guard index < path.count else {
                print("Verified \(ICQ.relayouts) theme changes")
                exit(0)
            }
            let target = path[index]
            NotificationCenter.default.post(name: Notification.Name("ICQDebugTheme"), object: target)
            awaitTransition(index)
        }
        awaitTransition(0)
    }
}
#endif
