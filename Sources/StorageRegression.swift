#if DEBUG
import AppKit

enum StorageRegression {
    private static let fm = FileManager.default
    private static func rejects(_ label: String, _ operation: () throws -> Void) {
        do { try operation(); SelfTest.check(false, label) }
        catch { SelfTest.check(true, label) }
    }

    static func run() {
        let root = Persist.dir.appendingPathComponent("storage-" + UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        do {
            try fm.createDirectory(at: root, withIntermediateDirectories: true)
            try profile(root.appendingPathComponent("profile"))
            try themes(root)
        } catch { SelfTest.check(false, "storage regression failed: \(error)") }
    }

    private static func profile(_ dir: URL) throws {
        let initial = ProfileFiles(directory: dir)
        SelfTest.check(try initial.open() == nil, "brand-new profile may start empty")
        var saved = Saved()
        saved.contacts = [Contact(name: "Test", uin: "42")]
        saved.history = ["42": [Msg(dir: "in", text: "keep me", t: Date())]]
        try initial.save(saved)
        saved.nick = "second version"
        try initial.save(saved)
        let backup = try Data(contentsOf: initial.backup)
        let damaged = Data("broken JSON".utf8)
        try damaged.write(to: initial.file)
        let restart = ProfileFiles(directory: dir)
        rejects("malformed primary cannot start as a fresh profile") { _ = try restart.open() }
        rejects("save blocked until recovery") { try restart.save(Saved()) }
        SelfTest.check(restart.validBackup() && (try? Data(contentsOf: restart.backup)) == backup, "valid backup remains intact")
        let recovered = try restart.restore()
        SelfTest.check(recovered.contacts.first?.uin == "42" && recovered.history["42"]?.first?.text == "keep me", "backup restores contacts and history")
        let files = try fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
        SelfTest.check(files.contains { $0.lastPathComponent.hasPrefix("store-damaged-") && (try? Data(contentsOf: $0)) == damaged }, "recovery preserves damaged original")
        try fm.removeItem(at: initial.file)
        let missing = ProfileFiles(directory: dir)
        rejects("missing primary with a backup requires recovery") { _ = try missing.open() }
        _ = try missing.restore()
        let current = try Data(contentsOf: initial.file)
        try fm.setAttributes([.posixPermissions: 0o500], ofItemAtPath: dir.path)
        defer { try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dir.path) }
        rejects("write failure is returned to the caller") { try missing.save(saved) }
        SelfTest.check((try? Data(contentsOf: initial.file)) == current && (try? Data(contentsOf: initial.backup)) == backup,
                       "failed write preserves both valid copies")
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dir.path)
        try damaged.write(to: initial.file)
        try damaged.write(to: initial.backup)
        let neither = ProfileFiles(directory: dir)
        rejects("two damaged copies cannot silently reset the profile") { _ = try neither.open() }
        rejects("damaged backup cannot be restored") { _ = try neither.restore() }
    }

    private static func themes(_ root: URL) throws {
        let src = root.appendingPathComponent("fixture")
        try fm.createDirectory(at: src, withIntermediateDirectories: true)
        let previous = Assets.activeId
        defer {
            Assets.activeId = previous
            try? fm.removeItem(at: Assets.packsDir.appendingPathComponent("audit-test"))
            Assets.reload()
        }
        let manifest = src.appendingPathComponent("theme.json")
        let first = Data(#"{"id":"audit-test","name":"First","base":"xp"}"#.utf8)
        let second = Data(#"{"id":"audit-test","name":"Updated","base":"xp"}"#.utf8)
        try first.write(to: manifest)
        let icon = src.appendingPathComponent("icon.png")
        let png = try Data(contentsOf: Bundle.main.url(forResource: "xp_messenger", withExtension: "png", subdirectory: "img")!)
        try png.write(to: icon)
        try Assets.importPack(from: src)
        Assets.activeId = "audit-test"
        let target = Assets.packsDir.appendingPathComponent("audit-test")
        func intact() -> Bool {
            Assets.active?.pack.name == "First" && Assets.activeId == "audit-test" &&
            (try? Data(contentsOf: target.appendingPathComponent("icon.png"))) == png
        }
        SelfTest.check(intact(), "folder import and preview work")
        try second.write(to: manifest)
        rejects("folder exceeding its extraction budget is rejected") {
            _ = try ThemeImport.install(from: src, into: Assets.packsDir, limit: 128)
        }
        SelfTest.check(intact(), "size failure keeps installed pack, selection and preview")
        let archive = root.appendingPathComponent("fixture.zip")
        let zip = Process()
        zip.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        zip.arguments = ["-c", "-k", "--norsrc", "--noextattr", "--keepParent", src.path, archive.path]
        try zip.run(); zip.waitUntilExit()
        SelfTest.check(zip.terminationStatus == 0, "test ZIP created")
        rejects("ZIP extraction enforces the same byte budget") {
            _ = try ThemeImport.install(from: archive, into: Assets.packsDir, limit: 128)
        }
        try Data("invalid".utf8).write(to: icon)
        rejects("unreadable PNG prevents replacement") { try Assets.importPack(from: src) }
        SelfTest.check(intact(), "failed ZIP and corrupt preview leave old theme untouched")
        try fm.removeItem(at: icon)
        try fm.createSymbolicLink(at: icon, withDestinationURL: manifest)
        rejects("links are not staged") { try Assets.importPack(from: src) }
        SelfTest.check(intact(), "failed file copy does not change installed theme")
        try Assets.importPack(from: archive)
        SelfTest.check(Assets.active?.pack.name == "Updated" && Assets.currentChoiceId() == "pack:audit-test", "valid ZIP atomically updates the selected folder")
        let pending = try fm.contentsOfDirectory(atPath: Assets.packsDir.path)
        SelfTest.check(!pending.contains(where: { $0.hasPrefix(".import-") }), "import staging cleaned after success and failure")
    }
}
#endif
