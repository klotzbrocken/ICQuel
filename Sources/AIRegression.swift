#if DEBUG
import Foundation

/// All credentials, HTTP requests, model outputs and delivery acknowledgements are fixtures.
enum AIRegression {
    static func run() {
        guard Persist.testMode else { SelfTest.check(false, "AI tests need an isolated profile"); return }
        var finished = false
        Task { @MainActor in
            defer { Store.shared.save(); finished = true }
            var legacy = Saved()
            legacy.aiEnabled = true
            legacy.aiProvider = AIProvider.openai.rawValue
            legacy.aiDraftIMessage = true
            legacy.aiSummary = true
            legacy.autoReplyOn = true
            legacy.autoReplyAI = true
            guard Persist.write(legacy) else { SelfTest.check(false, "write isolated legacy profile"); return }
            let s = Store()
            SelfTest.check(!s.aiDraftIMessage && !s.aiSummary && !s.autoReplyOn && !s.autoReplyAI,
                           "legacy cloud grants require consent to the actual recipient")
            keys(s)
            await engine(s)
            await replies(s)
        }
        let deadline = Date().addingTimeInterval(10)
        while !finished && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
        SelfTest.check(finished, "AI integration fixtures completed")
    }

    private static func keys(_ s: Store) {
        var returns: [AIProvider: AIKeys.ReturnKey] = [:]
        var reads = 0, received = [String]()
        s.aiKeys = AIKeys { provider, finish in reads += 1; returns[provider] = finish }
        s.loadKeyAsync { received.append("1 " + $0) }
        s.loadKeyAsync { received.append("2 " + $0) }
        var cancelled = 0
        s.withEngine { if $0 == nil { cancelled += 1 } }
        s.aiSummary = true
        s.switchProvider(.anthropic)
        s.loadKeyAsync { received.append("3 " + $0) }
        SelfTest.check(reads == 2, "one key read per provider despite multiple callers")
        returns[.anthropic]?("anthropic-fixture")
        returns[.openai]?("openai-fixture")
        returns[.openai]?("duplicate")
        SelfTest.check(received == ["3 anthropic-fixture", "1 openai-fixture", "2 openai-fixture"],
                       "each waiter receives its own provider key exactly once")
        SelfTest.check(cancelled == 1 && s.apiKey == "anthropic-fixture" && !s.aiSummary,
                       "switch invalidates outstanding helper job and cloud permission")
        s.switchProvider(.openai)
        SelfTest.check(s.apiKey == "openai-fixture" && s.helperDestination.contains("OpenAI") && !s.helperDestination.contains("Anthropic"),
                       "provider gets its own cached key and consent copy")
        s.aiKeys = AIKeys { provider, finish in returns[provider] = finish }
        s.loadKeyAsync { received.append($0) }
        s.apiKey = "typed-fixture"
        returns[.openai]?("older-key")
        SelfTest.check(s.apiKey == "typed-fixture" && received.last == "typed-fixture" && received.count == 4,
                       "editing a key supersedes an outstanding read")
    }

