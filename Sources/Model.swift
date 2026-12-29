import SwiftUI
import AppKit
import Security

enum Status: String, CaseIterable, Codable {
    case online, away, na, occupied, dnd, ffc, invisible, offline
    var panelLabel: String { self == .online ? "Online" : label }
    var menuLabel: String { // wording of the Online Status menu (reference screenshot)
        switch self {
        case .online: "Available/Connect"; case .away: "Away"; case .na: "N/A (Extended Away)"; case .occupied: "Occupied (Urgent Msgs)"
        case .dnd: "DND (Do not Disturb)"; case .ffc: "Free For Chat"; case .invisible: "Privacy (Invisible)"; case .offline: "Offline/Disconnect"
        }
    }
    var label: String { // status labels
        switch self {
        case .online: "Online"; case .away: "Away"; case .na: "N/A (Extended Away)"
        case .occupied: "Occupied (Urgent Msgs)"; case .dnd: "DND"; case .ffc: "Free For Chat"
        case .invisible: "Invisible"; case .offline: "Offline"
        }
    }
}
struct Contact: Identifiable, Codable, Hashable {
    var name: String; var uin: String; var persona: String? = nil
    var assistant: Bool? = nil     // bot acts like a normal AI assistant (longer, complete answers)
    var initiative: Bool? = nil    // bot writes first from time to time (default on)
    var preset: String? = nil      // relationship preset id (see Presets); nil/"custom" = description only
    var bridge: String? = nil      // phone number / e-mail of an iMessage contact reached through the Messages bridge
    var email: String? = nil, phone: String? = nil   // optional details for "Send Mail" and FaceTime
    var notes: String? = nil       // private notes about the contact (never sent anywhere)
    var autoReply: Bool? = nil     // may get an automatic away reply (needs Auto-reply on in Preferences > Privacy)
    var number: String? = nil  // displayed ICQ number, separate from the history key
    var displayNumber: String { number ?? uin }
    var isLive: Bool { bridge != nil }
    /// An iMessage group chat (bridge = "group:<chat guid>").
    var isGroup: Bool { bridge?.hasPrefix("group:") == true || (isWA && (waJid ?? "").hasSuffix("@g.us")) }
    /// A WhatsApp chat (bridge = "wa:<jid>") reached through the experimental WhatsApp helper.
    var isWA: Bool { bridge?.hasPrefix("wa:") == true }
    var waJid: String? { isWA ? String(bridge!.dropFirst(3)) : nil }
    /// An iMessage contact or group (everything live that is not WhatsApp).
    var isIM: Bool { bridge != nil && !isWA }
    /// A made-up sample friend (neither an AI chatbot nor an iMessage contact): can be hidden in Preferences.
    var isDemo: Bool { persona == nil && bridge == nil }
    /// Address for "Send Mail": the e-mail field, or the iMessage handle when that is an e-mail address.
    var mailAddr: String? { if let e = email, !e.isEmpty { return e }; if let b = bridge, !isGroup, !isWA, b.contains("@") { return b }; return nil }
    /// Number / address for FaceTime: the phone field, or the iMessage handle.
    var callTarget: String? { if isGroup { return nil }; if let p = phone, !p.isEmpty { return p }; if let j = waJid { return j.hasSuffix("@s.whatsapp.net") ? WAProtocol.number(j) : nil }; return bridge }
    var id: String { uin }
    var isBot: Bool { persona != nil }
    var isAssistant: Bool { assistant ?? false }
    var startsChats: Bool { initiative ?? true }
}
/// What the classic contact window shows (Preferences > Main Window).
struct MainOpts: Codable, Equatable {
    // Retro / classic window
    var tabs = true, search = true, icqNow = true, services = true
    var btnInstructions = true, btnRandom = true, btnWeb = true, btnCool = true
    var showOffline = true, showIMessage = true, alwaysOnTop = false
    // Modern Mac window
    var mProfile = true, mToolbar = true, mButtons = true, mOffline = true, mIMessage = true, mOnTop = false
    init() {}
    init(from d: Decoder) throws {   // older stores lack the newer keys: keep their defaults
        self.init()
        let c = try d.container(keyedBy: K.self)
        func g(_ k: K, _ v: inout Bool) { if let x = try? c.decodeIfPresent(Bool.self, forKey: k) { v = x } }
        g(.tabs, &tabs); g(.search, &search); g(.icqNow, &icqNow); g(.services, &services); g(.btnInstructions, &btnInstructions); g(.btnRandom, &btnRandom)
        g(.btnWeb, &btnWeb); g(.btnCool, &btnCool); g(.showOffline, &showOffline); g(.showIMessage, &showIMessage); g(.alwaysOnTop, &alwaysOnTop)
        g(.mProfile, &mProfile); g(.mToolbar, &mToolbar); g(.mButtons, &mButtons); g(.mOffline, &mOffline); g(.mIMessage, &mIMessage); g(.mOnTop, &mOnTop)
    }
    enum K: String, CodingKey { case tabs, search, icqNow, services, btnInstructions, btnRandom, btnWeb, btnCool, showOffline, showIMessage, alwaysOnTop, mProfile, mToolbar, mButtons, mOffline, mIMessage, mOnTop }
}
struct Msg: Codable, Identifiable {
    var dir: String
    var text: String
    var t: Date
    var files: [String]? = nil
    var sourceID: String? = nil  // exact bridge identifier when available
    var id = UUID()             // stable row identity, including equal timestamps
}

