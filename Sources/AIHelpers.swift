import Foundation

/// Accessed on the UI thread. Only the Keychain read happens in the background.
/// An edit made while a read is pending supersedes the older result.
final class AIKeys {
    typealias ReturnKey = (String) -> Void
    typealias Read = (AIProvider, @escaping ReturnKey) -> Void
    private var cache: [AIProvider: String] = [:]
    private var waiters: [AIProvider: [ReturnKey]] = [:]
    private let read: Read

    init(read: @escaping Read = { provider, finish in
        guard !Persist.testMode else { finish(""); return }
        DispatchQueue.global(qos: .utility).async {
            let key = Keychain.get(account: provider.account)
            DispatchQueue.main.async { finish(key) }
        }
    }) { self.read = read }

    subscript(provider: AIProvider) -> String? { cache[provider] }

    func load(_ provider: AIProvider, done: @escaping ReturnKey) {
        if let key = cache[provider] { done(key); return }
        waiters[provider, default: []].append(done)
        guard waiters[provider]?.count == 1 else { return }
        read(provider) { key in
            guard self.waiters[provider] != nil else { return }
            self.resolve(provider, key)
        }
    }

    func resolve(_ provider: AIProvider, _ key: String) {
        cache[provider] = key
        let callbacks = waiters.removeValue(forKey: provider) ?? []
        callbacks.forEach { $0(key) }
    }
}

extension Store {
    var apiKey: String {
        get { aiKeys[aiProvider] ?? "" }
        set {
            let provider = aiProvider
            aiRevision += 1
            modelRequest += 1
            objectWillChange.send()
            Keychain.set(newValue, account: provider.account)
            aiKeys.resolve(provider, newValue)
            modelList[provider.rawValue] = nil
            keyStatus = ""
        }
    }

    /// The callback always gets the key for the requested service, even after a switch.
    func loadKeyAsync(_ done: @escaping (String) -> Void) {
        let provider = aiProvider
        let cached = aiKeys[provider] != nil
        aiKeys.load(provider) { value in
            if !cached, self.aiProvider == provider { self.objectWillChange.send() }
            done(value)
        }
    }

    func refreshModels() {
        let provider = aiProvider
        modelRequest += 1
        let request = modelRequest
        loadKeyAsync { key in
            guard request == self.modelRequest, provider == self.aiProvider else { return }
            guard !key.isEmpty else { self.keyStatus = ""; return }
            guard !Persist.testMode else { return }
            self.keyStatus = "Checking key…"
            Task { @MainActor in
                do {
                    let models = try await AIChat.fetchModels(provider: provider, key: key)
                    guard request == self.modelRequest, provider == self.aiProvider else { return }
                    self.modelList[provider.rawValue] = models
                    self.keyStatus = "Key works · \(models.count) models available"
                } catch {
                    guard request == self.modelRequest, provider == self.aiProvider else { return }
                    self.keyStatus = error.localizedDescription
                }
            }
        }
    }

    func switchProvider(_ provider: AIProvider) {
        guard provider != aiProvider else { return }
        aiModels[aiProvider.rawValue] = apiModel
        aiRevision += 1
        aiProvider = provider
        apiModel = aiModels[provider.rawValue] ?? provider.defaultModel
        keyStatus = ""
        if !aiLocal { revokeCloudPermissions() }
        refreshModels()
        save()
    }

    var helperTarget: String { aiLocal ? "local" : aiProvider.rawValue }
    var helperDestination: String {
        aiLocal ? "Apple Intelligence processes this text on your Mac. If it is unavailable, the request stops."
                : "This sends the text to \(aiProvider.title) using your API key."
    }

    func setLocalHelpers(_ local: Bool) {
        guard local != aiLocal else { return }
        aiRevision += 1
        aiLocal = local
        helperStatus = ""
        if !local { revokeCloudPermissions() }
        save()
    }

    func revokeCloudPermissions() {
        guard aiDraftIMessage || aiSummary || autoReplyAI else { return }
        aiDraftIMessage = false
        aiSummary = false
        aiDrafts.removeAll()
        if autoReplyAI { autoReplyAI = false; autoReplyOn = false }
        helperStatus = "iMessage AI features were paused. Enable each feature again to allow \(aiProvider.title) to process its text."
    }

