#if DEBUG
import Foundation
import SQLite3

/// No personal chat.db, account, address book, network request or live send.
enum BridgeRegression {
    private static let number = "+491511234567"
    private static let stranger = "+441511234567"
    private static let direct = Contact(name: "Known", uin: "im-a", bridge: number)
    private static let group = Contact(name: "Team", uin: "im-g", bridge: "group:iMessage;+;room")

    static func run() {
        guard Persist.testMode else { SelfTest.check(false, "isolated bridge tests only"); return }
        let s = Store()
        s.contacts = []; s.history = [:]; s.unread = [:]; s.status = .online
        s.bridgeEnabled = true; s.waEnabled = true; s.aiEnabled = false; s.autoReplyOn = false
        s.bridgeLast = 0; s.showGroups = false; s.bridgeAutoAdd = false; s.waAutoAdd = false
        identifiers(s)
        messageDatabase(s)
        whatsapp(s)
    }

    private static func identifiers(_ s: Store) {
        SelfTest.check(!Bridge.same(number, stranger) && !Bridge.same(number, "1511234567"), "country and suffix collisions never match")
        SelfTest.check(!Bridge.same(number, "01511234567"), "local numbers do not guess a country")
        SelfTest.check(Bridge.same("0049 (151) 123-4567", number), "full international numbers normalize")
        let first = s.add("First", uin: "11111111")
        SelfTest.check(first?.displayNumber == "11111111" && first?.uin != "11111111", "visible number is not the history key")
        SelfTest.check(s.add("Second", uin: " 11111111 ") == nil, "duplicate displayed number rejected")
        guard let first else { return }
        s.log(first.uin, "in", "private")
        s.remove(first.uin)
        let replacement = s.add("Replacement", uin: "11111111")
        SelfTest.check(replacement.map { s.history[$0.uin] == nil && $0.uin != first.uin } == true, "reusing a deleted number never reuses history")
        s.contacts = [direct]
        SelfTest.check(s.addBridgeContact("Copy", handle: "00491511234567") == nil, "normalized duplicate address rejected")
        SelfTest.check(s.addBridgeContact("Fake group", handle: "group:iMessage;+;room") == nil, "manual address cannot forge group access")
        s.contacts.append(Contact(name: "Conflict", uin: "x", bridge: "00491511234567"))
        SelfTest.check(!s.isCurrentRecipient(direct), "ambiguous addresses block automatic and manual sends")
        s.contacts = [direct, Contact(name: "Conflict", uin: direct.uin)]
        SelfTest.check(!s.isCurrentRecipient(direct) && s.contact(direct.uin) == nil, "ambiguous legacy keys do not select a recipient")
        s.contacts[0].autoReply = true
        s.log(direct.uin, "in", "shared")
        s.remove(direct.uin)
        SelfTest.check(s.contacts.count == 2, "ambiguous delete cannot remove both contacts")
        s.resolveSharedNumber(direct.uin, keeping: 1)
        SelfTest.check(s.contacts[0].autoReply == nil && s.history[s.contacts[0].uin] == nil &&
                       s.history[s.contacts[1].uin]?.last?.text == "shared", "only the confirmed owner keeps the shared history")
        s.contacts = []; s.history = [:]
    }