extension Msg {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        dir = try c.decode(String.self, forKey: .dir)
        text = try c.decode(String.self, forKey: .text)
        t = try c.decode(Date.self, forKey: .t)
        files = try c.decodeIfPresent([String].self, forKey: .files)
        sourceID = try c.decodeIfPresent(String.self, forKey: .sourceID)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
    }
}
enum FreqMode: String, Codable { case hour, interval }

let dummyMessages = [
    "hey, wassup?", "a/s/l?", "lol that was so funny", "brb, mom needs the phone line",
    "did u see the new Matrix trailer??", "check out my new homepage on geocities",
    "anyone up for Quake 2 tonight?", "my modem keeps dropping the connection again...",
    "u there?", "just downloaded the new Winamp, it rocks", "can u send me that mp3 u mentioned?",
    "gotta go, dinner time. cya later!", "have u heard about Napster? crazy stuff", "omg my pc crashed again :(",
    "happy birthday!!! :-)", "r u coming to the LAN party on saturday?", "what's ur favorite band?",
    "i'm so bored at school today", "added u to my contact list, finally found u!",
    "can u help me with my html? my frames are broken", "did u get my email?", "ttyl, my sister wants the computer",
    "wanna chat later tonight? i'll be on after 8", "lol ur nick is so cool", "just got a 56k modem, finally!",
    "hey, long time no see! how r u?", "sorry, i was afk for a while", "have u tried the new ICQ version yet?",
    "me too! :-D", "ok cool, talk to u tomorrow then",
]
let seedContacts = ["Cool_Dude99", "Angel", "Matrix_Neo", "Sarah", "Sk8erBoy", "Mike"]

struct Saved: Codable {
    var uin = "", nick = "", status = Status.online, sounds = true
    var contacts: [Contact] = [], freqEnabled = true, freqMode = FreqMode.hour, minutes = 15, demoFirst = true
    var aiEnabled = false, history: [String: [Msg]] = [:]
    var apiModel: String? = nil
    var aiProvider: String? = nil, aiModels: [String: String]? = nil
    var simpleMode: Bool? = nil
    var botInit: Bool? = nil, botMin: Int? = nil, botMax: Int? = nil
    var opts: MainOpts? = nil
    var appName: String? = nil
    var bridgeEnabled: Bool? = nil, bridgeLast: Int64? = nil
    var autoAway: Bool? = nil, autoAwayMin: Int? = nil, autoAwayDND: Bool? = nil
    var hideDemo: Bool? = nil, aiDraftIMessage: Bool? = nil, bridgeAutoAdd: Bool? = nil
    var showGroups: Bool? = nil, showReceipts: Bool? = nil
    var awayTexts: [String: String]? = nil
    var waEnabled: Bool? = nil, waAutoAdd: Bool? = nil
    var aiLocal: Bool? = nil, aiSummary: Bool? = nil, autoReplyOn: Bool? = nil, autoReplyText: String? = nil, autoReplyAI: Bool? = nil, autoReplied: [String: Double]? = nil
    var aiHelperTarget: String? = nil, heldAutoReplies: Set<String>? = nil
}

/// Profile location. Test runs never use the live data directory.
enum Persist {
    #if DEBUG
    static let testMode = ["ICQ_SNAPSHOT", "ICQ_SELFTEST", "ICQ_THEMELOOP", "ICQ_XP_DEMO"].contains { ProcessInfo.processInfo.environment[$0] != nil }
    #else
    static var testMode: Bool { false }
    #endif
    private static let testDir = FileManager.default.temporaryDirectory.appendingPathComponent("icq-test-" + UUID().uuidString)
    static var dir: URL {
        let fm = FileManager.default
        if testMode { return testDir }
        if let d = ProcessInfo.processInfo.environment["ICQUEL_DATA_DIR"], !d.isEmpty { return URL(fileURLWithPath: d, isDirectory: true) }
        return fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("ICQuel")
    }
    static var file: URL { files.file }
    static func load() -> Data? { try? Data(contentsOf: file) }
}