    func confirmHelper(_ title: String, _ detail: String, button: String = "Enable", _ approved: @escaping () -> Void) {
        let target = helperTarget, revision = aiRevision
        retroBox(title, detail + "\n\n" + helperDestination, icon: "question32", buttons: [button, "Cancel"]) {
            guard $0 == 0, self.helperTarget == target, self.aiRevision == revision else { return }
            self.helperStatus = ""
            approved()
        }
    }

    private func helperError(_ message: String, manual: Bool = false) {
        helperStatus = message
        guard !Persist.testMode, manual || Date().timeIntervalSince(lastAIError) > 60 else { return }
        lastAIError = Date()
        notice(message)
    }

    /// Capture the model and provider before any asynchronous work. A stale key lookup cancels its job.
    func withEngine(helper: Bool = true, _ done: @escaping (AIChat.Engine?) -> Void) {
        guard aiEnabled else { done(nil); return }
        if helper && aiLocal { done(.local); return }
        let revision = aiRevision, provider = aiProvider, model = apiModel
        loadKeyAsync { key in
            guard self.aiRevision == revision, self.aiProvider == provider, self.aiEnabled,
                  !(helper && self.aiLocal), self.apiKey == key else { done(nil); return }
            guard !key.isEmpty else {
                if helper { self.helperError("Add a key for \(provider.title) in Preferences > Privacy or choose on-device processing.") }
                done(nil)
                return
            }
            done(.cloud(.init(provider: provider, key: key, model: model)))
        }
    }

    func runBot(_ c: Contact, initiate: Bool) {
        guard let persona = c.persona, !c.isLive else { return }
        let revision = aiRevision, me = nick, hist = history[c.uin] ?? []
        func valid() -> Bool {
            self.aiRevision == revision && self.status != .offline && (!initiate || !self.quiet)
                && self.contact(c.uin) == c && self.isCurrentRecipient(c)
        }
        guard valid() else { return }
        withEngine(helper: false) { engine in
            guard valid() else { return }
            guard case .cloud(let cloud) = engine else {
                DispatchQueue.main.asyncAfter(deadline: .now() + (initiate ? 0 : .random(in: 2.0...5.0))) {
                    if valid() { self.deliver(to: c) }
                }
                return
            }
            Task { @MainActor in
                guard valid() else { return }
                do {
                    let text = try await AIChat.reply(nick: c.name, persona: persona, user: me, history: hist, cloud: cloud,
                                                      assistant: c.isAssistant, initiate: initiate, preset: Presets.get(c.preset))
                    if !initiate { try await Task.sleep(nanoseconds: UInt64.random(in: 1_000_000_000...2_500_000_000)) }
                    if valid() { self.deliver(to: c, text: text) }
                } catch {
                    if valid(), !initiate { notice("AI chat error (\(c.name)): \(error.localizedDescription)") }
                }
            }
        }
    }

    func canDraft(_ c: Contact) -> Bool {
        aiEnabled && aiDraftIMessage && bridgeEnabled && c.isIM && !c.isGroup && isCurrentRecipient(c)
    }

    func prepareDraft(for c: Contact, force: Bool = false) {
        guard canDraft(c), drafting.insert(c.uin).inserted else { return }
        let revision = aiRevision
        func valid() -> Bool { self.aiRevision == revision && self.canDraft(c) }
        withEngine { engine in
            Task { @MainActor in
                defer { self.drafting.remove(c.uin) }
                guard let engine, valid() else { return }
                let history = self.history[c.uin] ?? []
                do {
                    let text = try await AIChat.draft(contact: c.name, user: self.nick, history: history, engine: engine)
                    guard valid(), self.history[c.uin]?.last?.id == history.last?.id else { return }
                    self.aiDrafts[c.uin] = text
                } catch {
                    if valid() { self.helperError("The reply draft for \(c.name) failed.\n\(error.localizedDescription)", manual: force) }
                }
            }
        }
    }

    func summaryText() -> String {
        guard bridgeEnabled else { return "" }
        let chats = contacts.compactMap { c -> String? in
            guard c.isIM, !c.isGroup || showGroups, isCurrentRecipient(c), let q = unread[c.uin], !q.isEmpty else { return nil }
            return "Chat with \(c.name):\n" + q.suffix(8).map { "- " + $0.text }.joined(separator: "\n")
        }
        return String(chats.joined(separator: "\n\n").prefix(4000))
    }

