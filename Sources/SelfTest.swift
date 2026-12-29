#if DEBUG
import AppKit
import SQLite3
import AVFoundation
import ImageIO
import UniformTypeIdentifiers

/// Debug builds only: `ICQ_SELFTEST=1 <app>/Contents/MacOS/ICQuel` (tools/test.sh) runs these checks against the real code, prints a summary and exits non-zero on any failure.
enum SelfTest {
    static var failures = 0, checks = 0
    static func check(_ ok: Bool, _ what: String, file: String = #fileID, line: Int = #line) {
        checks += 1
        if !ok { failures += 1; print("FAIL (\(file):\(line)): \(what)") }
    }
    static func run() {
        try! FileManager.default.createDirectory(at: Persist.dir, withIntermediateDirectories: true)
        bridge(); options(); autoReply(); ai(); giphy(); chatDB(); features(); whatsapp(); persistence(); messenger(); Delivery.selfTest()
        AIRegression.run(); BridgeRegression.run(); StorageRegression.run()
        XPGames.selfTest(); XPInk.selfTest()
        print("selftest: \(checks) checks, \(failures) failed")
        exit(failures == 0 ? 0 : 1)
    }

    static func messenger() {
        check(Assets.choices().contains { $0.id == "xp" }, "Messenger is a built-in theme")
        check(Status.allCases.allSatisfy { !($0.xpLabel.isEmpty) && Assets.resource("img", "xp_" + $0.xpIcon + ".png") != nil }, "all XP status icons are bundled")
        check(["xp_message", "xp_startup", "xp_nudge"].allSatisfy { Assets.resource("sounds", $0 + ".wav") != nil }, "all XP sounds are bundled")
        check(XP.pictures.allSatisfy { Assets.resource("img", "xp_" + $0.0 + ".png") != nil }, "all XP pictures are bundled")
        let s = Store.shared, old = (s.contacts, s.online, s.opts, s.hideDemo, s.status)
        defer { (s.contacts, s.online, s.opts, s.hideDemo, s.status) = old }
        s.contacts = [Contact(name: "Alpha", uin: "1"), Contact(name: "Beta", uin: "2"), Contact(name: "Cara", uin: "3", bridge: "im"), Contact(name: "Dan", uin: "4", bridge: "wa:j"), Contact(name: "Pixel", uin: "5", persona: "AI")]
        s.online = ["2"]; s.status = .online; s.opts = MainOpts(); s.hideDemo = false
        let groups = XPGroup.sections(s, query: "")
        check(groups.map(\.id) == ["Online", "iMessage", "WhatsApp", "AI Chatbots", "Offline"] && groups.last?.contacts.first?.uin == "1", "XP sections and offline status")
        check(XPGroup.sections(s, query: " BEt ").first?.contacts.first?.uin == "2", "XP search ignores case and whitespace")
        check(XPGroup.sections(s, query: "", byName: true).first?.contacts.map(\.uin) == ["1", "2", "3", "4", "5"], "XP alphabetical order")
        s.opts.showIMessage = false; s.opts.showOffline = false
        check(XPGroup.sections(s, query: "").map(\.id) == ["Online", "WhatsApp", "AI Chatbots"], "XP honours visibility options")
        s.hideDemo = true
        check(XPGroup.sections(s, query: "Beta").isEmpty, "search keeps demo contacts hidden")
        s.hideDemo = false
        let draft = Delivery.forContact("2")
        draft.text = "hello\nworld :-)"
        draft.send()
        check(s.history["2"]?.last?.text == "hello\nworld :-)" && draft.text.isEmpty, "XP demo send keeps line breaks and clears the composer")
        Delivery.discard("2"); s.history["2"] = nil
        s.status = .offline
        check(XPGroup.sections(s, query: "Beta").isEmpty, "offline status hides offline demo contacts")
    }

