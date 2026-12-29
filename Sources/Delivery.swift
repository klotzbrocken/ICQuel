import Combine
import Foundation

/// One editor per contact, shared across window lifetimes and all five themes.
/// The UI and both transport callbacks run on the main queue.
final class Delivery: ObservableObject {
    @Published var ink = XPInk()
    @Published var text: String {
        didSet {
            guard !sending, text.isEmpty, let shownSuggestion, store.aiDrafts[uin] == shownSuggestion else { return }
            self.shownSuggestion = nil
            store.aiDrafts[uin] = nil
        }
    }
    @Published private(set) var sending = false
    @Published var error: String?
    private var activeID: UUID?
    private var shownSuggestion: String?

    private static var drafts: [String: Delivery] = [:]
    private let store = Store.shared
    private let uin: String
    private let target: Contact?

    static func forContact(_ uin: String) -> Delivery {
        if let draft = drafts[uin] { return draft }
        let draft = Delivery(uin)
        drafts[uin] = draft
        return draft
    }

    static func discard(_ uin: String) { drafts[uin] = nil }

    private init(_ uin: String) {
        self.uin = uin
        target = Store.shared.contact(uin)
        shownSuggestion = Store.shared.aiDrafts[uin]
        text = shownSuggestion ?? ""
    }

    /// Never replace a typed reply with a late suggestion. A suggestion deleted
    /// in the editor must not reappear after closing or changing the theme.
    func updateSuggestion() {
        let next = store.aiDrafts[uin]
        guard !sending, next != shownSuggestion else { return }
        if text.isEmpty || text == shownSuggestion { text = next ?? "" }
        shownSuggestion = next
    }

    func cancel() {
        guard !sending else { return }
        text = ""; error = nil; shownSuggestion = nil
        ink = XPInk()
        store.attachments[uin] = nil
        store.aiDrafts[uin] = nil
    }

    var attachmentTarget: String? {
        guard Self.drafts[uin] === self, let target, store.isCurrentRecipient(target) else { return nil }
        return uin
    }

    private var files: [URL] { store.attachments[uin] ?? [] }
    private var message: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    var canSend: Bool { !sending && (!message.isEmpty || !files.isEmpty) }

    private func blocked(_ contact: Contact) -> String? {
        guard Self.drafts[uin] === self, store.isCurrentRecipient(contact),
              contact.uin == uin, contact.bridge == target?.bridge else {
            return "Contact missing, changed or ambiguous."
        }
        if store.status == .offline { return "You are offline. Sign in before sending." }
        if contact.isDemo && !store.online.contains(uin) { return "This contact is offline." }
        if contact.isIM && !store.bridgeEnabled { return "The Messages bridge is off. See Preferences > Bridge." }
        if contact.isWA && !store.waEnabled { return "WhatsApp is off. See Preferences > Bridge." }
        if contact.isIM && contact.isGroup && !store.showGroups { return "Group chats are disabled." }
        return nil
    }

    private enum Part: Equatable { case message(String), file(URL) }
    private struct Job {
        let id = UUID()
        let contact: Contact
        let fromEditor: Bool
        let parts: [Part]

        init(_ contact: Contact, text: String, files: [URL], fromEditor: Bool) {
            self.contact = contact
            self.fromEditor = fromEditor
            parts = (text.isEmpty ? [] : [.message(text)]) + files.map(Part.file)
        }
    }

    private typealias Transport = (Contact, Part, @escaping WABridge.SendCompletion) -> Void

    private static func transfer(_ contact: Contact, _ part: Part, _ done: @escaping WABridge.SendCompletion) {
        guard contact.isLive else { done(nil, nil); return }
        guard !Persist.testMode else { done("Live sending is disabled in this preview.", nil); return }
        guard let to = contact.waJid ?? contact.bridge, !to.isEmpty, to != "group:" else {
            done("Missing contact address.", nil)
            return
        }
        switch part {
        case .message(let value):
            if contact.isWA { WABridge.shared.send(value, to: to, done: done) }
            else { Bridge.send(value, to: to) { done($0, nil) } }
        case .file(let url):
            if contact.isWA { WABridge.shared.sendFile(url, to: to, done: done) }
            else { Bridge.sendFile(url, to: to) { done($0, nil) } }
        }
    }