    func summarizeUnread(manual: Bool = false) {
        guard aiEnabled, bridgeEnabled, manual || aiSummary else { return }
        guard !summaryText().isEmpty else { if manual { notice("There are no unread iMessages.") }; return }
        if manual && !aiSummary {
            confirmHelper("Summarize once?", "Summarize unread iMessages in enabled chats once, including visible iMessage groups.", button: "Summarize") {
                self.runSummary(once: true, manual: true)
            }
        } else { runSummary(once: false, manual: manual) }
    }

    private func runSummary(once: Bool, manual: Bool) {
        let revision = aiRevision
        func valid() -> Bool { self.aiRevision == revision && self.aiEnabled && self.bridgeEnabled && (once || self.aiSummary) }
        withEngine { engine in
            Task { @MainActor in
                guard let engine, valid() else { return }
                let text = self.summaryText()
                guard !text.isEmpty else { return }
                do {
                    let summary = try await AIChat.summarize(text, engine: engine)
                    if valid(), self.summaryText() == text { retroBox("While you were away", summary, icon: "info32") }
                } catch {
                    if valid() { self.helperError("The summary failed.\n\(error.localizedDescription)", manual: manual) }
                }
            }
        }
    }

    /// Hold the contact while loading a key, generating text and submitting. Only acceptance consumes the six-hour window.
    func maybeAutoReply(_ c: Contact, _ m: Bridge.Incoming,
                        generate: @escaping (String, String, String, String, AIChat.Engine) async throws -> String = AIChat.awayReply,
                        submit: @escaping (String, String) -> Bridge.Submission = Bridge.sendOnce) {
        guard let address = c.bridge, c.isIM, !c.isGroup, Bridge.same(address, m.handle) else { return }
        let id = c.uin, since = statusSince, useAI = autoReplyAI, revision = aiRevision
        func valid() -> Bool {
            guard self.bridgeEnabled, self.isCurrentRecipient(c), self.statusSince == since, self.autoReplyAI == useAI,
                  !self.heldAutoReplies.contains(id), !useAI || (self.aiEnabled && self.aiRevision == revision) else { return false }
            return AutoReplyRule.allows(enabled: self.autoReplyOn, quiet: self.quiet, contactAllowed: self.contact(id)?.autoReply == true,
                                        imessage: m.imessage, group: m.group, msgDate: m.date, statusSince: since,
                                        lastReply: self.autoReplied[id], now: Date().timeIntervalSince1970)
        }
        guard valid(), pendingAutoReplies.insert(id).inserted else { return }

        func send(_ text: String) {
            guard valid() else { return }
            var body = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !body.isEmpty else { return }
            if !body.lowercased().contains("automatic reply") { body += " (automatic reply)" }
            // Persist an in-flight marker before handing off to Messages. A crash or timeout cannot trigger a blind retry.
            self.heldAutoReplies.insert(id)
            guard self.save() else {
                self.heldAutoReplies.remove(id)
                self.helperError("Automatic reply paused. Could not record the pending message.")
                return
            }
            switch submit(body, address) {
            case .accepted:
                self.heldAutoReplies.remove(id)
                self.autoReplied[id] = Date().timeIntervalSince1970
                self.log(id, "out", body)
            case .rejected(let reason):
                self.heldAutoReplies.remove(id)
                self.save()
                self.helperError("The automatic reply to \(c.name) was rejected.\n\(reason)")
            case .uncertain(let reason):
                self.helperError("Check Messages for \(c.name). Automatic replies to this contact are paused until you resume them in Preferences > Privacy.\n\(reason)")
            }
        }
        if !useAI {
            defer { pendingAutoReplies.remove(id) }
            send(awayTexts[status.rawValue] ?? autoReplyText)
            return
        }
        withEngine { engine in
            Task { @MainActor in
                defer { self.pendingAutoReplies.remove(id) }
                guard let engine, valid() else { return }
                do {
                    let text = try await generate(c.name, self.nick, m.text, self.status.menuLabel, engine)
                    send(text)
                } catch {
                    if valid() { self.helperError("Automatic reply paused for \(c.name).\n\(error.localizedDescription)") }
                }
            }
        }
    }
}
