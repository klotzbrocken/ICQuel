import AppKit

extension Store {
    /// Internal history keys are immutable UUIDs for new contacts. Old profiles
    /// retain their existing keys, so opening the profile needs no migration.
    func newContact(_ name: String, number: String = "", bridge: String? = nil, in pending: [Contact]? = nil) -> Contact {
        let list = pending ?? contacts
        var visible = number
        if visible.isEmpty {
            repeat { visible = Store.newUin() } while visible == uin || list.contains { $0.displayNumber == visible }
        }
        return Contact(name: name, uin: UUID().uuidString, bridge: bridge, number: visible)
    }
    func isCurrentRecipient(_ c: Contact) -> Bool {
        guard let current = contact(c.uin), current.bridge == c.bridge else { return false }
        guard let h = c.bridge else { return true }
        if c.isWA {
            guard let jid = c.waJid.flatMap(WAAdmission.canonical) else { return false }
            return !contacts.contains { $0.uin != c.uin && $0.waJid.flatMap(WAAdmission.canonical) == jid }
        }
        if c.isGroup {
            return !contacts.contains { $0.uin != c.uin && $0.bridge == h }
        }
        guard Bridge.canonical(h) != nil else { return false }
        return !contacts.contains { $0.uin != c.uin && $0.isIM && !$0.isGroup && Bridge.same($0.bridge ?? "", h) }
    }
    var inboxPolicy: Bridge.Policy {
        Bridge.Policy(contacts: contacts, autoAdd: bridgeAutoAdd, groups: showGroups)
    }

    /// Old builds let two contacts share one history key. Never guess which
    /// contact owns that history, or carry over permission to send automatically.
    func resolveSharedNumber(_ key: String, keeping index: Int) {
        let matches = contacts.indices.filter { contacts[$0].uin == key }
        guard matches.count > 1, matches.contains(index) else { return }
        for i in matches {
            contacts[i].autoReply = nil
            if i != index {
                let replacement = newContact(contacts[i].name)
                contacts[i].uin = replacement.uin
                contacts[i].number = replacement.number
            }
        }
        online = Set(contacts.filter { $0.isLive || $0.isBot }.map(\.uin))
        save()
    }

    func reviewLegacyRecipients() {
        guard !Persist.testMode else { return }
        let collisions = Dictionary(grouping: contacts.indices, by: { contacts[$0].uin })
        for (key, rows) in collisions where rows.count > 1 {
            let alert = NSAlert(), owners = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 340, height: 28))
            for i in rows {
                let c = contacts[i]
                owners.addItem(withTitle: "\(i + 1). \(c.name)  \(c.bridge ?? "")")
            }
            alert.messageText = "Several contacts share ICQ number \(key)"
            alert.informativeText = "Choose who keeps the existing history. The others get new numbers and empty histories. Automatic replies will be disabled for all of them. If you skip this, messaging stays blocked for these entries."
            alert.accessoryView = owners
            alert.addButton(withTitle: "Keep Blocked")
            alert.addButton(withTitle: "Confirm Owner")
            if alert.runModal() == .alertSecondButtonReturn, rows.indices.contains(owners.indexOfSelectedItem) {
                resolveSharedNumber(key, keeping: rows[owners.indexOfSelectedItem])
            }
        }
        if contacts.contains(where: { $0.isLive && contact($0.uin) != nil && !isCurrentRecipient($0) }) {
            notice("Some contacts have an invalid or duplicate chat address. Messaging stays blocked for them. Review your contacts and keep only the correct entry for each address.")
        }
    }

    /// Keep a late history import from replacing live arrivals. Equal timestamps
    /// and repeated text do not imply a duplicate, only the source ID does.
    private static func merged(_ original: [Msg], with additions: [Msg]) -> [Msg] {
        var ids = Set(original.compactMap(\.sourceID))
        let unique = additions.filter { item in item.sourceID.map { ids.insert($0).inserted } ?? true }
        return Array((original + unique).sorted { $0.t < $1.t }.suffix(500))
    }

    func mergeRecent(_ recent: [Bridge.Recent], for contact: Contact) {
        guard !recent.isEmpty, isCurrentRecipient(contact), contact.isIM, !contact.isGroup || showGroups else { return }
        let messages = recent.map { row in
            Msg(dir: row.fromMe ? "out" : "in",
                text: contact.isGroup ? groupText(row.from, row.text, mine: row.fromMe) : row.text,
                t: row.date, files: row.files.isEmpty ? nil : row.files, sourceID: row.sourceID)
        }
        let id = contact.uin
        let merged = Self.merged(history[id] ?? [], with: messages)
        if merged.last?.id != history[id]?.last?.id { receipts[id] = nil }
        history[id] = merged
        save()
    }

    /// Commit cursor, newly admitted contacts and messages in one atomic file.
    /// No state, notification or automatic reply escapes a failed write.
    @discardableResult
    func commitInbox(_ batch: Bridge.Batch, persist: (Saved) -> Bool = Persist.write) -> Bool {
        guard bridgeEnabled, status != .offline, batch.cursor > bridgeLast else { return false }
        let policy = inboxPolicy
        var next = snapshot()
        var newContacts = [String: Contact](), accepted = [(Contact, Bridge.Incoming)]()
        var added = [String: [Msg]](), seen = [String: Set<String>]()
        for m in batch.messages where m.rowid > bridgeLast && m.rowid <= batch.cursor {
            guard let route = policy.route(m) else { continue }
            let c: Contact
            switch route {
            case .existing(let id):
                guard let current = contact(id) else { return false }
                c = current
            case .add:
                guard let handle = Bridge.canonical(m.handle) else { continue }
                if let created = newContacts[handle] { c = created }
                else {
                    c = newContact(m.handle, bridge: m.handle, in: next.contacts)
                    next.contacts.append(c); newContacts[handle] = c
                }
            }
            if seen[c.uin] == nil { seen[c.uin] = Set(history[c.uin]?.compactMap(\.sourceID) ?? []) }
            guard seen[c.uin, default: []].insert(m.sourceID).inserted else { continue }
            let item = Msg(dir: "in", text: m.group ? groupText(m.handle, m.text, mine: false) : m.text,
                           t: m.date, files: m.files.isEmpty ? nil : m.files, sourceID: m.sourceID)
            added[c.uin, default: []].append(item)
            accepted.append((c, m))
        }
        for (id, items) in added {
            next.history[id] = Self.merged(history[id] ?? [], with: items)
        }
        next.bridgeLast = batch.cursor
        guard persist(next) else { return false }
        bridgeLast = batch.cursor
        if !newContacts.isEmpty {
            contacts = next.contacts
            online.formUnion(newContacts.values.map(\.uin))
            newContacts.values.forEach(nameFromContacts)
        }
        guard !accepted.isEmpty else { return true }
        var pending = unread
        for (id, items) in added {
            pending[id, default: []].append(contentsOf: items)
            receipts[id] = nil
        }
        unread = pending
        history = next.history
        if !Persist.testMode {
            Sound.event("message")
            NSApp.requestUserAttention(.informationalRequest)
        }
        var touched = Set<Contact>()
        for (c, incoming) in accepted where !c.isGroup {
            touched.insert(c)
            maybeAutoReply(c, incoming)
        }
        touched.forEach { prepareDraft(for: $0) }
        return true
    }
}