enum Keychain { // the AI API key lives in the login keychain, not in UserDefaults
    private static func base(_ account: String) -> [String: Any] { [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "ICQ99b", kSecAttrAccount as String: account] }
    static func set(_ v: String, account: String = "ai-api-key") {
        guard !Persist.testMode else { return }
        SecItemDelete(base(account) as CFDictionary)
        guard !v.isEmpty else { return }
        var a = base(account); a[kSecValueData as String] = Data(v.utf8); SecItemAdd(a as CFDictionary, nil)
    }
    static func get(account: String = "ai-api-key") -> String {
        guard !Persist.testMode else { return "" }
        var q = base(account); q[kSecReturnData as String] = true; q[kSecMatchLimit as String] = kSecMatchLimitOne
        var r: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &r) == errSecSuccess, let d = r as? Data else { return "" }
        return String(decoding: d, as: UTF8.self)
    }
}

final class Store: ObservableObject {
    static let shared = Store()
    @Published var uin = ""
    @Published var nick = ""
    @Published var status = Status.online {
        didSet {
            guard status != oldValue else { return }
            statusSince = Date()
            let quietSet: Set<Status> = [.away, .na, .occupied, .dnd]
            if quietSet.contains(oldValue) && !quietSet.contains(status) && aiSummary && aiEnabled { DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { self.summarizeUnread() } }
        }
    }
    var statusSince = Date()
    @Published var attachments: [String: [URL]] = [:]   // files / pictures waiting in the send window
    @Published var sounds = true
    @Published var contacts: [Contact] = []
    @Published var freqEnabled = true
    @Published var freqMode = FreqMode.hour
    @Published var minutes = 15
    @Published var demoFirst = true
    @Published var aiEnabled = false { didSet { if aiEnabled != oldValue { aiRevision += 1 } } }
    @Published var apiModel = "claude-haiku-5-5" { didSet { if apiModel != oldValue { aiRevision += 1 } } }
    @Published var simpleMode = false
    @Published var botInit = true
    @Published var opts = MainOpts()
    @Published var appName = "ICQuel"
    @Published var bridgeEnabled = false
    @Published var bridgeStatus = "Off"
    var bridgeLast: Int64 = 0
    @Published var autoAway = false          // switch to Away / DND after some minutes without keyboard or mouse use
    @Published var autoAwayMin = 15
    @Published var autoAwayDND = false       // false = Away, true = Do Not Disturb
    @Published var hideDemo = false          // hide the made-up sample contacts
    @Published var awayTexts: [String: String] = [:]   // my message per status (edited in the status message window)
    static let defaultAway = ["away": "I'm away from my computer right now.", "na": "I'm not available. Please leave a message.", "occupied": "I'm busy right now – urgent messages only.",
                              "dnd": "Please do not disturb.", "ffc": "I'm free for a chat!"]
    func awayText(_ st: Status) -> String { awayTexts[st.rawValue] ?? Store.defaultAway[st.rawValue] ?? "" }
    @Published var waAutoAdd = false         // unknown WhatsApp 1:1 senders become contacts (off: they are dropped)
    @Published var waEnabled = false         // experimental WhatsApp helper (Preferences > Privacy)
    @Published var showGroups = false        // group chats can be imported and are shown (off by default)
    @Published var showReceipts = true       // "delivered / read" under my last message
    @Published var receipts: [String: String] = [:]
    @Published var bridgeAutoAdd = false     // new 1:1 iMessages from people that are not imported yet create a contact (off by default: privacy)
    @Published var aiDraftIMessage = false   // AI writes a reply DRAFT for incoming iMessages (never sent by the app)
    @Published var aiDrafts: [String: String] = [:]
    @Published var aiLocal = false           // Apple's on-device model for drafts, summaries and auto-replies
    @Published var aiSummary = false         // "what did I miss" summary when I am back
    @Published var autoReplyOn = false       // automatic away reply to allowed contacts (iMessage)
    @Published var autoReplyText = "Sorry, I can't answer right now. I'll get back to you later. (automatic reply)"
    @Published var autoReplyAI = false       // the AI writes the away reply
    var autoReplied: [String: Double] = [:]  // contact -> time of the last automatic reply
    @Published var drafting = Set<String>()   // contacts for whom the AI is writing a draft right now
    var lastAIError = Date.distantPast
    @Published var helperStatus = ""
    var pendingAutoReplies = Set<String>()
    @Published var heldAutoReplies = Set<String>()
    @Published var botMin = 5
    @Published var botMax = 20
    @Published var history: [String: [Msg]] = [:]
    @Published var online = Set<String>()
    @Published var unread: [String: [Msg]] = [:]
    @Published var flash = false
    @Published var selected: String?
    var aiKeys = AIKeys()
    var aiRevision = 0, modelRequest = 0
    @Published var aiProvider = AIProvider.anthropic
    var aiModels: [String: String] = [:]
    @Published var modelList: [String: [String]] = [:]
    @Published var keyStatus = ""
    /// Entries of the model drop-down: the live list (else the built-in one), always including the current choice.
    func modelChoices() -> [String] {
        var l = modelList[aiProvider.rawValue] ?? aiProvider.fallbackModels
        if !apiModel.isEmpty, !l.contains(apiModel) { l.insert(apiModel, at: 0) }
        return l
    }
    private var plan: [Date] = [], windowEnd = Date(), nextAt = Date(), lastMsg = -1
    private var sched: Timer?, first: Timer?

