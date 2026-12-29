import Foundation
import AppKit
import SQLite3
import Contacts

/// Messages bridge (iMessage via the Messages app of this Mac).
/// Sending goes through AppleScript (needs the one-time Automation permission), receiving reads ~/Library/Messages/chat.db
/// read-only (needs Full Disk Access). Polling checks routing metadata before reading content from an approved conversation.
enum Bridge {
    /// SelfTest points this at a fixture database.
    static var dbOverride: String?
    static var dbPath: String { dbOverride ?? (Persist.testMode ? Persist.dir.appendingPathComponent("chat.db").path : NSHomeDirectory() + "/Library/Messages/chat.db") }

    enum Access: Equatable { case ok, noFullDiskAccess, missing }

    // MARK: access / reading
    private static func open() -> OpaquePointer? {
        var db: OpaquePointer?
        guard sqlite3_open_v2(dbPath, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { sqlite3_close(db); return nil }
        sqlite3_busy_timeout(db, 500)
        return db
    }
    static func checkAccess() -> Access {
        if Persist.testMode && dbOverride == nil { return .missing }
        guard FileManager.default.fileExists(atPath: dbPath) || FileManager.default.isReadableFile(atPath: dbPath) else {
            // the file exists but may be hidden by privacy protection: distinguish by trying to open it
            return open() == nil ? (FileManager.default.fileExists(atPath: NSHomeDirectory() + "/Library/Messages") ? .noFullDiskAccess : .missing) : .ok
        }
        guard let db = open() else { return .noFullDiskAccess }
        defer { sqlite3_close(db) }
        var st: OpaquePointer?
        defer { sqlite3_finalize(st) }
        return sqlite3_prepare_v2(db, "SELECT 1 FROM message LIMIT 1", -1, &st, nil) == SQLITE_OK ? .ok : .noFullDiskAccess
    }
    /// Highest message id (metadata only, no content).
    static func maxRowID() -> Int64? {
        guard let db = open() else { return nil }
        defer { sqlite3_close(db) }
        var st: OpaquePointer?
        defer { sqlite3_finalize(st) }
        guard sqlite3_prepare_v2(db, "SELECT MAX(ROWID) FROM message", -1, &st, nil) == SQLITE_OK, sqlite3_step(st) == SQLITE_ROW else { return nil }
        return sqlite3_column_int64(st, 0)
    }

    /// Snapshot of the user's routing choices. Ambiguous IDs or addresses always
    /// override auto-add. Only an exact group GUID can authorize a group.
    struct Policy: Equatable {
        enum Route { case existing(String), add }
        let autoAdd: Bool
        let groups: Bool
        private var destinations = [String: String]()
        private var blocked = Set<String>()

        init(contacts: [Contact], autoAdd: Bool, groups: Bool) {
            self.autoAdd = autoAdd
            self.groups = groups
            let counts = Dictionary(grouping: contacts, by: \.uin)
            for c in contacts where c.isIM {
                guard let h = c.bridge, let key = c.isGroup ? h : canonical(h) else { continue }
                if destinations[key] != nil || counts[c.uin]?.count != 1 { blocked.insert(key) }
                destinations[key] = c.uin
            }
        }
        func route(_ m: Incoming) -> Route? {
            guard m.imessage else { return nil }
            let key: String
            if m.group {
                guard groups, let guid = m.chatGuid, !guid.isEmpty else { return nil }
                key = "group:" + guid
            } else {
                guard let address = canonical(m.handle) else { return nil }
                key = address
            }
            guard !blocked.contains(key) else { return nil }
            if let id = destinations[key] { return .existing(id) }
            return autoAdd && !m.group ? .add : nil
        }
    }

    struct Incoming {
        var rowid: Int64; var handle: String; var text: String; var date: Date
        var imessage: Bool; var group: Bool; var files: [String] = []; var chatGuid: String? = nil
        var guid: String? = nil
        var sourceID: String { "im:" + (guid ?? String(rowid)) }
    }
    struct Batch { var cursor: Int64; var messages: [Incoming] = [] }

    /// Messages GUIDs survive a database rebuild. Old databases without that
    /// column use the unique ROWID in this database.
    private static func guidColumn(_ db: OpaquePointer) -> String {
        sqlite3_table_column_metadata(db, nil, "message", "guid", nil, nil, nil, nil, nil) == SQLITE_OK ? "m.guid" : "NULL"
    }
    private static func column(_ st: OpaquePointer?, _ index: Int32) -> String? {
        sqlite3_column_text(st, index).map { String(cString: $0) }
    }
    private static let directOnly = """
        m.service = 'iMessage' AND m.cache_roomnames IS NULL
        AND NOT EXISTS (SELECT 1 FROM chat_message_join j JOIN chat c ON c.ROWID = j.chat_id
                        WHERE j.message_id = m.ROWID AND c.style = 43)
        """

    /// Never project text, typedstream or attachment paths in the metadata pass.
    /// The open cursor pins the SQLite read snapshot for the second query.
    static func incoming(after: Int64, policy: Policy) -> Batch? {
        guard let db = open() else { return nil }
        defer { sqlite3_close(db) }
        let sql = """
        SELECT m.ROWID, m.date, h.id, m.service, m.cache_roomnames IS NOT NULL,
          (SELECT c.guid FROM chat_message_join j JOIN chat c ON c.ROWID = j.chat_id WHERE j.message_id = m.ROWID LIMIT 1),
          (SELECT c.style FROM chat_message_join j JOIN chat c ON c.ROWID = j.chat_id WHERE j.message_id = m.ROWID LIMIT 1),
          (SELECT COUNT(*) FROM chat_message_join j WHERE j.message_id = m.ROWID), \(guidColumn(db))
        FROM message m LEFT JOIN handle h ON m.handle_id = h.ROWID
        WHERE m.ROWID > ?1 AND m.is_from_me = 0 AND (m.associated_message_type IS NULL OR m.associated_message_type = 0)
        ORDER BY m.ROWID LIMIT 200
        """
        var st: OpaquePointer?
        defer { sqlite3_finalize(st) }
        guard sqlite3_prepare_v2(db, sql, -1, &st, nil) == SQLITE_OK else { return nil }
        sqlite3_bind_int64(st, 1, after)
        var batch = Batch(cursor: after)
        while true {
            switch sqlite3_step(st) {
            case SQLITE_DONE: return batch
            case SQLITE_ROW: break
            default: return nil  // retry the entire page on a read failure
            }
            let id = sqlite3_column_int64(st, 0)
            batch.cursor = id  // an entirely filtered page still makes progress
            guard column(st, 3) == "iMessage", sqlite3_column_int(st, 7) <= 1 else { continue }
            let date = Date(timeIntervalSinceReferenceDate: Double(sqlite3_column_int64(st, 1)) / 1_000_000_000)
            let group = sqlite3_column_int(st, 4) != 0 || sqlite3_column_int(st, 6) == 43
            var item = Incoming(rowid: id, handle: column(st, 2) ?? "", text: "", date: date,
                                imessage: true, group: group, chatGuid: column(st, 5), guid: column(st, 8))
            guard policy.route(item) != nil else { continue }
            guard let body = content(db, id) else { return nil }
            item.text = body.text; item.files = body.files
            batch.messages.append(item)
        }
    }

    #if DEBUG
    static var contentRead: ((Int64) -> Void)?
    static var attachmentsRead: ((Int64) -> Void)?
    #endif

    private static func content(_ db: OpaquePointer, _ rowid: Int64) -> (text: String, files: [String])? {
        #if DEBUG
        contentRead?(rowid)
        #endif
        var st: OpaquePointer?; defer { sqlite3_finalize(st) }
        guard sqlite3_prepare_v2(db, "SELECT text, attributedBody FROM message WHERE ROWID = ?1", -1, &st, nil) == SQLITE_OK else { return nil }
        sqlite3_bind_int64(st, 1, rowid)
        guard sqlite3_step(st) == SQLITE_ROW, let files = attachmentFiles(db, rowid) else { return nil }
        let text = messageText(st, 0, 1)
        return (!files.isEmpty && text == "[Attachment]" ? "" : text, files)
    }

    private static func attachmentFiles(_ db: OpaquePointer?, _ rowid: Int64) -> [String]? {
        #if DEBUG
        attachmentsRead?(rowid)
        #endif
        var st: OpaquePointer?; defer { sqlite3_finalize(st) }
        guard sqlite3_prepare_v2(db, "SELECT a.filename FROM message_attachment_join j JOIN attachment a ON a.ROWID = j.attachment_id WHERE j.message_id = ?1 ORDER BY a.ROWID", -1, &st, nil) == SQLITE_OK else { return nil }
        sqlite3_bind_int64(st, 1, rowid)
        var out: [String] = []
        while true {
            switch sqlite3_step(st) {
            case SQLITE_DONE: return out
            case SQLITE_ROW:
                if let path = column(st, 0) { out.append((path as NSString).expandingTildeInPath) }
            default: return nil
            }
        }
    }

    /// Newer macOS versions keep the text only inside the `attributedBody` typedstream: "NSString" ... 0x2B <length> <utf8>.
    /// Text of a message row: the `text` column, else the typedstream in `attributedBody`; "[Attachment]" when only an object is left.
    private static func messageText(_ st: OpaquePointer?, _ textCol: Int32, _ bodyCol: Int32) -> String {
        var text = sqlite3_column_text(st, textCol).map { String(cString: $0) } ?? ""
        if text.isEmpty, let p = sqlite3_column_blob(st, bodyCol) { text = decodeAttributedBody(Data(bytes: p, count: Int(sqlite3_column_bytes(st, bodyCol)))) ?? "" }
        text = text.replacingOccurrences(of: "\u{FFFC}", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? "[Attachment]" : text
    }
    static func decodeAttributedBody(_ d: Data) -> String? {
        let bytes = [UInt8](d), key = Array("NSString".utf8)
        guard bytes.count > key.count + 6 else { return nil }
        var start = -1
        for i in 0...(bytes.count - key.count) where Array(bytes[i..<i + key.count]) == key { start = i + key.count; break }
        guard start >= 0, let plus = bytes[start...].firstIndex(of: 0x2B), plus + 2 < bytes.count else { return nil }
        var p = plus + 1, len = Int(bytes[p]); p += 1
        if len == 0x81 { guard p + 2 <= bytes.count else { return nil }; len = Int(bytes[p]) | Int(bytes[p + 1]) << 8; p += 2 }
        else if len == 0x82 { guard p + 4 <= bytes.count else { return nil }; len = (0..<4).reduce(0) { $0 | Int(bytes[p + $1]) << (8 * $1) }; p += 4 }
        guard len > 0, p + len <= bytes.count else { return nil }
        return String(data: Data(bytes[p..<p + len]), encoding: .utf8)
    }

    /// Of the newest `n` incoming messages of one handle: how many are still unread in the Messages app.
    static func unreadAmongLatest(handle: String, n: Int) -> Int {
        guard let db = open() else { return n }
        defer { sqlite3_close(db) }
        let sql = """
        SELECT m.is_read, h.id FROM message m JOIN handle h ON m.handle_id = h.ROWID
        WHERE m.is_from_me = 0 AND (m.associated_message_type IS NULL OR m.associated_message_type = 0) AND \(directOnly) ORDER BY m.ROWID DESC LIMIT 600
        """
        var st: OpaquePointer?
        defer { sqlite3_finalize(st) }
        guard sqlite3_prepare_v2(db, sql, -1, &st, nil) == SQLITE_OK else { return n }
        var seen = 0, unread = 0
        while sqlite3_step(st) == SQLITE_ROW, seen < n {
            guard let hid = sqlite3_column_text(st, 1).map({ String(cString: $0) }), same(hid, handle) || hid == handle else { continue }
            seen += 1; if sqlite3_column_int(st, 0) == 0 { unread += 1 }
        }
        return unread
    }
    struct Conversation { var handle: String; var date: Date; var count: Int }
    /// The most recent one-to-one conversations (newest first), found in the last few thousand messages.
    static func conversations(limit: Int) -> [Conversation] {
        guard let db = open() else { return [] }
        defer { sqlite3_close(db) }
        let sql = """
        SELECT m.date, h.id FROM message m JOIN handle h ON m.handle_id = h.ROWID
        WHERE (m.associated_message_type IS NULL OR m.associated_message_type = 0) AND \(directOnly) ORDER BY m.ROWID DESC LIMIT 4000
        """
        var st: OpaquePointer?
        defer { sqlite3_finalize(st) }
        guard sqlite3_prepare_v2(db, sql, -1, &st, nil) == SQLITE_OK else { return [] }
        var out: [Conversation] = []
        while sqlite3_step(st) == SQLITE_ROW {
            guard let hid = column(st, 1), canonical(hid) != nil else { continue }
            if let i = out.firstIndex(where: { same($0.handle, hid) || $0.handle == hid }) { out[i].count += 1; continue }
            guard out.count < limit else { continue }
            out.append(Conversation(handle: hid, date: Date(timeIntervalSinceReferenceDate: Double(sqlite3_column_int64(st, 0)) / 1_000_000_000), count: 1))
        }
        return out
    }
    /// Names from the Contacts app for phone numbers / e-mail addresses (asks for Contacts access once; without it the handle is shown).
    static func names(for handles: [String], done: @escaping ([String: String]) -> Void) {
        guard !Persist.testMode, !handles.isEmpty else { done([:]); return }
        let store = CNContactStore()
        store.requestAccess(for: .contacts) { ok, err in
            if !ok { NSLog("Contacts access not granted: \(err?.localizedDescription ?? "denied")") }
            guard ok else { done([:]); return }
            var out: [String: String] = [:]
            let keys = [CNContactGivenNameKey, CNContactFamilyNameKey, CNContactNicknameKey, CNContactOrganizationNameKey, CNContactPhoneNumbersKey, CNContactEmailAddressesKey] as [CNKeyDescriptor]
            // read the address book once and match by digits / lower-case address (robust against any number format)
            try? store.enumerateContacts(with: CNContactFetchRequest(keysToFetch: keys)) { c, _ in
                var n = [c.givenName, c.familyName].filter { !$0.isEmpty }.joined(separator: " ")
                if n.isEmpty { n = c.nickname.isEmpty ? c.organizationName : c.nickname }
                guard !n.isEmpty else { return }
                let ids = c.phoneNumbers.map { $0.value.stringValue } + c.emailAddresses.map { $0.value as String }
                for h in handles where out[h] == nil && ids.contains(where: { same($0, h) }) { out[h] = n }
            }
            done(out)
        }
    }
    struct Recent {
        var fromMe: Bool; var from: String; var text: String; var date: Date
        var files: [String]; var sourceID: String
    }
    static func recent(handle: String, limit: Int) -> [Recent] {
        guard canonical(handle) != nil else { return [] }
        return history(target: handle, group: false, limit: limit)
    }

    /// The import picker lists chat metadata. Text and attachments are only
    /// requested for a selected conversation, never for the surrounding rows.
    private static func history(target: String, group: Bool, limit: Int) -> [Recent] {
        guard limit > 0, let db = open() else { return [] }
        defer { sqlite3_close(db) }
        let source = group
            ? "JOIN chat_message_join j ON j.message_id = m.ROWID JOIN chat c ON c.ROWID = j.chat_id"
            : ""
        let whereChat = group ? "m.service = 'iMessage' AND c.guid = ?1 AND c.style = 43" : directOnly
        let sql = """
        SELECT m.ROWID, m.date, m.is_from_me, h.id, \(guidColumn(db))
        FROM message m \(source) LEFT JOIN handle h ON m.handle_id = h.ROWID
        WHERE \(whereChat) AND (m.associated_message_type IS NULL OR m.associated_message_type = 0)
        ORDER BY m.ROWID DESC LIMIT 4000
        """
        var st: OpaquePointer?
        defer { sqlite3_finalize(st) }
        guard sqlite3_prepare_v2(db, sql, -1, &st, nil) == SQLITE_OK else { return [] }
        if group { sqlite3_bind_text(st, 1, target, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self)) }
        var result: [Recent] = []
        while result.count < limit, sqlite3_step(st) == SQLITE_ROW {
            let from = column(st, 3) ?? ""
            guard group || same(target, from) else { continue }
            let id = sqlite3_column_int64(st, 0)
            guard let body = content(db, id) else { return [] }
            let time = Date(timeIntervalSinceReferenceDate: Double(sqlite3_column_int64(st, 1)) / 1_000_000_000)
            result.append(Recent(fromMe: sqlite3_column_int(st, 2) != 0, from: from, text: body.text, date: time,
                                 files: body.files, sourceID: "im:" + (column(st, 4) ?? String(id))))
        }
        return result.reversed()
    }

    // MARK: group chats
    struct Group { var guid: String; var name: String; var date: Date }
    /// The most recent group chats (newest first); a group without a name is called after up to three participants.
    static func groups(limit: Int) -> [Group] {
        guard let db = open() else { return [] }
        defer { sqlite3_close(db) }
        let sql = """
        SELECT c.guid, c.display_name, m.date, c.ROWID FROM message m JOIN chat_message_join j ON j.message_id = m.ROWID JOIN chat c ON c.ROWID = j.chat_id
        WHERE c.style = 43 AND m.service = 'iMessage' AND (m.associated_message_type IS NULL OR m.associated_message_type = 0) ORDER BY m.ROWID DESC LIMIT 4000
        """
        var st: OpaquePointer?
        defer { sqlite3_finalize(st) }
        guard sqlite3_prepare_v2(db, sql, -1, &st, nil) == SQLITE_OK else { return [] }
        var out: [Group] = [], seen = Set<String>()
        while sqlite3_step(st) == SQLITE_ROW, out.count < limit {
            guard let guid = sqlite3_column_text(st, 0).map({ String(cString: $0) }), seen.insert(guid).inserted else { continue }
            var name = sqlite3_column_text(st, 1).map { String(cString: $0) } ?? ""
            if name.isEmpty { name = participants(db, sqlite3_column_int64(st, 3)).prefix(3).joined(separator: ", ") }
            out.append(Group(guid: guid, name: name.isEmpty ? "Group" : name, date: Date(timeIntervalSinceReferenceDate: Double(sqlite3_column_int64(st, 2)) / 1_000_000_000)))
        }
        return out
    }
    private static func participants(_ db: OpaquePointer?, _ chat: Int64) -> [String] {
        var st: OpaquePointer?; defer { sqlite3_finalize(st) }
        guard sqlite3_prepare_v2(db, "SELECT h.id FROM chat_handle_join ch JOIN handle h ON h.ROWID = ch.handle_id WHERE ch.chat_id = ?1", -1, &st, nil) == SQLITE_OK else { return [] }
        sqlite3_bind_int64(st, 1, chat)
        var out: [String] = []
        while sqlite3_step(st) == SQLITE_ROW { if let p = sqlite3_column_text(st, 0) { out.append(String(cString: p)) } }
        return out
    }
    /// The last messages of one group chat (oldest first); `from` is the sender's handle for incoming ones.
    static func recentGroup(guid: String, limit: Int) -> [Recent] {
        guard !guid.isEmpty else { return [] }
        return history(target: guid, group: true, limit: limit)
    }

    // MARK: delivery / read status of my own messages
    /// A local handoff without a source ID does not imply delivery or read.
    static func receipt(handle: String, sourceID: String) -> (state: Int, date: Date)? {
        guard sourceID.hasPrefix("im:"), sourceID.count > 3, let db = open() else { return nil }
        defer { sqlite3_close(db) }
        let id = String(sourceID.dropFirst(3))
        // The real chat.db indexes GUIDs. Avoid scanning the entire database
        // for every open conversation on each poll.
        let identifier = guidColumn(db) == "NULL" ? "m.ROWID" : "m.guid"
        let sql = """
        SELECT m.is_delivered, m.date_delivered, m.date_read, m.date, h.id FROM message m JOIN handle h ON m.handle_id = h.ROWID
        WHERE m.is_from_me = 1 AND \(directOnly) AND (m.associated_message_type IS NULL OR m.associated_message_type = 0)
        AND \(identifier) = ?1 LIMIT 2
        """
        var st: OpaquePointer?
        defer { sqlite3_finalize(st) }
        guard sqlite3_prepare_v2(db, sql, -1, &st, nil) == SQLITE_OK else { return nil }
        sqlite3_bind_text(st, 1, id, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
        guard sqlite3_step(st) == SQLITE_ROW, let hid = column(st, 4), same(hid, handle) else { return nil }
        func d(_ i: Int32) -> Date { Date(timeIntervalSinceReferenceDate: Double(sqlite3_column_int64(st, i)) / 1_000_000_000) }
        let state: (Int, Date)
        if sqlite3_column_int64(st, 2) > 0 { state = (2, d(2)) }
        else if sqlite3_column_int(st, 0) != 0 || sqlite3_column_int64(st, 1) > 0 {
            state = (1, sqlite3_column_int64(st, 1) > 0 ? d(1) : d(3))
        } else { state = (0, d(3)) }
        return sqlite3_step(st) == SQLITE_DONE ? state : nil
    }

    // MARK: handles
    /// Compare complete numbers only. Guessing a country from a local prefix
    /// or matching the last seven digits can route a reply to the wrong chat.
    static func canonical(_ raw: String) -> String? {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.contains("@") {
            guard !value.contains(":"), !value.contains(where: { $0.isWhitespace }),
                  value.split(separator: "@", omittingEmptySubsequences: false).count == 2,
                  !value.hasPrefix("@"), !value.hasSuffix("@") else { return nil }
            return value.lowercased()
        }
        let compact = value.filter { !" ()-.\u{00a0}".contains($0) }
        let intl = compact.hasPrefix("+") || compact.hasPrefix("00")
        let digits = compact.dropFirst(intl ? (compact.hasPrefix("+") ? 1 : 2) : 0)
        guard (7...15).contains(digits.count), digits.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
        return (intl ? "+" : "") + digits
    }
    static func same(_ a: String, _ b: String) -> Bool {
        guard let x = canonical(a) else { return false }
        return x == canonical(b)
    }

    // MARK: sending
    private static func lit(_ s: String) -> String { "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\"" }
    static func script(text: String, handle: String, participant: Bool) -> String {
        let body = text.components(separatedBy: "\n").map(lit).joined(separator: " & linefeed & ")
        if handle.hasPrefix("group:") {   // group chat: address the chat itself
            return "tell application \"Messages\"\nsend (\(body)) to chat id \(lit(String(handle.dropFirst(6))))\nend tell"
        }
        return """
        tell application "Messages"
            set targetService to 1st service whose service type = iMessage
            set targetBuddy to \(participant ? "participant" : "buddy") \(lit(handle)) of targetService
            send (\(body)) to targetBuddy
        end tell
        """
    }
    enum Submission {
        case accepted, rejected(String), uncertain(String)

        var error: String? {
            switch self {
            case .accepted: return nil
            case .rejected(let reason): return reason
            case .uncertain(let reason): return "Check Messages before attempting to send again. " + reason
            }
        }
    }

    /// The older spelling is tried only at compile time. Never execute another send after an Apple event timeout.
    private static func submit(_ source: (Bool) -> String) -> Submission {
        precondition(Thread.isMainThread)
        guard !Persist.testMode else { return .rejected("Live sending is disabled in this preview.") }
        var error: NSDictionary?
        for participant in [true, false] {
            guard let script = NSAppleScript(source: source(participant)), script.compileAndReturnError(&error) else { continue }
            error = nil
            script.executeAndReturnError(&error)
            guard let error else { return .accepted }
            let code = error[NSAppleScript.errorNumber] as? Int ?? 0
            let reason = error[NSAppleScript.errorMessage] as? String ?? "AppleScript error \(code)"
            // Automation denied or the recipient/service was not found. Other errors may occur after handoff.
            return [-1743, -1744, -1728, -1719].contains(code) ? .rejected(reason) : .uncertain(reason)
        }
        return .rejected(error?[NSAppleScript.errorMessage] as? String ?? "Cannot prepare the Messages command.")
    }

    static func sendFile(_ file: URL, to handle: String, done: @escaping (String?) -> Void) {
        DispatchQueue.main.async {
            let result = submit { participant in
                handle.hasPrefix("group:")
                    ? "tell application \"Messages\"\nsend POSIX file \(lit(file.path)) to chat id \(lit(String(handle.dropFirst(6))))\nend tell"
                    : "tell application \"Messages\"\nset targetService to 1st service whose service type = iMessage\nset targetBuddy to \(participant ? "participant" : "buddy") \(lit(handle)) of targetService\nsend POSIX file \(lit(file.path)) to targetBuddy\nend tell"
            }
            done(result.error)
        }
    }

    /// Called synchronously on the main queue immediately after checking auto-reply authorization.
    static func sendOnce(_ text: String, to handle: String) -> Submission {
        submit { script(text: text, handle: handle, participant: $0) }
    }
    static func send(_ text: String, to handle: String, done: @escaping (String?) -> Void) {
        DispatchQueue.main.async { done(sendOnce(text, to: handle).error) }
    }
    /// Harmless request that makes macOS show the Automation prompt (and list the app under Privacy > Automation).
    static func requestAutomation(done: @escaping (String) -> Void) {
        guard !Persist.testMode else { done("Messages control is disabled in this preview."); return }
        DispatchQueue.global().async {
            var err: NSDictionary?
            NSAppleScript(source: "tell application \"Messages\" to get name")?.executeAndReturnError(&err)
            let n = err?[NSAppleScript.errorNumber] as? Int
            DispatchQueue.main.async { done(err == nil ? "Messages control is allowed." : (n == -1743 ? "Not allowed yet: enable this app under Privacy & Security > Automation > Messages." : "Messages could not be reached (\(err?[NSAppleScript.errorMessage] as? String ?? "error"))." )) }
        }
    }
    static func openPrivacySettings() {
        guard !Persist.testMode else { return }
        if let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") { NSWorkspace.shared.open(u) }
    }
}