    func send(completed: ((Bool) -> Void)? = nil) { send(using: Self.transfer, completed: completed) }

    private func send(using transport: @escaping Transport, completed: ((Bool) -> Void)? = nil) {
        guard canSend else { return }
        guard let target else {
            error = "Contact missing or ambiguous."
            completed?(false)
            return
        }
        let job = Job(target, text: message, files: files, fromEditor: true)
        error = nil
        submit(job, using: transport) { [self] failure, _ in
            error = failure
            if failure == nil { updateSuggestion() }
            completed?(failure == nil)
        }
    }

    /// The confirmation dialog names a specific contact. Never re-resolve by
    /// number alone. Keep forwarded items independent of any open editor.
    static func forward(to target: Contact, text: String, files: [String] = []) {
        let job = Job(target, text: text, files: files.map { URL(fileURLWithPath: $0) }, fromEditor: false)
        forContact(target.uin).forward(job, from: 0)
    }

    private func forward(_ job: Job, from index: Int) {
        submit(job, from: index, using: Self.transfer) { [self] failure, pending in
            guard let failure else { return }
            let left = job.parts.count - pending
            let detail = left == 1 ? "One item remains unconfirmed." : "\(left) items remain unconfirmed."
            retroBox("Send to \(job.contact.name)", failure + "\n" + detail, buttons: ["Retry", "Cancel"]) {
                if $0 == 0 { self.forward(job, from: pending) }
            }
        }
    }

    /// Snapshot the items and their order. A failure returns the first unconfirmed
    /// item. New attachments or text added later never enter the current job.
    private func submit(_ job: Job, from start: Int = 0, using transport: @escaping Transport,
                        done: @escaping (_ failure: String?, _ pending: Int) -> Void) {
        guard !sending else { done("Another message is being sent.", start); return }
        let contact = job.contact, original = text, suggestion = store.aiDrafts[uin]
        activeID = job.id
        sending = true
        func finish(_ failure: String?, _ index: Int) {
            activeID = nil
            sending = false
            done(failure, index)
        }
        func next(_ index: Int) {
            guard index < job.parts.count else { finish(nil, index); return }
            if let reason = blocked(contact) { finish(reason, index); return }
            let part = job.parts[index]
            if job.fromEditor, case .file(let url) = part, files.first != url {
                finish("Attachments changed. Check them before sending again.", index)
                return
            }
            var acknowledged = false
            transport(contact, part) { [self] failure, sourceID in
                guard !acknowledged, activeID == job.id else { return }
                acknowledged = true
                guard Self.drafts[uin] === self, store.isCurrentRecipient(contact) else {
                    finish("Contact changed during send. Check the original conversation before retrying.", index)
                    return
                }
                if let failure { finish(failure, index); return }
                // A local acknowledgement does not prove delivery or read status.
                // Match echoes by the exact service ID, never by text or time.
                let echo = sourceID.map { id in store.history[uin]?.contains(where: { $0.sourceID == id }) == true } ?? false
                switch part {
                case .message(let body):
                    if !echo { store.log(uin, "out", body, sourceID: sourceID) }
                    if job.fromEditor {
                        if text == original { text = "" }
                        if store.aiDrafts[uin] == suggestion { store.aiDrafts[uin] = nil }
                    }
                    if !contact.isLive { store.botReply(uin) }
                case .file(let url):
                    if !echo { store.log(uin, "out", "", files: [url.path], sourceID: sourceID) }
                    if job.fromEditor && files.first == url {
                        store.attachments[uin] = files.count == 1 ? nil : Array(files.dropFirst())
                    }
                }
                if index == start { Sound.play("msgsent") }
                next(index + 1)
            }
        }
        next(start)
    }
}

