import AppKit
import CArchive
import ImageIO

/// Folder and ZIP imports share the same destination checks and byte budget.
/// Only our own file handles write data. Archive paths are never extracted directly.
enum ThemeImport {
    private static let allowed: Set<String> = ["png", "wav", "json", "txt", "md"]
    private static let fm = FileManager.default
    private static func invalid(_ reason: String) -> Assets.ImportError { .init(errorDescription: reason) }

    static func validID(_ id: String) -> Bool {
        !id.isEmpty && !id.hasPrefix(".") && id == id.lowercased() &&
        id.allSatisfy { $0.isLetter || $0.isNumber || "-_.".contains($0) }
    }

    private struct Staging {
        let root: URL
        var remaining: Int
        var files = 0

        mutating func copy(_ path: String, size: Int64, chunk: () throws -> Data) throws {
            files += 1
            guard files <= 10000 else { throw invalid("Too many files in this theme.") }
            let parts = path.components(separatedBy: "/")
            guard parts.count <= 32, !path.contains("\\"), !parts.contains(where: { $0 == ".." || $0.isEmpty }) else {
                throw invalid("Invalid file path in theme.")
            }
            guard !parts.contains(where: { $0.hasPrefix(".") && $0 != "." || $0 == "__MACOSX" }),
                  allowed.contains((path as NSString).pathExtension.lowercased()) else { return }
            guard size >= 0, size <= remaining else { throw invalid("The theme exceeds the size limit (80 MB).") }
            let target = root.appendingPathComponent(path).standardizedFileURL
            guard target.path.hasPrefix(root.standardizedFileURL.path + "/") else { throw invalid("Invalid theme path.") }
            try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data().write(to: target, options: .withoutOverwriting)
            let out = try FileHandle(forWritingTo: target)
            defer { try? out.close() }
            var written = 0
            while true {
                let data = try chunk()
                if data.isEmpty { break }
                guard data.count <= remaining, written + data.count <= size else { throw invalid("Invalid theme file size.") }
                try out.write(contentsOf: data)
                remaining -= data.count
                written += data.count
            }
            guard written == size else { throw invalid("A theme file is incomplete.") }
            try out.close()
            try validateAsset(target)
        }

        mutating func folder(_ source: URL) throws {
            let keys: [URLResourceKey] = [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey]
            var failure: Error?
            guard let entries = fm.enumerator(at: source, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles],
                                              errorHandler: { _, e in failure = e; return false }) else {
                throw invalid("The folder could not be read.")
            }
            for case let file as URL in entries {
                let info = try file.resourceValues(forKeys: Set(keys))
                guard info.isSymbolicLink != true else { throw invalid("Theme folders cannot contain symbolic links.") }
                if info.isDirectory == true { continue }
                guard info.isRegularFile == true, allowed.contains(file.pathExtension.lowercased()) else { continue }
                let relative = file.pathComponents.dropFirst(source.pathComponents.count).joined(separator: "/")
                let fd = open(file.path, O_RDONLY | O_NOFOLLOW)
                guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
                let input = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
                defer { try? input.close() }
                try copy(relative, size: Int64(info.fileSize ?? -1)) { try input.read(upToCount: 65536) ?? Data() }
            }
            if let failure { throw failure }
        }

