import Foundation

/// Adds or removes one `volume@1` in a project's own kit file (PAD-173), as text: every other line
/// stays as the operator wrote it, comments too. The result is parsed again, and only that one
/// capability may differ from the file before; anything else refuses the edit. sbx makes a local
/// volume only from a kit's `volume@1` at create (`sbx volume create` is cloud-only), so this is
/// how the operator adds one; the kit's fingerprint changes, the operator confirms it in the usual
/// sheet, and a recreate makes the volume.
public enum KitFileEdit {
    /// A volume the operator asks for, checked (`validated`).
    public struct Volume: Sendable, Equatable {
        public let path: String
        /// Bytes, as sbx 0.57 takes it ("64Mi" fails the create, PAD-172).
        public let size: String
        /// Four octal digits, or empty for sbx's default.
        public let mode: String

        public var declared: KitVolumes.Declared { .init(path: path, size: size, mode: mode) }
    }

    public enum Problem: Error, Equatable, CustomStringConvertible {
        case path(String)
        case size(String)
        case mode(String)
        case overlaps(String)
        /// The file is not one this edit can change safely; the operator edits it by hand.
        case notEditable(String)
        case notFound(String)

        public var description: String {
            switch self {
            case .path(let why), .size(let why), .mode(let why), .notEditable(let why): why
            case .overlaps(let other): "it overlaps \(other)"
            case .notFound(let path): "the kit declares no volume at \(path)"
            }
        }
    }

    /// Where a volume may go: inside the agent's home or a data folder, never over the system's own.
    public static let allowedRoots = ["/home/agent", "/data", "/srv", "/opt", "/var/cache", "/var/lib"]
    /// sizes in MiB: 1 MiB to 1 TiB
    public static let sizeRange = 1...1_048_576
    static let pathCharacters = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-@+/")