    init() {
        if let s = Persist.openProfile() {
            uin = s.uin; nick = s.nick; status = s.status; sounds = s.sounds; contacts = s.contacts
            freqEnabled = s.freqEnabled; freqMode = s.freqMode; minutes = s.minutes; demoFirst = s.demoFirst
            aiEnabled = s.aiEnabled; history = s.history; simpleMode = s.simpleMode ?? false
            aiProvider = AIProvider(rawValue: s.aiProvider ?? "") ?? .anthropic
            aiModels = s.aiModels ?? [:]
            apiModel = s.apiModel ?? aiModels[aiProvider.rawValue] ?? aiProvider.defaultModel
            botInit = s.botInit ?? true; botMin = s.botMin ?? 5; botMax = s.botMax ?? 20; opts = s.opts ?? MainOpts(); appName = s.appName ?? "ICQuel"; bridgeEnabled = s.bridgeEnabled ?? false; bridgeLast = s.bridgeLast ?? 0
            autoAway = s.autoAway ?? false; autoAwayMin = s.autoAwayMin ?? 15; autoAwayDND = s.autoAwayDND ?? false
            hideDemo = s.hideDemo ?? false; aiDraftIMessage = s.aiDraftIMessage ?? false; bridgeAutoAdd = s.bridgeAutoAdd ?? false; showGroups = s.showGroups ?? false; awayTexts = s.awayTexts ?? [:]; waEnabled = s.waEnabled ?? false; waAutoAdd = s.waAutoAdd ?? false; showReceipts = s.showReceipts ?? true
            aiLocal = s.aiLocal ?? false; aiSummary = s.aiSummary ?? false; autoReplyOn = s.autoReplyOn ?? false; autoReplyAI = s.autoReplyAI ?? false
            if let t = s.autoReplyText, !t.isEmpty { autoReplyText = t }; autoReplied = s.autoReplied ?? [:]
            heldAutoReplies = s.heldAutoReplies ?? []
            // Older confirmations always named Anthropic, even for a different destination.
            if !aiLocal && s.aiHelperTarget != helperTarget { revokeCloudPermissions() }
        }
        online = Set(contacts.filter { $0.isBot || $0.isLive }.map(\.uin))   // AI chatbots and bridged contacts are always shown online
    }
    @discardableResult func save() -> Bool { Persist.write(snapshot()) }
    func snapshot() -> Saved {
        Saved(uin: uin, nick: nick, status: status, sounds: sounds, contacts: contacts, freqEnabled: freqEnabled,
                      freqMode: freqMode, minutes: minutes, demoFirst: demoFirst, aiEnabled: aiEnabled, history: history, apiModel: apiModel, aiProvider: aiProvider.rawValue, aiModels: aiModels, simpleMode: simpleMode, botInit: botInit, botMin: botMin, botMax: botMax, opts: opts, appName: appName, bridgeEnabled: bridgeEnabled, bridgeLast: bridgeLast, autoAway: autoAway, autoAwayMin: autoAwayMin, autoAwayDND: autoAwayDND, hideDemo: hideDemo, aiDraftIMessage: aiDraftIMessage, bridgeAutoAdd: bridgeAutoAdd, showGroups: showGroups, showReceipts: showReceipts, awayTexts: awayTexts, waEnabled: waEnabled, waAutoAdd: waAutoAdd, aiLocal: aiLocal, aiSummary: aiSummary, autoReplyOn: autoReplyOn, autoReplyText: autoReplyText, autoReplyAI: autoReplyAI, autoReplied: autoReplied, aiHelperTarget: helperTarget, heldAutoReplies: heldAutoReplies)
    }
    static func newUin() -> String { String(Int.random(in: 10_000_000...99_999_999)) }
    func contact(_ uin: String) -> Contact? {
        let matches = contacts.lazy.filter { $0.uin == uin }.prefix(2)
        return matches.count == 1 ? matches.first : nil
    }