        mutating func archive(_ source: URL) throws {
            let error = invalid("The ZIP file is incomplete or unreadable.")
            guard let reader = archive_read_new() else { throw error }
            defer { archive_read_free(reader) }
            guard archive_read_support_format_zip_seekable(reader) == 0,
                  archive_read_open_filename(reader, source.path, 65536) == 0 else { throw error }
            var entry: OpaquePointer?
            var buffer = Data(count: 65536)
            while true {
                let status = archive_read_next_header(reader, &entry)
                if status == 1 { break } // ARCHIVE_EOF
                guard status == 0, let entry, let name = archive_entry_pathname(entry),
                      let path = String(validatingUTF8: name), archive_entry_symlink(entry) == nil,
                      archive_entry_hardlink(entry) == nil else { throw error }
                if archive_entry_filetype(entry) == S_IFDIR { continue }
                guard archive_entry_filetype(entry) == S_IFREG else { throw error }
                try copy(path, size: archive_entry_size(entry)) {
                    let count = buffer.withUnsafeMutableBytes { archive_read_data(reader, $0.baseAddress, $0.count) }
                    guard count >= 0 else { throw error }
                    return buffer.prefix(count)
                }
            }
        }
    }

    private static func validateAsset(_ url: URL) throws {
        let invalidFile = invalid("Invalid theme file: \(url.lastPathComponent)")
        switch url.pathExtension.lowercased() {
        case "png":
            guard let image = CGImageSourceCreateWithURL(url as CFURL, nil),
                  CGImageSourceGetType(image) as String? == "public.png",
                  let attrs = CGImageSourceCopyPropertiesAtIndex(image, 0, nil) as? [String: Any],
                  let w = attrs[kCGImagePropertyPixelWidth as String] as? Int,
                  let h = attrs[kCGImagePropertyPixelHeight as String] as? Int,
                  (1...8192).contains(w), (1...8192).contains(h),
                  CGImageSourceCreateImageAtIndex(image, 0, nil) != nil else { throw invalidFile }
        case "wav":
            guard NSSound(contentsOf: url, byReference: false) != nil else { throw invalidFile }
        case "json" where url.lastPathComponent == "dialogs.json":
            guard try JSONSerialization.jsonObject(with: Data(contentsOf: url)) is [String: Any] else { throw invalidFile }
        default: break
        }
    }

    static func install(from source: URL, into directory: URL, limit: Int = 80_000_000) throws -> ThemePack {
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        let temp = directory.appendingPathComponent(".import-" + UUID().uuidString)
        try fm.createDirectory(at: temp, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: temp) }
        var staging = Staging(root: temp, remaining: limit)
        let flags = try source.resourceValues(forKeys: [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey])
        guard flags.isSymbolicLink != true else { throw invalid("Select the original theme folder or ZIP.") }
        if flags.isDirectory == true { try staging.folder(source) }
        else if flags.isRegularFile == true && source.pathExtension.lowercased() == "zip" { try staging.archive(source) }
        else { throw invalid("Select a theme folder or ZIP.") }

        var root = temp
        if !fm.fileExists(atPath: temp.appendingPathComponent("theme.json").path) {
            let children = try fm.contentsOfDirectory(at: temp, includingPropertiesForKeys: nil)
            let candidates = children.filter { fm.fileExists(atPath: $0.appendingPathComponent("theme.json").path) }
            guard candidates.count == 1 else { throw invalid("Choose one theme with a theme.json file.") }
            root = candidates[0]
        }
        let manifest = try Data(contentsOf: root.appendingPathComponent("theme.json"))
        guard let pack = try? JSONDecoder().decode(ThemePack.self, from: manifest),
              validID(pack.id), !pack.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              Theme(rawValue: pack.base ?? "classic") != nil else { throw invalid("Invalid theme.json. Check the id, name and base theme.") }
        let destination = directory.appendingPathComponent(pack.id)
        let exists = fm.fileExists(atPath: destination.path)
        if exists {
            let attributes = try destination.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            guard attributes.isDirectory == true, attributes.isSymbolicLink != true,
                  let existing = try? JSONDecoder().decode(ThemePack.self, from: Data(contentsOf: destination.appendingPathComponent("theme.json"))),
                  existing.id == pack.id else { throw invalid("The destination is not the same installed theme.") }
        }
        // Atomic on the same volume. Unsupported filesystems leave the old theme untouched.
        guard renamex_np(root.path, destination.path, UInt32(exists ? RENAME_SWAP : RENAME_EXCL)) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        return pack
    }
}