    static func bridge() {
        check(Bridge.same("+49 151 1234567", "0049 151 1234567"), "international prefixes match")
        check(Bridge.same("A@B.de", "a@b.de"), "e-mail match is case-insensitive")
        check(!Bridge.same("+49 151 1234567", "+49 151 7654321"), "different numbers differ")
        check(!Bridge.same("123", "123"), "too short numbers never match")
        // typedstream: "NSString" + 0x01 0x94 0x84 0x01 0x2B <len> <utf8>
        var d = Data("streamtyped".utf8) + Data("NSString".utf8) + Data([0x01, 0x94, 0x84, 0x01, 0x2B, 5]) + Data("Hallo".utf8)
        check(Bridge.decodeAttributedBody(d) == "Hallo", "attributedBody short string")
        let long = String(repeating: "x", count: 300)
        d = Data("NSString".utf8) + Data([0x01, 0x94, 0x84, 0x01, 0x2B, 0x81, 0x2C, 0x01]) + Data(long.utf8)
        check(Bridge.decodeAttributedBody(d) == long, "attributedBody long string (2-byte length)")
        check(Bridge.decodeAttributedBody(Data([1, 2, 3])) == nil, "garbage is rejected")
    }

    static func options() {
        var o = MainOpts(); o.showIMessage = false; o.mOffline = false
        let back = try? JSONDecoder().decode(MainOpts.self, from: JSONEncoder().encode(o))
        check(back == o, "MainOpts survives a JSON round trip")
        let old = try? JSONDecoder().decode(MainOpts.self, from: Data("{\"tabs\":false}".utf8))
        check(old?.tabs == false && old?.showOffline == true, "older stores keep new defaults")
    }