    /// Checks what the operator typed. `taken`: paths the volume may not be, contain, or sit in
    /// (the kits' other volumes, the folders sbx mounts).
    public static func validated(path text: String, sizeMiB: String, mode modeText: String, taken: [String]) throws(Problem) -> Volume {
        let path = text.trimmingCharacters(in: .whitespaces)
        guard path.hasPrefix("/") else { throw .path("the path in the sandbox starts with /") }
        guard path.unicodeScalars.allSatisfy(pathCharacters.contains) else {
            throw .path("use letters, digits, and . _ - @ + in the path")
        }
        let parts = path.split(separator: "/", omittingEmptySubsequences: false).dropFirst()
        guard !parts.isEmpty, parts.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }) else {
            throw .path("the path has an empty, . or .. part, or ends with /")
        }
        guard path == "/data" || allowedRoots.contains(where: { path.hasPrefix($0 + "/") }) else {
            throw .path("put it inside " + allowedRoots.joined(separator: ", "))
        }
        if let other = taken.first(where: { overlaps(path, $0) }) { throw .overlaps(other) }

        guard let mib = Int(sizeMiB.trimmingCharacters(in: .whitespaces)), sizeRange.contains(mib) else {
            throw .size("the size is a whole number of MiB from \(sizeRange.lowerBound) to \(sizeRange.upperBound)")
        }
        let mode = modeText.trimmingCharacters(in: .whitespaces)
        guard mode.isEmpty || mode.range(of: "^0?[0-7]{3}$", options: .regularExpression) != nil else {
            throw .mode("the mode is three octal digits, such as 700 or 0755, or empty")
        }
        return Volume(path: path, size: String(mib * 1_048_576), mode: mode.isEmpty ? "" : "0" + mode.suffix(3))
    }

    static func overlaps(_ one: String, _ other: String) -> Bool {
        one == other || one.hasPrefix(other + "/") || other.hasPrefix(one + "/")
    }

    // MARK: - Editing

    public static func adding(_ volume: Volume, to text: String) throws(Problem) -> String {
        let before = try descriptor(text)
        var lines = text.components(separatedBy: "\n")
        if let header = headerIndex(lines) {
            let rest = afterKey(lines[header])
            if rest.hasPrefix("[]") {
                lines[header] = "capabilities:"
                lines.insert(contentsOf: entry(volume, indent: "  "), at: header + 1)
            } else if rest.isEmpty {
                let block = blockRange(lines, header: header)
                let indent = itemIndent(lines, block: block) ?? "  "
                lines.insert(contentsOf: entry(volume, indent: indent), at: block.upperBound)
            } else {
                throw .notEditable("its capabilities are written on one line; add the volume by hand")
            }
        } else {
            if lines.last == "" { lines.removeLast() }
            lines += ["", "capabilities:"] + entry(volume, indent: "  ") + [""]
        }
        let result = lines.joined(separator: "\n")
        let after = try descriptor(result)
        guard after.capabilities == before.capabilities + [capability(volume)], sameOtherKeys(text, result) else {
            throw .notEditable("Paddock could not add it without changing more than the volume; add it by hand")
        }
        return result
    }

    public static func removing(volumeAt path: String, from text: String) throws(Problem) -> String {
        let before = try descriptor(text)
        guard let index = before.capabilities.firstIndex(where: { isVolume($0, at: path) }) else { throw .notFound(path) }
        var lines = text.components(separatedBy: "\n")
        guard let header = headerIndex(lines), afterKey(lines[header]).isEmpty else {
            throw .notEditable("its capabilities are not a list Paddock can edit; remove the volume by hand")
        }
        let block = blockRange(lines, header: header)
        guard let indent = itemIndent(lines, block: block) else { throw .notFound(path) }
        let starts = block.filter { lines[$0].hasPrefix(indent + "- ") }
        guard starts.count == before.capabilities.count else {
            throw .notEditable("Paddock could not tell its capabilities apart; remove the volume by hand")
        }
        let start = starts[index]
        let end = index + 1 < starts.count ? starts[index + 1] : block.upperBound
        lines.removeSubrange(start..<end)
        if starts.count == 1 { lines[header] = "capabilities: []" }
        let result = lines.joined(separator: "\n")
        var expected = before.capabilities
        expected.remove(at: index)
        guard try descriptor(result).capabilities == expected, sameOtherKeys(text, result) else {
            throw .notEditable("Paddock could not remove it without changing more than the volume; remove it by hand")
        }
        return result
    }

    static func isVolume(_ capability: SbxKitDescriptor.Capability, at path: String) -> Bool {
        guard SbxKitDescriptor.shortName(capability.type) == "volume@1", case .object(let config)? = capability.config,
              case .string(let value)? = config["path"] else { return false }
        return value == path
    }

    static func capability(_ volume: Volume) -> SbxKitDescriptor.Capability {
        var config: [String: JSONValue] = ["path": .string(volume.path), "size": .string(volume.size)]
        if !volume.mode.isEmpty { config["mode"] = .string(volume.mode) }
        return .init(type: SbxKitDescriptor.capabilityPrefix + "volume@1", config: .object(config))
    }

    static func entry(_ volume: Volume, indent: String) -> [String] {
        var lines = ["\(indent)- type: com.docker.sandbox/volume@1", "\(indent)  config:",
                     "\(indent)    path: \"\(volume.path)\"", "\(indent)    size: \"\(volume.size)\""]
        if !volume.mode.isEmpty { lines.append("\(indent)    mode: \"\(volume.mode)\"") }
        return lines
    }

    static func descriptor(_ text: String) throws(Problem) -> SbxKitDescriptor {
        do {
            return try SbxKitDescriptor.load(from: Data(text.utf8))
        } catch {
            throw .notEditable("the kit file does not read: \(error.description)")
        }
    }

    /// Everything but `capabilities` reads the same before and after.
    static func sameOtherKeys(_ before: String, _ after: String) -> Bool {
        guard case .object(var one)? = try? YAMLCoding.value(fromYAML: Data(before.utf8)),
              case .object(var two)? = try? YAMLCoding.value(fromYAML: Data(after.utf8)) else { return false }
        one["capabilities"] = nil
        two["capabilities"] = nil
        return one == two
    }

    /// The top-level `capabilities:` line.
    static func headerIndex(_ lines: [String]) -> Int? {
        lines.firstIndex { $0.hasPrefix("capabilities:") }
    }

    /// What follows `capabilities:` on its line, without a comment.
    static func afterKey(_ line: String) -> String {
        let rest = line.dropFirst("capabilities:".count)
        let code = rest.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).first ?? ""
        return code.trimmingCharacters(in: .whitespaces)
    }

    /// The lines of the block list under the header: indented or `-` lines, up to the last one
    /// (blank lines and comments after it belong to what follows).
    static func blockRange(_ lines: [String], header: Int) -> Range<Int> {
        var last = header
        var index = header + 1
        while index < lines.count {
            let line = lines[index]
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("#") {
                index += 1
                continue
            }
            guard line.hasPrefix(" ") || line.hasPrefix("\t") || line.hasPrefix("-") else { break }
            last = index
            index += 1
        }
        return (header + 1)..<(last + 1)
    }

    /// The indent of the block's items (`  ` before `- type:`).
    static func itemIndent(_ lines: [String], block: Range<Int>) -> String? {
        for index in block {
            let line = lines[index]
            let indent = String(line.prefix { $0 == " " })
            if line.dropFirst(indent.count).hasPrefix("- ") { return indent }
        }
        return nil
    }

    // MARK: - Which file

    /// The project's own kit file Paddock edits: the one Paddock wrote (`SandboxFiles.kitPath`),
    /// else the first local kit; nil when the confirmed file names none.
    public static func kitFile(_ environment: ProjectEnvironment, project: String) -> String? {
        let folders = environment.kits.compactMap { kit -> String? in
            if case .local(let folder) = kit.origin, kit.descriptor != nil { return folder }
            return nil
        }
        let preferred = environment.folder + "/" + SandboxFiles.kitPath(for: project)
        guard let folder = folders.first(where: { $0 == preferred }) ?? folders.first else { return nil }
        return folder + "/" + (folder as NSString).lastPathComponent + ".yaml"
    }
}
