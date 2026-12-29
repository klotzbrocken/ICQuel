import AppKit

/// The profile and backup are never used as scratch space. A failed operation
/// leaves at least the last good copy in place and cannot start an empty profile.
final class ProfileFiles {
    let directory: URL
    var file: URL { directory.appendingPathComponent("store.json") }
    var backup: URL { directory.appendingPathComponent("store.bak") }
    private var backedUp = false
    private var ready = false

    init(directory: URL) { self.directory = directory }

    private func read(_ url: URL) throws -> Data? {
        do { return try Data(contentsOf: url) }
        catch CocoaError.fileReadNoSuchFile { return nil }
    }

    private func decode(_ data: Data) throws -> Saved {
        try JSONDecoder().decode(Saved.self, from: data)
    }

    func open() throws -> Saved? {
        ready = false
        if let bytes = try read(file) {
            let profile = try decode(bytes)
            ready = true
            return profile
        }
        // A missing primary with an existing backup needs explicit recovery.
        guard try read(backup) == nil else { throw CocoaError(.fileReadNoSuchFile) }
        ready = true
        return nil
    }

    func validBackup() -> Bool {
        guard let data = try? read(backup) else { return false }
        return (try? decode(data)) != nil
    }

    func restore() throws -> Saved {
        guard let good = try read(backup) else { throw CocoaError(.fileReadNoSuchFile) }
        let profile = try decode(good)
        if let original = try read(file) {
            // If another process already repaired the store, don't overwrite it.
            if let current = try? decode(original) { ready = true; return current }
            let copy = directory.appendingPathComponent("store-damaged-\(UUID().uuidString).json")
            try original.write(to: copy, options: .withoutOverwriting)
        }
        try good.write(to: file, options: .atomic)
        backedUp = true
        ready = true
        return profile
    }

    func save(_ profile: Saved) throws {
        guard ready else { throw CocoaError(.fileReadCorruptFile) }
        let bytes = try JSONEncoder().encode(profile)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        if !backedUp, let original = try read(file) {
            _ = try decode(original)
            try original.write(to: backup, options: .atomic)
            backedUp = true
        }
        try bytes.write(to: file, options: .atomic)
    }
}

extension Persist {
    static let files = ProfileFiles(directory: dir)
    private static var warningShown = false

    /// Called once, before the launch assistant or any chat service can run.
    static func openProfile() -> Saved? {
        do { return try files.open() }
        catch {
            if testMode { fatalError("Cannot load isolated test profile: \(error)") }
            NSApp.activate(ignoringOtherApps: true)
            if files.validBackup() {
                let question = NSAlert()
                question.messageText = "Restore ICQuel from the last backup?"
                question.informativeText = "The profile is missing or unreadable. Restoring keeps the backup and saves a separate copy of the damaged profile if present. Changes since the backup may be missing."
                question.addButton(withTitle: "Restore Backup")
                question.addButton(withTitle: "Quit")
                guard question.runModal() == .alertFirstButtonReturn else { exit(0) }
                do { return try files.restore() }
                catch { return stopOpening(error) }
            }
            return stopOpening(error)
        }
    }

    private static func stopOpening(_ error: Error) -> Saved? {
        let alert = NSAlert()
        alert.alertStyle = .critical
        alert.messageText = "ICQuel could not open your profile"
        alert.informativeText = "\(error.localizedDescription)\n\nICQuel will quit to protect your data. Check the files in \(dir.path) before reopening."
        alert.addButton(withTitle: "Quit")
        alert.addButton(withTitle: "Show Folder and Quit")
        if alert.runModal() == .alertSecondButtonReturn { NSWorkspace.shared.open(dir) }
        exit(1)
    }

    static func write(_ value: Saved) -> Bool {
        do {
            try files.save(value)
            warningShown = false
            return true
        } catch {
            if testMode {
                fputs("Profile save failed: \(error)\n", stderr)
            } else if !warningShown {
                warningShown = true
                let message = error.localizedDescription
                DispatchQueue.main.async {
                    guard warningShown else { return }
                    let alert = NSAlert()
                    alert.messageText = "ICQuel could not save your changes"
                    alert.informativeText = "\(message)\n\nCheck available space and write access to \(dir.path). Unsaved changes may be lost if you quit."
                    alert.addButton(withTitle: "Retry")
                    alert.addButton(withTitle: "Keep Working")
                    if alert.runModal() == .alertFirstButtonReturn {
                        warningShown = false
                        Store.shared.save()
                    }
                }
            }
            return false
        }
    }
}