    static func ai() {
        let msgs = [["role": "user", "content": "hi"]]
        let a = try! AIChat.request(provider: .anthropic, key: "K", model: "sonnet 5.5", system: "SYS", msgs: msgs, maxTokens: 100)
        let ab = try! JSONSerialization.jsonObject(with: a.httpBody!) as! [String: Any]
        check(a.url?.host == "api.anthropic.com" && a.value(forHTTPHeaderField: "x-api-key") == "K", "anthropic request target and key header")
        check(ab["model"] as? String == "claude-sonnet-5-5" && ab["system"] as? String == "SYS" && ab["max_tokens"] as? Int == 100, "anthropic body")
        let o = try! AIChat.request(provider: .openai, key: "K", model: " gpt-5-mini ", system: "SYS", msgs: msgs, maxTokens: 100)
        let ob = try! JSONSerialization.jsonObject(with: o.httpBody!) as! [String: Any]
        check(o.url?.host == "api.openai.com" && o.value(forHTTPHeaderField: "Authorization") == "Bearer K", "openai request target and bearer header")
        check(ob["model"] as? String == "gpt-5-mini" && (ob["messages"] as? [[String: String]])?.first?["role"] == "system" && (ob["max_completion_tokens"] as? Int ?? 0) >= 800, "openai body: system message first, room for reasoning")
        func d(_ j: String) -> Data { Data(j.utf8) }
        check((try? AIChat.parse(provider: .anthropic, data: d(#"{"content":[{"type":"text","text":"Hello"}],"stop_reason":"end_turn"}"#), status: 200)) == "Hello", "anthropic reply parsed")
        check((try? AIChat.parse(provider: .openai, data: d(#"{"choices":[{"message":{"content":" Hi there "},"finish_reason":"stop"}]}"#), status: 200)) == "Hi there", "openai reply parsed")
        check((try? AIChat.parse(provider: .openai, data: d(#"{"choices":[{"message":{"content":"One. Two. Thr"},"finish_reason":"length"}]}"#), status: 200)) == "One. Two.", "cut-off reply trimmed to the last sentence")
        check((try? AIChat.parse(provider: .openai, data: d(#"{"choices":[{"message":{"content":""},"finish_reason":"length"}]}"#), status: 200)) == nil, "empty reasoning reply is an error")
        do { _ = try AIChat.parse(provider: .openai, data: d(#"{"error":{"message":"Incorrect API key"}}"#), status: 401); check(false, "401 must throw") }
        catch { check(error.localizedDescription.contains("Incorrect API key") && error.localizedDescription.contains("Privacy"), "401 shows provider message and hint") }
        let om = AIChat.parseModels(provider: .openai, data: d(#"{"data":[{"id":"gpt-5"},{"id":"gpt-5-mini"},{"id":"text-embedding-3-small"},{"id":"whisper-1"},{"id":"o3"},{"id":"gpt-4o-audio-preview"},{"id":"dall-e-3"}]}"#))
        check(om == ["o3", "gpt-5-mini", "gpt-5"], "openai model list keeps chat models only, sorted: \(om)")
        let am = AIChat.parseModels(provider: .anthropic, data: d(#"{"data":[{"id":"claude-sonnet-5-5"},{"id":"claude-haiku-5-5"}]}"#))
        check(am == ["claude-sonnet-5-5", "claude-haiku-5-5"], "anthropic model list")
        check(AIProvider.allCases.map(\.account).count == Set(AIProvider.allCases.map(\.account)).count, "each provider has its own Keychain item")
    }

    static func giphy() {
        let local = (try? DebugHooks.sampleGIFs()) ?? []
        check(local.count == 6 && local.allSatisfy { $0.thumb.isFileURL && $0.full.path.hasPrefix(Persist.dir.path + "/") },
              "GIF previews use six local sample files")
        let ok = Data(#"{"data":[{"id":"abc","images":{"fixed_width_small":{"url":"https://m.giphy.com/t.gif"},"downsized":{"url":"https://m.giphy.com/d.gif"}}},{"id":"bad","images":{}}],"meta":{"status":200}}"#.utf8)
        let hits = try? Attach.parseHits(ok)
        check(hits?.count == 1 && hits?.first?.id == "abc" && hits?.first?.full.lastPathComponent == "d.gif", "giphy hits parsed, incomplete entries skipped")
        do { _ = try Attach.parseHits(Data(#"{"data":[],"meta":{"status":429,"msg":"Too Many Requests"}}"#.utf8)); check(false, "429 must throw") }
        catch { check(error.localizedDescription.contains("Too Many Requests"), "giphy API error text is passed on") }
    }

    /// A small fixture with the tables of Messages' chat.db: attachments, group chats, receipts.
    static func chatDB() {
        let path = Persist.dir.appendingPathComponent("selftest-chat.db").path
        var db: OpaquePointer?
        guard sqlite3_open(path, &db) == SQLITE_OK else { check(false, "fixture db opens"); return }
        let sql = """
        CREATE TABLE handle (ROWID INTEGER PRIMARY KEY, id TEXT);
        CREATE TABLE chat (ROWID INTEGER PRIMARY KEY, guid TEXT, display_name TEXT, chat_identifier TEXT, style INTEGER);
        CREATE TABLE message (ROWID INTEGER PRIMARY KEY, text TEXT, attributedBody BLOB, date INTEGER, handle_id INTEGER, service TEXT, cache_roomnames TEXT, is_from_me INTEGER,
            associated_message_type INTEGER, is_read INTEGER, is_delivered INTEGER, date_delivered INTEGER, date_read INTEGER);
        CREATE TABLE chat_message_join (chat_id INTEGER, message_id INTEGER);
        CREATE TABLE chat_handle_join (chat_id INTEGER, handle_id INTEGER);
        CREATE TABLE attachment (ROWID INTEGER PRIMARY KEY, filename TEXT);
        CREATE TABLE message_attachment_join (message_id INTEGER, attachment_id INTEGER);
        INSERT INTO handle VALUES (1, '+491511234567'), (2, '+491517654321');
        INSERT INTO chat VALUES (1, 'iMessage;-;+491511234567', NULL, '+491511234567', 45), (2, 'iMessage;+;chat999', 'Team', 'chat999', 43), (3, 'iMessage;+;chat888', NULL, 'chat888', 43);
        INSERT INTO chat_handle_join VALUES (3, 1), (3, 2);
        INSERT INTO message VALUES (1, 'hi', NULL, 1000000000, 1, 'iMessage', NULL, 0, 0, 0, 0, 0, 0);
        INSERT INTO message VALUES (2, NULL, NULL, 2000000000, 1, 'iMessage', NULL, 0, 0, 0, 0, 0, 0);
        INSERT INTO message VALUES (3, 'yo', NULL, 3000000000, 2, 'iMessage', 'chat999', 0, 0, 0, 0, 0, 0);
        INSERT INTO message VALUES (4, 'on my way', NULL, 4000000000, 1, 'iMessage', NULL, 1, 0, 1, 1, 4100000000, 4200000000);
        INSERT INTO message VALUES (5, 'later', NULL, 5000000000, 1, 'iMessage', NULL, 1, 0, 1, 1, 5100000000, 0);
        INSERT INTO message VALUES (6, 'anyone?', NULL, 6000000000, 1, 'iMessage', 'chat888', 0, 0, 0, 0, 0, 0);
        INSERT INTO chat_message_join VALUES (1, 1), (1, 2), (2, 3), (1, 4), (1, 5), (3, 6);
        INSERT INTO attachment VALUES (1, '~/Pictures/selftest.png');
        INSERT INTO message_attachment_join VALUES (2, 1);
        """
        check(sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK, "fixture db created")
        sqlite3_close(db)
        Bridge.dbOverride = path; defer { Bridge.dbOverride = nil; try? FileManager.default.removeItem(atPath: path) }

        check(Bridge.checkAccess() == .ok, "fixture db is readable")
        let inc = Bridge.incoming(after: 0, policy: .init(contacts: [
            Contact(name: "Team", uin: "g1", bridge: "group:iMessage;+;chat999"),
            Contact(name: "Others", uin: "g2", bridge: "group:iMessage;+;chat888")
        ], autoAdd: true, groups: true))?.messages ?? []
        check(inc.map(\.rowid) == [1, 2, 3, 6], "incoming skips my own messages: \(inc.map(\.rowid))")
        check(inc.first(where: { $0.rowid == 2 })?.text == "" && inc.first(where: { $0.rowid == 2 })?.files == [NSHomeDirectory() + "/Pictures/selftest.png"], "attachment-only message: no placeholder text, path expanded")
        let g = inc.first(where: { $0.rowid == 3 })
        check(g?.group == true && g?.chatGuid == "iMessage;+;chat999", "group message carries its chat guid")
        check(inc.first(where: { $0.rowid == 1 })?.group == false && inc.first(where: { $0.rowid == 1 })?.chatGuid == "iMessage;-;+491511234567", "1:1 message is not a group")

        let rec = Bridge.recent(handle: "+49 151 1234567", limit: 10)
        check(rec.map(\.text) == ["hi", "", "on my way", "later"], "recent 1:1 history excludes groups: \(rec.map(\.text))")
        check(rec[1].files.count == 1 && rec[2].fromMe, "recent keeps attachments and direction")

        let groups = Bridge.groups(limit: 5)
        check(groups.map(\.name) == ["+491511234567, +491517654321", "Team"], "groups newest first, unnamed group named after participants: \(groups.map(\.name))")
        let rg = Bridge.recentGroup(guid: "iMessage;+;chat999", limit: 5)
        check(rg.count == 1 && rg[0].text == "yo" && rg[0].from == "+491517654321" && !rg[0].fromMe, "group history with sender")

        let r = Bridge.receipt(handle: "+491511234567", sourceID: "im:5")
        check(r?.state == 1, "newest message delivered but not read -> state 1: \(String(describing: r))")
        check(Store.receiptText(2, Date(timeIntervalSinceReferenceDate: 4)).hasPrefix("✓✓ Read") && Store.receiptText(1, Date()) == "✓ Delivered", "receipt wording")

        check(Bridge.script(text: "a\"b", handle: "group:iMessage;+;chat999", participant: true).contains("chat id \"iMessage;+;chat999\""), "group messages are sent to the chat id")
        check(!Bridge.script(text: "x", handle: "+4915", participant: true).contains("chat id"), "1:1 messages are sent to the buddy")
    }

    static func features() {
        let a = Contact(name: "Anna", uin: "1", notes: "met at the LAN party"), b = Contact(name: "Team", uin: "2", bridge: "group:iMessage;+;chat1"), c = Contact(name: "Ben", uin: "3", bridge: "+491511234567")
        let now = Date()
        let h: [String: [Msg]] = ["1": [Msg(dir: "in", text: "Pizza tonight?", t: now.addingTimeInterval(-60)), Msg(dir: "out", text: "yes, pizza!", t: now)],
                                  "3": [Msg(dir: "in", text: "see you", t: now.addingTimeInterval(-3600))]]
        check(Finder.search("a", contacts: [a, b, c], history: h).isEmpty, "one character does not search")
        let hits = Finder.search("PIZZA", contacts: [a, b, c], history: h)
        check(hits.map(\.uin) == ["1", "1"] && hits[0].detail.hasPrefix("Me:"), "message search is case-insensitive, newest first: \(hits.map(\.detail))")
        check(Finder.search("lan party", contacts: [a, b, c], history: h).first?.title == "Anna", "contact notes are searchable")
        check(Finder.search("491511", contacts: [a, b, c], history: h).first?.uin == "3", "search by phone number")
        check(Finder.search("chat1", contacts: [a, b, c], history: h).isEmpty, "group chat ids are not searchable")
        check(Finder.active(contacts: [a, b, c], history: h).map { $0.0.uin } == ["1", "3"], "active list: newest chat first, chats without messages left out")
        check(b.isGroup && b.callTarget == nil && b.mailAddr == nil && !c.isGroup && c.callTarget == "+491511234567", "groups have no FaceTime/mail target")
        check((try? JSONDecoder().decode(Contact.self, from: JSONEncoder().encode(a)))?.notes == "met at the LAN party", "contact notes survive saving")
        check(ICQ.randoms.count >= 6 && Set(ICQ.randoms.map(\.0)).count == ICQ.randoms.count && ICQ.randoms.allSatisfy { Presets.get($0.1) != nil }, "random chat personas are unique and use real presets")
        let w = Contact(name: "Zoe", uin: "4", bridge: "wa:1@s.whatsapp.net"), bot = Contact(name: "Pixel", uin: "5", persona: "x"), ic = Contact(name: "Anna", uin: "6")
        let secs = Archive.sections([w, bot, ic, c, b])
        check(secs.map(\.title) == ["iMessage", "WhatsApp", "AI chatbots", "ICQ"] && secs[0].contacts.map(\.name) == ["Ben", "Team"] && secs[3].contacts.map(\.name) == ["Anna"], "archive is grouped by service: \(secs.map(\.title))")
        check(Archive.sections([ic]).map(\.title) == ["ICQ"], "empty services are left out")
        let st = Store.shared
        check(st.awayText(.away) == Store.defaultAway["away"], "default away message")
        st.awayTexts["away"] = "Back at 5"; check(st.awayText(.away) == "Back at 5", "own away message wins"); st.awayTexts["away"] = nil
        st.sounds = true; st.showGroups = false
        check(st.groupText("+4915", "hi", mine: true) == "hi" && st.groupText("+4915", "hi", mine: false) == "+4915: hi" && st.groupText("+4915", "", mine: false) == "", "group text gets a sender prefix")
    }

    static func whatsapp() {
        // protocol lines as the helper prints them
        if case .qr(let q)? = WAProtocol.parse(#"{"type":"qr","data":"2@abc"}"#) { check(q == "2@abc", "qr event") } else { check(false, "qr event parsed") }
        if case .message(let m)? = WAProtocol.parse(#"{"type":"message","id":"A1","jid":"49151@s.whatsapp.net","from":"49151@s.whatsapp.net","name":"Anna","text":"hi","group":false,"ts":1700000000,"fromMe":false,"files":["/tmp/x.jpg"]}"#) {
            check(m.text == "hi" && m.name == "Anna" && m.files == ["/tmp/x.jpg"] && !m.fromMe && m.date.timeIntervalSince1970 == 1700000000, "message event")
        } else { check(false, "message event parsed") }
        if case .chats(let c)? = WAProtocol.parse(#"{"type":"chats","chats":[{"jid":"1@g.us","name":"Team","group":true,"last":"yo","ts":5},{"name":"no jid"}]}"#) { check(c.count == 1 && c[0].group && c[0].name == "Team", "chats event skips entries without jid") } else { check(false, "chats event parsed") }
        if case .closed(let r, let lo)? = WAProtocol.parse(#"{"type":"closed","reason":"logged out","loggedOut":true}"#) { check(lo && r == "logged out", "closed event") } else { check(false, "closed event parsed") }
        check(WAProtocol.parse("garbage") == nil && WAProtocol.parse(#"{"type":"nope"}"#) == nil && WAProtocol.parse(#"{"type":"message"}"#) == nil, "broken lines are ignored")
        check(WAProtocol.number("49151234@s.whatsapp.net") == "+49151234" && WAProtocol.number("49151234:12@s.whatsapp.net") == "+49151234" && WAProtocol.number("x@g.us") == "x@g.us", "jid to number")
        check(String(decoding: WAProtocol.command(["cmd": "send"]), as: UTF8.self) == "{\"cmd\":\"send\"}\n", "commands are one JSON line")

        // contacts and incoming messages
        let st = Store.shared
        let one = Contact(name: "Anna", uin: "wa1", bridge: "wa:49151234@s.whatsapp.net"), grp = Contact(name: "Crew", uin: "wa2", bridge: "wa:123@g.us")
        st.contacts += [one, grp]; st.waEnabled = true; st.status = .online
        check(one.isWA && one.isLive && !one.isIM && !one.isGroup && grp.isGroup && grp.isWA && one.callTarget == "+49151234" && one.mailAddr == nil && grp.callTarget == nil, "WhatsApp contact kinds")
        func msg(_ jid: String, _ text: String, group: Bool = false, name: String = "", fromMe: Bool = false) -> WAMessage { WAMessage(id: UUID().uuidString, jid: jid, from: "49157@s.whatsapp.net", name: name, text: text, group: group, date: Date(), fromMe: fromMe, files: []) }
        st.waIncoming(msg("49151234@s.whatsapp.net", "hello"))
        check(st.history["wa1"]?.last?.text == "hello" && st.history["wa1"]?.last?.dir == "in" && st.unread["wa1"]?.count == 1, "WhatsApp message lands in its chat")
        st.waIncoming(msg("123@g.us", "party?", group: true, name: "Bob"))
        check(st.history["wa2"]?.last?.text == "Bob: party?", "group message gets the sender name")
        var lid = msg("49151234@s.whatsapp.net", "via lid"); lid.alt = "98765@lid"
        let lidContact = Contact(name: "Lid", uin: "wa3", bridge: "wa:98765@lid"); st.contacts.append(lidContact)
        st.waIncoming(lid)
        check(st.history["wa3"]?.last?.text != "via lid" && st.history["wa1"]?.last?.text != "via lid", "ambiguous WhatsApp aliases are not routed to either chat")
        if case .message(let lm)? = WAProtocol.parse(#"{"type":"message","id":"L1","jid":"49151234@s.whatsapp.net","alt":"98765@lid","from":"x","text":"t","ts":1}"#) { check(lm.alt == "98765@lid", "alt form is parsed") } else { check(false, "lid message parsed") }
        st.contacts.removeAll { $0.uin == "wa3" }; st.history["wa3"] = nil; st.unread["wa3"] = nil
        st.waIncoming(msg("999@s.whatsapp.net", "stranger"))
        check(WABridge.shared.ignored.contains("999") || WABridge.shared.ignored.contains("+999"), "dropped chat is reported in the status: \(WABridge.shared.ignored)")
        check(st.history.values.allSatisfy { $0.allSatisfy { $0.text != "stranger" } }, "chats that were not imported are ignored")
        let echo = msg("49151234@s.whatsapp.net", "on my way", fromMe: true)
        st.log("wa1", "out", "on my way", sourceID: "wa:" + echo.id)
        let n = st.history["wa1"]!.count
        st.waIncoming(echo)
        check(st.history["wa1"]!.count == n, "echo of my own send is not logged twice")
        st.waIncoming(msg("49151234@s.whatsapp.net", "on my way", fromMe: true))
        check(st.history["wa1"]!.count == n + 1, "same WhatsApp text with a new message ID is kept")
        st.waIncoming(msg("49151234@s.whatsapp.net", "typed on my phone", fromMe: true))
        check(st.history["wa1"]?.last?.text == "typed on my phone" && st.history["wa1"]?.last?.dir == "out", "message written on another device goes to the history")
        st.waAutoAdd = true; st.waIncoming(msg("4915999@s.whatsapp.net", "new here", name: "Zoe"))
        check(st.contacts.contains { $0.bridge == "wa:4915999@s.whatsapp.net" && $0.name == "Zoe" } && st.history[st.contacts.first { $0.bridge == "wa:4915999@s.whatsapp.net" }!.uin]?.last?.text == "new here", "auto-add: unknown 1:1 sender becomes a contact")
        st.waIncoming(msg("777@g.us", "group spam", group: true)); check(!st.contacts.contains { $0.bridge == "wa:777@g.us" }, "auto-add never adds groups")
        st.waAutoAdd = false; st.contacts.removeAll { $0.bridge == "wa:4915999@s.whatsapp.net" }
        st.waEnabled = false; st.waIncoming(msg("49151234@s.whatsapp.net", "while off")); check(st.history["wa1"]?.last?.text != "while off", "nothing arrives while WhatsApp is off")
        st.contacts.removeAll { $0.uin == "wa1" || $0.uin == "wa2" }; st.history["wa1"] = nil; st.history["wa2"] = nil; st.unread["wa1"] = nil; st.unread["wa2"] = nil

        // the real helper in --selftest mode (needs Node: ICQ_WA_NODE or a Node on this Mac)
        let nodePath = ProcessInfo.processInfo.environment["ICQ_WA_NODE"] ?? ["/opt/homebrew/bin/node", "/usr/local/bin/node"].first { FileManager.default.isExecutableFile(atPath: $0) }
        if let nodePath, WABridge.scriptURL != nil {
            setenv("ICQ_WA_NODE", nodePath, 1)
            let b = WABridge.shared; b.extraArgs = ["--selftest"]; b.start()
            let end = Date().addingTimeInterval(10)
            while Date() < end, !b.events.contains(where: { if case .closed = $0 { return true }; return false }) { RunLoop.main.run(until: Date().addingTimeInterval(0.1)) }
            func has(_ f: (WAEvent) -> Bool) -> Bool { b.events.contains(where: f) }
            check(has { if case .qr = $0 { return true }; return false } && has { if case .ready = $0 { return true }; return false }, "helper selftest: qr and ready")
            check(b.events.filter { if case .message = $0 { return true }; return false }.count == 2, "helper selftest: two messages")
            check(has { if case .message(let m) = $0 { return !m.files.isEmpty }; return false }, "helper selftest: message with a file")
            check(has { if case .closed(let reason, _) = $0 { return reason == "selftest done" }; return false },
                  "WhatsApp helper admits exactly one media download")
            check(has { if case .sent(_, true, _, let id) = $0 { return id.hasPrefix("test-") }; return false },
                  "helper confirms simulated message ID")
            b.stop(); b.extraArgs = []; b.events = []
        } else { print("note: WhatsApp helper run skipped (no Node found or helper not bundled)") }

        // Node.js download (network, about 45 MB): only with ICQ_SELFTEST_NET=1
        if ProcessInfo.processInfo.environment["ICQ_SELFTEST_NET"] != nil {
            unsetenv("ICQ_WA_NODE")
            var done = false, failure = ""
            Task { do { try await WABridge.fetchNode() } catch { failure = "\(error)" }; done = true }
            let end = Date().addingTimeInterval(240); while !done, Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.2)) }
            check(done && failure.isEmpty && WABridge.nodeInstalled, "Node.js download, checksum and unpacking: \(failure)")
            if WABridge.nodeInstalled {
                let p = Process(); p.executableURL = WABridge.nodeURL; p.arguments = ["--version"]; let o = Pipe(); p.standardOutput = o; try? p.run(); p.waitUntilExit()
                check(String(decoding: o.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).hasPrefix("v22."), "downloaded Node.js runs and is v22")
            }
        }
        // GIF -> MP4
        let gif = Persist.dir.appendingPathComponent("selftest.gif"), mp4 = Persist.dir.appendingPathComponent("selftest.mp4")
        if let dest = CGImageDestinationCreateWithURL(gif as CFURL, UTType.gif.identifier as CFString, 3, nil) {
            CGImageDestinationSetProperties(dest, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
            for c in [NSColor.red, .green, .blue] {
                let ctx = CGContext(data: nil, width: 40, height: 30, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
                ctx.setFillColor(c.cgColor); ctx.fill(CGRect(x: 0, y: 0, width: 40, height: 30))
                CGImageDestinationAddImage(dest, ctx.makeImage()!, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 0.2]] as CFDictionary)
            }
            check(CGImageDestinationFinalize(dest), "test GIF written")
            do {
                try GifConverter.mp4(from: gif, to: mp4)
                var duration: Double?
                Task { @MainActor in duration = (try? await AVURLAsset(url: mp4).load(.duration).seconds) ?? 0 }
                let deadline = Date().addingTimeInterval(5)
                while duration == nil && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
                check((0.4..<1.0).contains(duration ?? 0), "GIF converted to a video of the right length")
            }
            catch { check(false, "GIF conversion: \(error)") }
        }
    }

    /// Everything new that has to survive a restart, and old stores that must still load.
    static func persistence() {
        let st = Store.shared
        let c = Contact(name: "Persist", uin: "pp1", bridge: "wa:1@s.whatsapp.net", notes: "n")
        st.contacts.append(c); st.history["pp1"] = [Msg(dir: "in", text: "", t: Date(), files: ["/tmp/a.png"])]
        st.awayTexts["dnd"] = "Back later"; st.showGroups = true; st.showReceipts = false; st.waEnabled = true; st.waAutoAdd = true; st.aiModels["openai"] = "gpt-x"
        st.save()
        guard let d = Persist.load(), let saved = try? JSONDecoder().decode(Saved.self, from: d) else { check(false, "saved store decodes"); return }
        check(saved.contacts.contains { $0.uin == "pp1" && $0.notes == "n" && $0.bridge == "wa:1@s.whatsapp.net" }, "contact with notes and WhatsApp address saved")
        check(saved.history["pp1"]?.first?.files == ["/tmp/a.png"], "attachments saved in the history")
        check(saved.awayTexts?["dnd"] == "Back later" && saved.showGroups == true && saved.showReceipts == false && saved.waEnabled == true && saved.waAutoAdd == true && saved.aiModels?["openai"] == "gpt-x" && saved.aiProvider != nil, "new settings saved")
        st.contacts.removeAll { $0.uin == "pp1" }; st.history["pp1"] = nil; st.awayTexts["dnd"] = nil; st.showGroups = false; st.showReceipts = true; st.waEnabled = false; st.waAutoAdd = false; st.aiModels["openai"] = nil
        // a store written by 1.0 (none of the new fields) still loads with sane defaults
        let old = #"{"uin":"123","nick":"Old","status":"online","sounds":true,"contacts":[{"name":"A","uin":"1"}],"freqEnabled":true,"freqMode":"hour","minutes":15,"demoFirst":true,"aiEnabled":false,"history":{"1":[{"dir":"in","text":"hi","t":1000}]}}"#
        let o = try? JSONDecoder().decode(Saved.self, from: Data(old.utf8))
        check(o?.contacts.first?.notes == nil && o?.awayTexts == nil && o?.waEnabled == nil && o?.history["1"]?.first?.files == nil, "a 1.0 store loads")
        check(Persist.testMode && Bridge.dbPath.hasPrefix(Persist.dir.path + "/"), "tests use an isolated Messages database")
    }

    static func autoReply() {
        let now = 1_000_000.0, since = Date(timeIntervalSince1970: now - 600), after = Date(timeIntervalSince1970: now - 60)
        func ok(enabled: Bool = true, quiet: Bool = true, allowed: Bool = true, im: Bool = true, group: Bool = false, date: Date? = nil, last: Double? = nil) -> Bool {
            AutoReplyRule.allows(enabled: enabled, quiet: quiet, contactAllowed: allowed, imessage: im, group: group, msgDate: date ?? after, statusSince: since, lastReply: last, now: now)
        }
        check(ok(), "all guards satisfied sends")
        check(!ok(enabled: false), "off by default")
        check(!ok(quiet: false), "only while Away/N/A/Occupied/DND")
        check(!ok(allowed: false), "only contacts marked Allow auto-reply")
        check(!ok(im: false), "no SMS")
        check(!ok(group: true), "no group chats")
        check(!ok(date: since.addingTimeInterval(-5)), "no messages from before the status was set")
        check(!ok(last: now - 3600), "once per 6 hours")
        check(ok(last: now - 7 * 3600), "again after 6 hours")
    }
}
#endif
