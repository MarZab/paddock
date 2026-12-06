import Foundation

/// The kit field's catalog kits go to the project's own `sbxenv.yaml`, so `sbx env run` gets them
/// too; custom kits go to paddock.yaml (`AppConfigFile.addKit`) (backlog doc Kits, Adding a kit).
/// The file is the project's and hand-edited, so the kit is inserted as text and everything else
/// stays as it is, comments too. The change counts like any edit: the operator confirms the file
/// again, and the sandbox gets the kit when it is created again.
public enum ProjectKitFile {
    public enum Problem: Error, Equatable, CustomStringConvertible {
        /// `kits:` is written in a form Paddock does not insert into (`kits: [a, b]` on one line, say).
        case kitsNotABlock
        /// The file does not read any more after the change (Paddock never writes that).
        case unreadable(String)
        /// The kit to change is not in the file (it changed since it was read).
        case noEntry(String)
        /// The file is not the one the operator was shown: something wrote it since it was read.
        case changed

        public var description: String {
            switch self {
            case .kitsNotABlock: "kits: in sbxenv.yaml is not a block list; add the kit by hand"
            case .unreadable(let problem): "sbxenv.yaml would not read after the change: \(problem)"
            case .noEntry(let source): "sbxenv.yaml has no kit \(source) to change"
            case .changed: "sbxenv.yaml changed while you were editing; open Edit Kits again to see it"
            }
        }
    }

    /// The reference a project file names for the kit field's `text`, when it is one of sbx's
    /// catalog kits: a contrib kit's name (`mise`) or a `docker.io/sbx/...` reference. Nil for
    /// anything else (a custom kit, for paddock.yaml).
    public static func catalogReference(_ text: String) -> String? {
        guard let (name, source) = try? Kit.parseInput(text) else { return nil }
        let reference = source ?? Kit.contribReference(name)
        return ProjectEnvironment.isCatalog(reference) ? reference : nil
    }

    /// What the project's own kit field adds for `text` (Edit Kits): one of sbx's catalog kits
    /// (`catalogReference`), or a folder inside the project as `./path` (checked, like any local
    /// kit, when the operator confirms the file). Nil for anything else, which goes to paddock.yaml.
    public static func projectReference(_ text: String) -> String? {
        let input = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let catalog = catalogReference(input) { return catalog }
        guard input.hasPrefix("./"), input.count > 2,
              !input.split(separator: "/").contains(".."),
              !input.unicodeScalars.contains(where: { CharacterSet.whitespacesAndNewlines.contains($0) || CharacterSet.controlCharacters.contains($0) })
        else { return nil }
        return input.hasSuffix("/") ? String(input.dropLast()) : input
    }

    /// Adds `reference` to the `sbxenv.yaml` in `folder`, unless it lists it already. Returns
    /// whether the file changed.
    @discardableResult
    public static func add(_ reference: String, folder: String) throws -> Bool {
        let path = folder + "/" + SbxEnvFile.fileName
        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        let file = try SbxEnvFile.load(from: data)
        guard !file.kits.contains(where: { $0.source == reference }) else { return false }
        let text = try inserting(reference, into: String(decoding: data, as: UTF8.self))
        do throws(SbxEnvFileError) {
            _ = try SbxEnvFile.load(from: Data(text.utf8))
        } catch {
            throw Problem.unreadable(error.description)
        }
        try Data(text.utf8).write(to: URL(fileURLWithPath: path), options: .atomic)
        return true
    }

    /// `text` with `- "reference"` at the end of its top-level `kits:` block list, indented like
    /// the entries there, or a new `kits:` block at the end. Lines are only added, never changed.
    static func inserting(_ reference: String, into text: String) throws(Problem) -> String {
        var lines = text.components(separatedBy: "\n")
        if lines.last == "" { lines.removeLast() }
        let isTopLevel = { (line: String) in
            guard let first = line.first else { return false }
            return first != " " && first != "\t" && first != "#"
        }
        let item = PaddockOverlay.quoted(reference)
        guard let kitsLine = lines.firstIndex(where: { $0.hasPrefix("kits:") }) else {
            if lines.last.map({ !$0.isEmpty }) ?? false { lines.append("") }
            lines += ["kits:", "  - \(item)"]
            return lines.joined(separator: "\n") + "\n"
        }
        let rest = lines[kitsLine].dropFirst("kits:".count).trimmingCharacters(in: .whitespaces)
        guard rest.isEmpty || rest.hasPrefix("#") else { throw .kitsNotABlock }
        // The block ends before the next top-level key; insert after its last indented line, with
        // the indentation of its first entry (a list may also sit at column 0 under its key).
        var end = kitsLine
        var indent: String?
        var index = kitsLine + 1
        while index < lines.count {
            let line = lines[index]
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("- ") || trimmed == "-" {
                if indent == nil { indent = String(line.prefix { $0 == " " }) }
            } else if isTopLevel(line) {
                break
            }
            if !trimmed.isEmpty, !trimmed.hasPrefix("#") { end = index }
            index += 1
        }
        lines.insert("\(indent ?? "  ")- \(item)", at: end + 1)
        return lines.joined(separator: "\n") + "\n"
    }