    @discardableResult func add(_ name: String, uin: String = "") -> Contact? {
        let n = name.trimmingCharacters(in: .whitespaces); guard !n.isEmpty else { return nil }
        let u = uin.trimmingCharacters(in: .whitespaces)
        guard u.isEmpty || (u != self.uin && !contacts.contains { $0.displayNumber == u }) else { return nil }
        let c = newContact(n, number: u)
        contacts.append(c); online.insert(c.uin); save(); return c
    }
    func remove(_ uin: String) {
        guard contact(uin) != nil else { return }
        contacts.removeAll { $0.uin == uin }; unread[uin] = nil; online.remove(uin)
        attachments[uin] = nil; receipts[uin] = nil; aiDrafts[uin] = nil
        Delivery.discard(uin)
        if selected == uin { selected = nil }
        save()
    }
    func log(_ uin: String, _ dir: String, _ text: String, _ t: Date = Date(), files: [String]? = nil, sourceID: String? = nil) {
        appendMessage(Msg(dir: dir, text: text, t: t, files: files, sourceID: sourceID), to: uin)
    }
    private func appendMessage(_ message: Msg, to uin: String) {
        if receipts[uin] != nil { receipts[uin] = nil }
        history[uin, default: []].append(message)
        if let n = history[uin]?.count, n > 500 { history[uin]?.removeFirst(n - 500) }
        save()
    }
    /// Away / N/A / Occupied / Do Not Disturb: no sample messages and no chatbot messages of their own (replies to something you wrote still come).
    /// Real iMessages are never held back.
    var quiet: Bool { [.away, .na, .occupied, .dnd].contains(status) }
    private var idleTimer: Timer?, autoApplied = false, prevStatus = Status.online
    func startIdleWatch() {
        idleTimer?.invalidate()
        idleTimer = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in self?.idleCheck() }
    }
    func stopIdleWatch() { idleTimer?.invalidate() }
    private func idleCheck() {
        let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
        let target: Status = autoAwayDND ? .dnd : .away
        if autoApplied {
            if status != target { autoApplied = false }                       // changed by hand meanwhile: leave it alone
            else if idle < 5 { status = prevStatus; autoApplied = false; save(); ICQ.refreshTray() }
        } else if autoAway, !uin.isEmpty, idle >= Double(max(1, autoAwayMin)) * 60, status == .online || status == .ffc {
            prevStatus = status; status = target; autoApplied = true; ICQ.refreshTray()
        }
    }
    func simulatePresence() { online = Set(contacts.filter { $0.isBot || $0.isLive || Double.random(in: 0...1) < 0.65 }.map(\.uin)) }
    func shuffleOne() { // simulated contacts come and go; AI chatbots never leave
        guard !uin.isEmpty, status != .offline, let c = contacts.filter({ !$0.isBot && !$0.isLive }).randomElement() else { return }
        if online.contains(c.uin) { online.remove(c.uin) } else { online.insert(c.uin) }
    }

    // message scheduler: 1-3 messages per random hour window, or every X minutes
    func resetSched() {
        stopSched()
        guard !uin.isEmpty, freqEnabled else { return }
        planNow()
        sched = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
    }
    func stopSched() { sched?.invalidate(); first?.invalidate(); plan = [] }
    func startDemoFirst() { first = Timer.scheduledTimer(withTimeInterval: 10, repeats: false) { [weak self] _ in self?.deliver() } }
    private func planNow() {
        let now = Date()
        if freqMode == .hour {
            windowEnd = now.addingTimeInterval(3600)
            plan = (0..<Int.random(in: 1...3)).map { _ in now.addingTimeInterval(.random(in: 20..<3600)) }.sorted()
        } else { nextAt = now.addingTimeInterval(Double(minutes) * 60) }
    }
    private func tick() {
        let now = Date()
        if freqMode == .hour {
            if let p = plan.first, now >= p { plan.removeFirst(); deliver() }
            if now >= windowEnd { planNow() }
        } else if now >= nextAt { deliver(); nextAt = now.addingTimeInterval(Double(minutes) * 60) }
    }
    func deliver(to chosen: Contact? = nil, text: String? = nil, files: [String]? = nil, date: Date = Date(), sourceID: String? = nil) {
        if chosen == nil && quiet { return }                                  // scheduled sample message while Away / DND
        guard status != .offline, let c = chosen ?? contacts.filter({ online.contains($0.uin) && !$0.isLive && !(hideDemo && $0.isDemo) }).randomElement() else { return }
        var t = text ?? ""
        if text == nil { var i: Int; repeat { i = Int.random(in: 0..<dummyMessages.count) } while i == lastMsg; lastMsg = i; t = dummyMessages[i] }
        guard isCurrentRecipient(c) else { return }
        let m = Msg(dir: "in", text: t, t: date, files: files, sourceID: sourceID)
        unread[c.uin, default: []].append(m)
        appendMessage(m, to: c.uin)
        guard !Persist.testMode else { return }
        Sound.event("message")
        NSApp.requestUserAttention(.informationalRequest)
        // like ICQ: no pop-up, the contact flashes an envelope until you open it (an already open session just keeps running)
    }
    @discardableResult func addBot(_ name: String, persona: String, assistant: Bool = false, initiative: Bool = true, preset: String = "custom") -> Contact? {
        let n = name.trimmingCharacters(in: .whitespaces); guard !n.isEmpty else { return nil }
        var c = newContact(n)
        c.persona = persona.trimmingCharacters(in: .whitespacesAndNewlines)
        c.assistant = assistant; c.initiative = initiative; c.preset = preset
        contacts.append(c); online.insert(c.uin); save(); return c
    }
    func editBot(_ uin: String, name: String, persona: String, assistant: Bool, initiative: Bool, preset: String = "custom") {
        guard let i = contacts.firstIndex(where: { $0.uin == uin }) else { return }
        contacts[i].name = name.trimmingCharacters(in: .whitespaces); contacts[i].persona = persona.trimmingCharacters(in: .whitespacesAndNewlines)
        contacts[i].assistant = assistant; contacts[i].initiative = initiative; contacts[i].preset = preset; save()
    }
    func toggleAssistant(_ uin: String) {
        guard let i = contacts.firstIndex(where: { $0.uin == uin }) else { return }
        contacts[i].assistant = !(contacts[i].assistant ?? false); save()
    }

    /// The user just sent a message. Simulated contacts answer with a dummy line, but only while they are online;
    /// AI chatbots (always online) answer through the AI if enabled and keyed, otherwise with a dummy line.
    func botReply(_ uin: String) {
        #if DEBUG
        if Persist.testMode && ProcessInfo.processInfo.environment["ICQ_XP_DEMO"] == nil { return }
        #endif
        guard let c = contact(uin), !c.isLive, status != .offline else { return }
        guard c.isBot else {
            guard online.contains(uin) else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + .random(in: 3.0...8.0)) { if self.online.contains(uin) && self.status != .offline { self.deliver(to: c) } }
            return
        }
        runBot(c, initiate: false)
    }

    // MARK: Messages bridge
    private var bridgeTimer: Timer?
    private var polling = false
    /// "✓ Delivered" / "✓✓ Read 14:05" under my newest message.
    static func receiptText(_ state: Int, _ date: Date) -> String {
        let f = DateFormatter(); f.dateFormat = Calendar.current.isDateInToday(date) ? "HH:mm" : "d MMM HH:mm"
        return state == 2 ? "✓✓ Read " + f.string(from: date) : (state == 1 ? "✓ Delivered" : "Sent")
    }
    func startBridge() {
        bridgeTimer?.invalidate(); bridgeTimer = nil
        guard bridgeEnabled else { bridgeStatus = "Off"; return }
        switch Bridge.checkAccess() {
        case .ok:
            bridgeStatus = "Connected to Messages"
            if bridgeLast == 0 {
                guard let top = Bridge.maxRowID() else {
                    bridgeStatus = "Could not read the latest message ID. Reconnect Messages to retry."
                    return
                }
                bridgeLast = top
                save()
            }
            bridgeTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in self?.bridgePoll() }
        case .noFullDiskAccess: bridgeStatus = "Needs Full Disk Access (System Settings > Privacy & Security)"
        case .missing: bridgeStatus = "Messages database not found"
        }
    }
    func stopBridge() { bridgeTimer?.invalidate(); bridgeTimer = nil; receipts.removeAll() }
    private func bridgePoll() {
        guard bridgeEnabled, !polling, status != .offline, bridgeAutoAdd || contacts.contains(where: \.isIM) else { return }
        polling = true
        let after = bridgeLast, policy = inboxPolicy
        let pending = contacts.compactMap { c -> (String, String, Int)? in
            // Messages may mark a message read as soon as its window opens.
            guard let h = c.bridge, c.isIM, !c.isGroup, isCurrentRecipient(c), let q = unread[c.uin],
                  !q.isEmpty, q.allSatisfy({ Date().timeIntervalSince($0.t) > 120 }) else { return nil }
            return (c.uin, h, q.count)
        }
        let wantReceipts = showReceipts ? contacts.compactMap { c -> (String, String, String)? in
            guard let h = c.bridge, c.isIM, !c.isGroup, isCurrentRecipient(c), let last = history[c.uin]?.last,
                  last.dir == "out", let source = last.sourceID, source.hasPrefix("im:") else { return nil }
            return (c.uin, h, source)
        } : []
        DispatchQueue.global(qos: .utility).async {
            let batch = Bridge.incoming(after: after, policy: policy)
            let states = pending.map { ($0.0, $0.2, Bridge.unreadAmongLatest(handle: $0.1, n: $0.2)) }
            let rc = wantReceipts.map { ($0.0, $0.2, Bridge.receipt(handle: $0.1, sourceID: $0.2)) }
            DispatchQueue.main.async {
                self.polling = false
                guard self.bridgeEnabled, self.bridgeTimer != nil, self.status != .offline,
                      self.bridgeLast == after, self.inboxPolicy == policy else { return }
                var receipts = [String: String]()
                if self.showReceipts {
                    for (id, source, result) in rc {
                        if let result, self.history[id]?.last?.sourceID == source {
                            receipts[id] = Store.receiptText(result.state, result.date)
                        }
                    }
                }
                if receipts != self.receipts { self.receipts = receipts }
                var changed = false
                for (id, count, newCount) in states {
                    if let cur = self.unread[id], cur.count == count, newCount < count {
                        self.unread[id] = newCount == 0 ? nil : Array(cur.suffix(newCount))
                        changed = true
                    }
                }
                if changed { ICQ.refreshTray() }
                if let batch { self.commitInbox(batch) }
            }
        }
    }
    /// Contacts that carry their phone number / address as name get the real name from the Contacts app.
    func nameFromContacts(_ c: Contact) {
        guard let h = c.bridge, c.isIM, !c.isGroup else { return }
        Bridge.names(for: [h]) { n in DispatchQueue.main.async {
            if let nm = n[h], let i = self.contacts.firstIndex(where: { $0.uin == c.uin }), self.contacts[i].name == h { self.contacts[i].name = nm; self.save() }
        } }
    }
    @discardableResult func addBridgeContact(_ name: String, handle: String, importRecent: Bool = true) -> Contact? {
        let n = name.trimmingCharacters(in: .whitespaces), h = handle.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty, Bridge.canonical(h) != nil,
              !contacts.contains(where: { $0.isIM && !$0.isGroup && Bridge.same($0.bridge ?? "", h) }) else { return nil }
        let c = newContact(n, bridge: h)
        contacts.append(c); online.insert(c.uin); save()
        if importRecent, !Persist.testMode {
            DispatchQueue.global(qos: .utility).async {
                let recent = Bridge.recent(handle: h, limit: 5)
                DispatchQueue.main.async { self.mergeRecent(recent, for: c) }
            }
        }
        return c
    }

    /// A message from the WhatsApp helper: only chats you imported are shown; everything else is dropped.
    func waIncoming(_ m: WAMessage) {
        guard let admission = waAdmission(m) else { return }
        let found: Contact?
        switch admission {
        case .existing(let id): found = contact(id)
        case .add(let jid): found = addWAContact(m.name.isEmpty ? WAProtocol.number(jid) : m.name, jid: jid)
        }
        guard let c = found else { return }
        if m.fromMe {
            // Local echoes and messages from other devices can have identical text.
            let sourceID = m.id.isEmpty ? nil : "wa:" + m.id
            if let sourceID, history[c.uin]?.contains(where: { $0.sourceID == sourceID }) == true { return }
            log(c.uin, "out", m.text, m.date, files: m.files.isEmpty ? nil : m.files, sourceID: sourceID)
            return
        }
        let who = m.name.isEmpty ? WAProtocol.number(m.from.contains("@") ? m.from : m.from + "@s.whatsapp.net") : m.name
        let text = m.group ? (m.text.isEmpty ? "" : who + ": " + m.text) : m.text
        deliver(to: c, text: text, files: m.files.isEmpty ? nil : m.files, date: m.date, sourceID: "wa:" + m.id)
    }
    @discardableResult func addWAContact(_ name: String, jid: String) -> Contact? {
        guard let jid = WAAdmission.canonical(jid),
              !contacts.contains(where: { $0.waJid.flatMap(WAAdmission.canonical) == jid }) else { return nil }
        let key = "wa:" + jid
        let c = newContact(name, bridge: key)
        contacts.append(c); online.insert(c.uin); save(); return c
    }
    /// A group chat as a contact (bridge = "group:<guid>"); the last 5 messages are loaded, incoming ones prefixed with the sender.
    @discardableResult func addGroupContact(_ name: String, guid: String) -> Contact? {
        let key = "group:" + guid
        guard showGroups, !guid.isEmpty, !contacts.contains(where: { $0.bridge == key }) else { return nil }
        let c = newContact(name, bridge: key)
        contacts.append(c); online.insert(c.uin); save()
        if !Persist.testMode {
            DispatchQueue.global(qos: .utility).async {
                let recent = Bridge.recentGroup(guid: guid, limit: 5)
                DispatchQueue.main.async { self.mergeRecent(recent, for: c) }
            }
        }
        return c
    }
    /// "Sender: text" for group messages (sender named from the contact list, else the handle).
    func groupText(_ handle: String, _ text: String, mine: Bool) -> String {
        if mine || handle.isEmpty { return text }
        let matches = contacts.filter { $0.isIM && !$0.isGroup && Bridge.same($0.bridge ?? "", handle) }
        let who = matches.count == 1 ? matches[0].name : handle
        return text.isEmpty ? "" : who + ": " + text
    }

    // MARK: chatbots that write first, at randomised intervals
    private var botNext: [String: Date] = [:]
    private var botTimer: Timer?
    func startBots() {
        botTimer?.invalidate()
        botTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.botTick() }
    }
    func stopBots() { botTimer?.invalidate(); botNext = [:] }
    private func gap(first: Bool) -> TimeInterval {
        let lo = max(1, min(botMin, botMax)), hi = max(lo, botMax)
        return first ? .random(in: 45...Double(lo) * 60) : .random(in: Double(lo) * 60...Double(hi) * 60)
    }
    private func botTick() {
        guard botInit, status != .offline, !quiet, !uin.isEmpty else { return }
        let now = Date()
        for c in contacts where c.isBot && c.startsChats {
            guard let n = botNext[c.uin] else { botNext[c.uin] = now.addingTimeInterval(gap(first: true)); continue }
            guard now >= n else { continue }
            if let last = history[c.uin]?.last, now.timeIntervalSince(last.t) < 120 { botNext[c.uin] = now.addingTimeInterval(60); continue } // chat in progress
            botNext[c.uin] = now.addingTimeInterval(gap(first: false)); botInitiate(c)
        }
    }
    func botInitiate(_ c: Contact) { runBot(c, initiate: true) }
    var unreadCount: Int { unread.values.reduce(0) { $0 + $1.count } }
}