#if DEBUG
extension Delivery {
    static func selfTest() {
        guard Persist.testMode else { SelfTest.check(false, "Delivery tests require an isolated store"); return }
        let s = Store.shared, id = "test-delivery", previous = s.status, bridge = s.bridgeEnabled
        let contact = Contact(name: "Test", uin: id, bridge: "test@example.invalid")
        let first = URL(fileURLWithPath: "/sample.txt"), second = URL(fileURLWithPath: "/later.txt")
        defer {
            discard(id)
            s.contacts.removeAll { $0.uin == id }
            s.history[id] = nil; s.aiDrafts[id] = nil; s.attachments[id] = nil; s.receipts[id] = nil
            s.status = previous; s.bridgeEnabled = bridge
        }
        s.contacts.append(contact)
        s.aiDrafts[id] = "hello"
        let draft = forContact(id)
        SelfTest.check(draft.text == "hello" && draft === forContact(id), "Draft survives reopening or switching themes")
        draft.text = ""
        forContact(id).updateSuggestion()
        SelfTest.check(draft.text.isEmpty && s.aiDrafts[id] == nil, "A removed AI draft stays removed on reopen")
        draft.text = "user edit"
        s.aiDrafts[id] = "new suggestion"
        draft.updateSuggestion()
        SelfTest.check(draft.text == "user edit", "An AI suggestion cannot replace a typed reply")
        s.aiDrafts[id] = nil
        draft.updateSuggestion()
        SelfTest.check(draft.text == "user edit", "Revoking AI permissions preserves user edits")
        draft.text = ""; s.aiDrafts[id] = "hello"; draft.updateSuggestion()
        s.attachments[id] = [first]
        s.status = .offline
        draft.send()
        SelfTest.check(draft.error != nil && draft.text == "hello" && draft.files == [first], "Keep draft offline")
        s.status = .online; s.bridgeEnabled = false
        draft.send()
        SelfTest.check(draft.error != nil && s.history[id] == nil, "Block disabled bridge")
        s.bridgeEnabled = true
        draft.send()
        SelfTest.check(draft.error != nil && !draft.sending && s.history[id] == nil, "Preview blocks live sends")

        var calls: [Part] = [], finish: WABridge.SendCompletion?
        let fake: Transport = { target, part, done in
            SelfTest.check(target.bridge == contact.bridge, "Target the original address")
            calls.append(part)
            finish = done
        }
        draft.send(using: fake)
        draft.send(using: fake)
        SelfTest.check(calls == [.message("hello")] && draft.sending && s.history[id] == nil, "Wait for one confirmation")
        finish?("Unavailable", nil)
        SelfTest.check(draft.text == "hello" && draft.files == [first] && s.history[id] == nil, "Keep failed message")
        s.receipts[id] = "old receipt"
        draft.send(using: fake)
        s.attachments[id]?.append(second)
        let ack = finish
        ack?(nil, nil); ack?(nil, nil)
        SelfTest.check(calls.count == 3 && draft.text.isEmpty && s.history[id]?.count == 1, "Accept only one confirmation")
        SelfTest.check(s.receipts[id] == nil, "Sending a new message clears any stale receipt")
        finish?("Failed", nil)
        SelfTest.check(draft.files == [first, second] && draft.canSend, "Retain pending attachments")
        draft.send(using: fake)
        finish?(nil, nil); finish?(nil, nil)
        SelfTest.check(s.history[id]?.compactMap { $0.files?.first } == [first.path, second.path]
            && !draft.canSend && calls.suffix(2) == [.file(first), .file(second)], "Retry only unconfirmed files")
        s.contacts.append(contact)
        draft.text = "ambiguous"
        draft.send(using: fake)
        SelfTest.check(calls.count == 5 && draft.error != nil && !draft.sending, "Refuse ambiguous contact IDs")
        s.contacts.removeLast()

        draft.text = "do not forward"
        s.attachments[id] = [second]
        let job = Job(contact, text: "forward", files: [first], fromEditor: false)
        var pending: Int?
        draft.submit(job, using: fake) { failure, index in if failure != nil { pending = index } }
        finish?(nil, nil)
        finish?("Missing attachment", nil)
        SelfTest.check(pending == 1 && calls.suffix(2) == [.message("forward"), .file(first)], "Forward keeps failed part")
        draft.submit(job, from: pending ?? 0, using: fake) { failure, _ in
            SelfTest.check(failure == nil, "Forward retry succeeded")
        }
        finish?(nil, nil)
        SelfTest.check(calls.count == 8 && calls.last == .file(first), "Forward retries just the failed file")
        SelfTest.check(draft.text == "do not forward" && draft.files == [second], "Forward never sends or replaces an existing draft")
        draft.cancel()
        SelfTest.check(!draft.canSend && draft.error == nil, "Cancel explicitly discards text and attachments")

        draft.text = "ack"
        draft.send(using: fake)
        s.log(id, "out", "ack", sourceID: "test:1")
        finish?(nil, "test:1")
        SelfTest.check(s.history[id]?.filter { $0.sourceID == "test:1" }.count == 1, "Echo before callback logged once")
        draft.text = "ack"
        draft.send(using: fake)
        finish?(nil, "test:2")
        SelfTest.check(s.history[id]?.filter { $0.text == "ack" }.count == 2, "Equal text with different IDs is kept")
        if case .sent(let command, let ok, _, let message)? = WAProtocol.parse(#"{"type":"sent","id":"command-42","ok":true,"messageID":"m1"}"#) {
            SelfTest.check(ok && command == "command-42" && message == "m1", "WA helper identifies command and message separately")
        } else { SelfTest.check(false, "WA send acknowledgement parsed") }

        let before = s.history[id]?.count
        draft.text = "do not log after removal"
        draft.send(using: fake)
        discard(id)
        finish?(nil, nil)
        finish = nil
        SelfTest.check(s.history[id]?.count == before && !draft.sending, "Ignore callbacks after contact deletion")

        let timestamp = Date()
        let rows = (1...501).map { Msg(dir: "in", text: String($0), t: timestamp) }
        for limit in [300, 500] {
            var following = TranscriptWindow(Array(rows.prefix(limit)))
            var paused = following
            paused.scrolled(toEnd: false)
            let next = Array(rows[1...limit])
            following.receive(next); paused.receive(next)
            SelfTest.check(following.rows.count == limit && following.latest == rows[limit].id,
                           "A capped transcript follows message \(limit + 1), including equal timestamps")
            SelfTest.check(!following.canRead(latest: rows[limit].id, inVisibleWindow: false), "Inactive windows never clear unread")
            SelfTest.check(following.canRead(latest: rows[limit].id, inVisibleWindow: true), "Active transcript marks its visible end read")
            SelfTest.check(paused.rows.first?.id == rows[0].id && paused.pending &&
                           !paused.canRead(latest: rows[limit].id, inVisibleWindow: true), "Keep scroll position while older messages are read")
            paused.jump(to: next)
            SelfTest.check(!paused.pending && paused.latest == rows[limit].id, "New messages button restores follow mode")
        }
        let decoder = JSONDecoder()
        let legacy = Data(#"{"dir":"in","text":"old","t":1}"#.utf8)
        if let m = try? decoder.decode(Msg.self, from: legacy), let data = try? JSONEncoder().encode(m),
           let saved = try? decoder.decode(Msg.self, from: data) {
            SelfTest.check(saved.id == m.id && m.sourceID == nil, "Old messages gain a stable ID on first save")
        } else { SelfTest.check(false, "Decode legacy message history") }
    }
}
#endif