    // MARK: - Turning kits on and off, and upgrading them (backlog doc Kits, Project kits)

    /// One entry of the `kits:` block: a list item, or one Paddock turned off by commenting it
    /// out (`# - "docker.io/sbx/mise"`, the item's lines each with `# ` after their indentation),
    /// so the file still works with `sbx env run` and the operator sees what is off.
    public struct Entry: Sendable, Equatable {
        public var source: String
        public var enabled: Bool
        /// The item's lines, `start..<end`.
        var lines: Range<Int>
    }

    public enum Change: Sendable, Equatable {
        /// A kit to add at the end of `kits:` (or turn on, when it is there commented out).
        case add(String)
        case enable(String)
        case disable(String)
        /// Another build of the same kit (`KitUpdate.reference`).
        case replace(String, with: String)

        /// Whether the change brings in one of the project's own kits (a folder, added or turned
        /// on): its steps and hosts are the operator's to review in the confirmation sheet, so the
        /// file is not confirmed along (CLAUDE.md, Security rules). sbx's catalog kits, kits turned
        /// off, and upgrades are confirmed with the operator's own change.
        public var needsReview: Bool {
            switch self {
            case .add(let source), .enable(let source): !ProjectEnvironment.isCatalog(source)
            case .disable, .replace: false
            }
        }
    }

    /// The kit entries of `text`, on and off, in file order. Empty without a `kits:` block list.
    public static func entries(in text: String) -> [Entry] {
        entries(lines: lines(of: text))
    }