    private static func messageDatabase(_ s: Store) {
        let path = Persist.dir.appendingPathComponent("routing-\(UUID().uuidString).db")
        var db: OpaquePointer?
        guard sqlite3_open(path.path, &db) == SQLITE_OK else { SelfTest.check(false, "open routing fixture"); return }
        defer {
            sqlite3_close(db)
            Bridge.dbOverride = nil; Bridge.contentRead = nil; Bridge.attachmentsRead = nil
            try? FileManager.default.removeItem(at: path)
        }
        let sql = """
        CREATE TABLE handle (id TEXT);
        CREATE TABLE chat (guid TEXT, style INTEGER, display_name TEXT);
        CREATE TABLE message (guid TEXT, handle_id INTEGER, service TEXT, text TEXT, date INTEGER, is_from_me INTEGER,
            attributedBody BLOB, cache_roomnames TEXT, associated_message_type INTEGER, is_delivered INTEGER, date_delivered INTEGER, date_read INTEGER);
        CREATE TABLE chat_message_join (chat_id INTEGER, message_id INTEGER);
        CREATE TABLE attachment (filename TEXT);
        CREATE TABLE message_attachment_join (message_id INTEGER, attachment_id INTEGER);
        INSERT INTO handle VALUES ('\(number)'), ('\(stranger)');
        INSERT INTO chat VALUES ('iMessage;-;\(number)', 45, NULL), ('iMessage;+;room', 43, 'Team');
        INSERT INTO message (guid,handle_id,service,text,date,is_from_me) VALUES
          ('accepted',1,'iMessage','ok',1000000000,0), ('unknown',2,'iMessage','hidden',2000000000,0),
          ('hidden-group',1,'iMessage','room',3000000000,0), ('wrong-service',1,'SMS','sms',4000000000,0),
          ('sent',1,'iMessage','mine',5000000000,1);
        UPDATE message SET is_delivered = 1 WHERE guid = 'sent';
        INSERT INTO chat_message_join VALUES (1,1),(2,3),(1,5);
        INSERT INTO attachment VALUES ('/sample/allowed.jpg'),('/sample/private.jpg');
        INSERT INTO message_attachment_join VALUES (1,1),(2,2),(3,2),(4,2);
        """
        guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else { SelfTest.check(false, "create routing fixture"); return }
        Bridge.dbOverride = path.path
        var texts = [Int64](), files = [Int64]()
        Bridge.contentRead = { texts.append($0) }
        Bridge.attachmentsRead = { files.append($0) }
        s.contacts = [direct, group]
        _ = Bridge.conversations(limit: 15); _ = Bridge.groups(limit: 10)
        SelfTest.check(texts.isEmpty && files.isEmpty, "manual preview reads no bodies or file paths")
        guard let filtered = Bridge.incoming(after: 0, policy: s.inboxPolicy) else { SelfTest.check(false, "read filtered fixture"); return }
        SelfTest.check(filtered.cursor == 4 && filtered.messages.map(\.sourceID) == ["im:accepted"], "filtered rows advance cursor, SMS and groups stay out")
        SelfTest.check(texts == [1] && files == [1] && filtered.messages.first?.files == ["/sample/allowed.jpg"], "exactly one authorized content and attachment lookup")
        let recent = Bridge.recent(handle: number, limit: 5)
        SelfTest.check(recent.map(\.sourceID) == ["im:accepted","im:sent"] && texts == [1,5,1], "history filters before reading content")
        SelfTest.check(Bridge.receipt(handle: number, sourceID: "im:sent")?.state == 1, "receipt for exact source and recipient")
        SelfTest.check(Bridge.receipt(handle: number, sourceID: "im:missing") == nil && Bridge.receipt(handle: stranger, sourceID: "im:sent") == nil, "no receipt fallback to another message")
        s.showGroups = true
        let admitted = Bridge.incoming(after: 0, policy: s.inboxPolicy)
        SelfTest.check(admitted?.messages.map(\.sourceID) == ["im:accepted","im:hidden-group"], "authorized group recognized by metadata without cache_roomnames")
        s.contacts.append(Contact(name: "Duplicate", uin: "other", bridge: number))
        s.bridgeAutoAdd = true
        SelfTest.check(Bridge.incoming(after: 0, policy: s.inboxPolicy)?.messages.map(\.rowid) == [2,3], "automatic adding never bypasses ambiguity")
        s.contacts = []
        guard let first = Bridge.incoming(after: 0, policy: s.inboxPolicy) else { SelfTest.check(false, "first-contact batch"); return }
        SelfTest.check(first.messages.map(\.rowid) == [1,2], "automatic adding admits first direct chat only, never groups or SMS")
        var writes = 0
        let failed = s.commitInbox(first) { candidate in
            writes += 1
            SelfTest.check(candidate.history.count == 2 && candidate.bridgeLast == 4, "cursor and full batch use one pending save")
            return false
        }
        SelfTest.check(!failed && writes == 1 && s.bridgeLast == 0 && s.history.isEmpty && s.contacts.isEmpty && s.unread.isEmpty, "failed batch has no partial effects")
        SelfTest.check(s.commitInbox(first) && s.bridgeLast == 4 && s.contacts.count == 2, "retry creates the first contacts and advances once")
        SelfTest.check(!s.commitInbox(first) && s.unread.values.flatMap { $0 }.count == 2, "a replay never delivers twice")
        guard let contact = s.contacts.first(where: { $0.bridge == number }) else { SelfTest.check(false, "automatic contact present"); return }
        let uid = contact.uin
        s.log(uid, "in", "new", Date(timeIntervalSinceReferenceDate: 6), sourceID: "im:new")
        s.mergeRecent(recent, for: contact)
        s.mergeRecent(recent, for: contact)
        let reloaded = Persist.load().flatMap { try? JSONDecoder().decode(Saved.self, from: $0) }
        SelfTest.check(reloaded?.bridgeLast == 4 && reloaded?.history[uid]?.compactMap(\.sourceID) == ["im:accepted","im:sent","im:new"], "repeated late import merges live messages once and survives reload")
        s.remove(uid)
        s.mergeRecent(recent, for: contact)
        SelfTest.check(s.history[uid]?.count == 3, "late import cannot modify a deleted contact")
        sqlite3_exec(db, "DROP TABLE attachment", nil, nil, nil)
        SelfTest.check(Bridge.incoming(after: 0, policy: s.inboxPolicy) == nil, "attachment query error cannot skip a page")
    }

    private static func whatsapp(_ s: Store) {
        let contact = Contact(name: "WA", uin: "wa", bridge: "wa:98765@lid")
        s.contacts = [contact]
        var message = WAMessage(id: "media", jid: "12345@s.whatsapp.net", from: "", name: "Test", text: "",
                                group: false, date: Date(), fromMe: false, files: ["/sample/allowed.jpg"])
        SelfTest.check(s.waAdmission(message) == nil, "unknown sender denied before any media request")
        message.alt = "98765:5@lid"
        SelfTest.check(s.waAdmission(message) == .existing("wa"), "alternate device-qualified LID authorizes an imported chat")
        s.waIncoming(message); s.waIncoming(message)
        SelfTest.check(s.history["wa"]?.count == 1 && s.history["wa"]?.first?.files == message.files && s.waAdmission(message) == nil, "media deduplicated by message ID before another download")
        s.contacts.append(Contact(name: "Duplicate", uin: "wa2", bridge: "wa:" + message.jid))
        message.id = "conflict"; s.waAutoAdd = true
        SelfTest.check(s.waAdmission(message) == nil, "conflicting PN and LID block delivery even when auto-add is on")
        let helper = WABridge()
        helper.handle(.message(message))
        SelfTest.check(helper.events.isEmpty, "regular helper events are never retained in a test log")
    }
}
#endif