enum Sound { // sound files of the active theme / built-in set
    private static var live: [NSSound] = []
    private static var last: [String: Date] = [:]
    private static let hold = ["msgtype": 1.6, "msgback": 0.5] // long typing samples: don't stack them on every keystroke
    /// Which original WAV plays for an event; changeable on Preferences > Sounds.
    static let defaults = ["online": "hello", "message": "chime", "chat": "pop", "url": "ping", "file": "drop", "external": "bell", "phone": "ring", "contact": "tick"]
    static func file(for event: String) -> String {
        if let u = (UserDefaults.standard.dictionary(forKey: "snd_files") as? [String: String])?[event], Assets.resource("sounds", u + ".wav") != nil { return u }
        if let file = Assets.active?.pack.sounds?[event] { return file }
        if Theme.isXP && event == "message" { return "xp_message" }
        return defaults[event] ?? event
    }
    static func setFile(_ f: String, for event: String) {
        var d = (UserDefaults.standard.dictionary(forKey: "snd_files") as? [String: String]) ?? [:]; d[event] = f; UserDefaults.standard.set(d, forKey: "snd_files")
    }
    /// Each event can be switched off on its own (Preferences > Sounds).
    static func isOn(_ e: String) -> Bool { UserDefaults.standard.object(forKey: e == "message" ? "snd_message" : "snd_on_" + e) as? Bool ?? true }
    static func setOn(_ e: String, _ v: Bool) { UserDefaults.standard.set(v, forKey: e == "message" ? "snd_message" : "snd_on_" + e) }
    static func event(_ e: String) { if isOn(e) { play(file(for: e)) } }
    static func play(_ name: String) {
        let s = Store.shared; guard !Persist.testMode, s.sounds, s.status != .dnd else { return }
        if hold[name] != nil, !Attach.typeSound { return }
        if let h = hold[name], let t = last[name], Date().timeIntervalSince(t) < h { return }
        last[name] = Date()
        let clip = name == "startup" && Theme.isXP && Assets.active == nil ? "xp_startup" : name
        if let f = Assets.resource("sounds", clip + ".wav"), let snd = NSSound(contentsOfFile: f, byReference: false) { live.append(snd); snd.play(); if live.count > 12 { live.removeFirst() } }
    }
}

/// Guards of the automatic away reply (pure, covered by SelfTest): opt-in, quiet status, allowed contact, 1:1 iMessage only, only messages after the status was set, once per 6 hours.
enum AutoReplyRule {
    static func allows(enabled: Bool, quiet: Bool, contactAllowed: Bool, imessage: Bool, group: Bool, msgDate: Date, statusSince: Date, lastReply: Double?, now: Double) -> Bool {
        guard enabled, quiet, contactAllowed, imessage, !group, msgDate > statusSince else { return false }
        if let l = lastReply, now - l < 6 * 3600 { return false }
        return true
    }
}