    private actor Network {
        var seen = [URLRequest]()
        private var held: CheckedContinuation<Void, Never>?
        var waiting: Bool { held != nil }
        func release() { held?.resume(); held = nil }
        func post(_ request: URLRequest) async -> (Data, Int) {
            seen.append(request)
            if request.url?.host == "api.anthropic.com" {
                await withCheckedContinuation { held = $0 }
                return (Data(#"{"content":[{"text":"Claude result"}]}"#.utf8), 200)
            }
            return (Data(#"{"choices":[{"message":{"content":"GPT result"}}]}"#.utf8), 200)
        }
    }

    @MainActor private static func engine(_ s: Store) async {
        let c = Contact(name: "Anna", uin: "im", bridge: "anna@example.invalid")
        let wa = Contact(name: "Max", uin: "wa", bridge: "wa:other")
        let group = Contact(name: "Club", uin: "group", bridge: "group:example")
        s.contacts = [c, wa, group]
        s.bridgeEnabled = true
        s.unread = [c.uin: [Msg(dir: "in", text: "allowed", t: Date())],
                    wa.uin: [Msg(dir: "in", text: "whatsapp", t: Date())],
                    group.uin: [Msg(dir: "in", text: "hidden", t: Date())]]
        let prompt = s.summaryText()
        SelfTest.check(prompt.contains("allowed") && !prompt.contains("whatsapp") && !prompt.contains("hidden"),
                       "summary filters WhatsApp and hidden groups")
        s.aiDraftIMessage = true
        SelfTest.check(s.canDraft(c) && !s.canDraft(wa) && !s.canDraft(group), "draft permission covers only direct iMessage")
        s.bridgeEnabled = false
        SelfTest.check(s.summaryText().isEmpty && !s.canDraft(c), "disabled bridge blocks automatic helpers")
        s.bridgeEnabled = true
        s.setLocalHelpers(true)
        let network = Network()
        var local: AIChat.Engine?
        s.withEngine { local = $0 }
        guard let local, case .local = local else { SelfTest.check(false, "local route with saved API key"); return }
        for output in [nil, "   ", "answer"] as [String?] {
            let runtime = AIChat.Runtime(generate: { _, _ in output }, http: network.post)
            let result = try? await AIChat.complete(system: "sys", prompt: prompt, engine: local, maxTokens: 50, runtime: runtime)
            SelfTest.check(result == (output == "answer" ? "answer" : nil), "local output handled without fallback")
        }
        let throwing = AIChat.Runtime(generate: { _, _ in throw CancellationError() }, http: network.post)
        let failure = try? await AIChat.complete(system: "sys", prompt: prompt, engine: local, maxTokens: 50, runtime: throwing)
        let initialRequests = await network.seen
        SelfTest.check(failure == nil && initialRequests.isEmpty && !s.apiKey.isEmpty, "no HTTP on local errors, absence or empty text with saved key")
        s.setLocalHelpers(false)
        SelfTest.check(!s.aiDraftIMessage, "turning off local processing cannot migrate permission to the cloud")

        let a = AIChat.Cloud(provider: .anthropic, key: "key-A", model: "claude-a")
        let b = AIChat.Cloud(provider: .openai, key: "key-B", model: "gpt-b")
        let first = Task { try? await AIChat.complete(system: "sys", prompt: prompt, engine: .cloud(a), maxTokens: 50, runtime: throwing) }
        let deadline = Date().addingTimeInterval(1)
        while await !network.waiting && Date() < deadline { await Task.yield() }
        let second = try? await AIChat.complete(system: "sys", prompt: prompt, engine: .cloud(b), maxTokens: 50, runtime: throwing)
        await network.release()
        let result = await first.value
        SelfTest.check(result == "Claude result" && second == "GPT result", "reverse order replies use original response parsers")
        let requests = await network.seen
        SelfTest.check(requests.map(\.url?.host) == ["api.anthropic.com", "api.openai.com"]
                       && requests.first?.value(forHTTPHeaderField: "x-api-key") == "key-A"
                       && requests.first?.value(forHTTPHeaderField: "Authorization") == nil
                       && requests.last?.value(forHTTPHeaderField: "Authorization") == "Bearer key-B"
                       && requests.last?.value(forHTTPHeaderField: "x-api-key") == nil, "request destinations and keys stay paired")
        let bodies = requests.map { String(decoding: $0.httpBody ?? Data(), as: UTF8.self) }
        SelfTest.check(bodies.first?.contains("claude-a") == true && bodies.last?.contains("gpt-b") == true
                       && bodies.allSatisfy { $0.contains("allowed") && !$0.contains("whatsapp") && !$0.contains("hidden") },
                       "request bodies use captured models and contain only approved messages")
    }

    @MainActor private static func settle(_ s: Store) async {
        let deadline = Date().addingTimeInterval(1)
        while !s.pendingAutoReplies.isEmpty && Date() < deadline { await Task.yield() }
        SelfTest.check(s.pendingAutoReplies.isEmpty, "automatic reply job released")
    }

    @MainActor private static func replies(_ s: Store) async {
        let handle = "test@example.invalid", id = "test-auto"
        let c = Contact(name: "Test", uin: id, bridge: handle, autoReply: true)
        s.contacts = [c]
        s.autoReplyOn = true
        s.autoReplyAI = true
        s.status = .away
        s.statusSince = Date().addingTimeInterval(-30)
        var key: AIKeys.ReturnKey?
        s.aiKeys = AIKeys { _, completion in key = completion }
        let m = Bridge.Incoming(rowid: 42, handle: handle, text: "Hello", date: Date(), imessage: true, group: false)
        var attempts = 0
        var outcome = Bridge.Submission.accepted
        let submit: (String, String) -> Bridge.Submission = { text, address in
            SelfTest.check(address == handle && text == "Away (automatic reply)", "auto-reply target and automatic signature")
            SelfTest.check(s.autoReplied[id] == nil && s.heldAutoReplies.contains(id), "no cooldown before acceptance")
            attempts += 1
            return outcome
        }
        let generate: (String, String, String, String, AIChat.Engine) async throws -> String = { _, _, _, _, _ in "Away" }
        func request() { s.maybeAutoReply(c, m, generate: generate, submit: submit) }
        request()
        request()
        SelfTest.check(s.pendingAutoReplies == [id] && attempts == 0, "key lookup reserves exactly one contact")
        key?("fixture-key")
        await settle(s)
        request()
        SelfTest.check(attempts == 1 && s.autoReplied[id] != nil && s.history[id]?.count == 1 && s.heldAutoReplies.isEmpty,
                       "two incoming messages produce one accepted reply and cooldown")
        s.autoReplied[id] = nil
        for change in 0..<4 {
            s.maybeAutoReply(c, m, generate: { _, _, _, _, _ in
                await MainActor.run {
                    switch change {
                    case 0: s.contacts[0].autoReply = nil
                    case 1: s.bridgeEnabled = false
                    case 2: s.status = .online
                    default: s.contacts[0].bridge = "changed@example.invalid"
                    }
                }
                return "Away"
            }, submit: submit)
            await settle(s)
            SelfTest.check(attempts == 1 && s.autoReplied[id] == nil, "revocation during generation prevents handoff (\(change))")
            s.contacts = [c]; s.bridgeEnabled = true; s.status = .away; s.statusSince = Date().addingTimeInterval(-30)
        }
        s.contacts.append(Contact(name: "Other", uin: "duplicate", bridge: handle))
        request()
        SelfTest.check(s.pendingAutoReplies.isEmpty && attempts == 1, "ambiguous sender gets no automatic reply")
        s.contacts.removeLast()
        outcome = .rejected("denied")
        request()
        await settle(s)
        SelfTest.check(attempts == 2 && s.autoReplied[id] == nil && s.heldAutoReplies.isEmpty, "definitive rejection leaves next message eligible")
        outcome = .uncertain("timeout")
        request()
        await settle(s)
        request()
        let reopened = Store()
        SelfTest.check(attempts == 3 && s.autoReplied[id] == nil && reopened.heldAutoReplies.contains(id) && reopened.history[id]?.count == 1,
                       "uncertain outcome is held across relaunch, never logged as accepted or automatically retried")
    }
}
#endif