    /// `text` with `changes` made. A source listed more than once (on and off) is one kit: it is
    /// on when any entry is; turning it on uncomments the first entry only when none is on, turning
    /// it off comments out every entry that is on. Lines outside the entries changed stay as they are.
    static func applying(_ changes: [Change], to text: String) throws(Problem) -> String {
        var lines = lines(of: text)
        for change in changes {
            let entries = entries(lines: lines)
            switch change {
            case .add(let source):
                if let entry = entries.first(where: { $0.source == source }) {
                    if !entries.contains(where: { $0.source == source && $0.enabled }) {
                        for index in entry.lines { lines[index] = uncommented(lines[index]) }
                    }
                } else {
                    lines = Self.lines(of: try inserting(source, into: lines.joined(separator: "\n") + "\n"))
                }
            case .enable(let source):
                guard let entry = entries.first(where: { $0.source == source }) else { throw .noEntry(source) }
                guard !entries.contains(where: { $0.source == source && $0.enabled }) else { continue }
                for index in entry.lines { lines[index] = uncommented(lines[index]) }
            case .disable(let source):
                guard entries.contains(where: { $0.source == source }) else { throw .noEntry(source) }
                for entry in entries where entry.source == source && entry.enabled {
                    for index in entry.lines { lines[index] = commented(lines[index]) }
                }
            case .replace(let source, let reference):
                guard let entry = entries.first(where: { $0.source == source && $0.enabled }) else { throw .noEntry(source) }
                lines[entry.lines.lowerBound] = replacingValue(in: lines[entry.lines.lowerBound], with: PaddockOverlay.quoted(reference))
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// Makes `changes` in the `sbxenv.yaml` in `folder`, after checking the result still reads and
    /// lists exactly the kits it should. With `expecting`, the file must still be those bytes (the
    /// ones the operator saw; the sandbox can write the file), or nothing is written. Returns the
    /// bytes written, so the caller can tell that what it reads back is them.
    @discardableResult
    public static func apply(_ changes: [Change], folder: String, expecting: Data? = nil) throws -> Data {
        let path = folder + "/" + SbxEnvFile.fileName
        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        if let expecting, expecting != data { throw Problem.changed }
        let text = try applying(changes, to: String(decoding: data, as: UTF8.self))
        var expected = Self.kits(entries(in: String(decoding: data, as: UTF8.self)))
        for change in changes {
            switch change {
            case .add(let source):
                if let i = expected.firstIndex(where: { $0.source == source }) {
                    expected[i].enabled = true
                } else {
                    expected.append(Entry(source: source, enabled: true, lines: 0..<0))
                }
            case .enable(let source): if let i = expected.firstIndex(where: { $0.source == source }) { expected[i].enabled = true }
            case .disable(let source): if let i = expected.firstIndex(where: { $0.source == source }) { expected[i].enabled = false }
            case .replace(let source, let reference):
                if let i = expected.firstIndex(where: { $0.source == source && $0.enabled }) { expected[i].source = reference }
            }
        }
        let file: SbxEnvFile
        do throws(SbxEnvFileError) {
            file = try SbxEnvFile.load(from: Data(text.utf8))
        } catch {
            throw Problem.unreadable(error.description)
        }
        guard Set(file.kits.map(\.source)) == Set(expected.filter(\.enabled).map(\.source)) else {
            throw Problem.unreadable("its kits would be \(file.kits.map(\.source)), not \(expected.filter(\.enabled).map(\.source))")
        }
        try Data(text.utf8).write(to: URL(fileURLWithPath: path), options: .atomic)
        return Data(text.utf8)
    }

    /// One entry per source, in file order: on when any of its entries is (the sheet's rows).
    public static func kits(_ entries: [Entry]) -> [Entry] {
        var result: [Entry] = []
        for entry in entries {
            if let index = result.firstIndex(where: { $0.source == entry.source }) {
                result[index].enabled = result[index].enabled || entry.enabled
            } else {
                result.append(entry)
            }
        }
        return result
    }

    private static func lines(of text: String) -> [String] {
        var lines = text.components(separatedBy: "\n")
        if lines.last == "" { lines.removeLast() }
        return lines
    }

    private static func indentation(_ line: String) -> Int { line.prefix { $0 == " " }.count }

    /// The line without `# ` (or `#`) right after its indentation; nil when it is no comment.
    private static func uncommentedText(_ line: String) -> String? {
        let indent = String(line.prefix { $0 == " " })
        let rest = line.dropFirst(indent.count)
        guard rest.hasPrefix("#") else { return nil }
        let text = rest.dropFirst()
        return indent + (text.hasPrefix(" ") ? String(text.dropFirst()) : String(text))
    }

    private static func commented(_ line: String) -> String {
        guard !line.trimmingCharacters(in: .whitespaces).isEmpty else { return line }
        let indent = String(line.prefix { $0 == " " })
        return indent + "# " + line.dropFirst(indent.count)
    }

    private static func uncommented(_ line: String) -> String { uncommentedText(line) ?? line }

    /// The source of a list item's text (`- "x"`, `- x`, `- source: x`), or nil.
    private static func itemSource(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard trimmed.hasPrefix("- ") else { return nil }
        var value = trimmed.dropFirst(2).trimmingCharacters(in: .whitespaces)
        if value.hasPrefix("source:") { value = value.dropFirst("source:".count).trimmingCharacters(in: .whitespaces) }
        if let comment = value.range(of: " #") { value = String(value[..<comment.lowerBound]).trimmingCharacters(in: .whitespaces) }
        if value.count >= 2, let first = value.first, first == "\"" || first == "'", value.last == first {
            value = String(value.dropFirst().dropLast())
        }
        guard !value.isEmpty, !value.contains(" "), !value.hasPrefix("{"), !value.hasPrefix("[") else { return nil }
        return value
    }

    /// The item line with its source value replaced by `quoted`, keeping its `- `/`- source: ` and
    /// a trailing comment.
    private static func replacingValue(in line: String, with quoted: String) -> String {
        let indent = String(line.prefix { $0 == " " })
        var rest = line.dropFirst(indent.count).dropFirst(2).trimmingCharacters(in: .whitespaces)
        var prefix = indent + "- "
        if rest.hasPrefix("source:") {
            prefix += "source: "
            rest = rest.dropFirst("source:".count).trimmingCharacters(in: .whitespaces)
        }
        // The comment with all the spaces before it.
        var comment = ""
        if let hash = rest.range(of: " #") {
            var start = hash.lowerBound
            while start > rest.startIndex, rest[rest.index(before: start)] == " " { start = rest.index(before: start) }
            comment = String(rest[start...])
        }
        return prefix + quoted + comment
    }

    private static func entries(lines: [String]) -> [Entry] {
        guard let kitsLine = lines.firstIndex(where: { $0.hasPrefix("kits:") }) else { return [] }
        let rest = lines[kitsLine].dropFirst("kits:".count).trimmingCharacters(in: .whitespaces)
        guard rest.isEmpty || rest.hasPrefix("#") else { return [] }
        var entries: [Entry] = []
        var index = kitsLine + 1
        // The item indentation: the first item's, on or off.
        var itemIndent: Int?
        while index < lines.count {
            let line = lines[index]
            if let first = line.first, first != " ", first != "#", first != "-" { break }
            let enabledSource = itemSource(line)
            let disabledSource = uncommentedText(line).flatMap(itemSource)
            guard let source = enabledSource ?? disabledSource,
                  itemIndent == nil || indentation(line) == itemIndent else {
                index += 1
                continue
            }
            itemIndent = itemIndent ?? indentation(line)
            let enabled = enabledSource != nil
            // The item's other lines: more indented than its `-`, commented the same way.
            var end = index + 1
            while end < lines.count {
                let next = lines[end]
                if next.trimmingCharacters(in: .whitespaces).isEmpty { break }
                let isComment = uncommentedText(next) != nil
                guard isComment != enabled, indentation(next) > indentation(line) else { break }
                if !enabled, uncommentedText(next).flatMap(itemSource) != nil { break }
                end += 1
            }
            entries.append(Entry(source: source, enabled: enabled, lines: index..<end))
            index = end
        }
        return entries
    }
}
