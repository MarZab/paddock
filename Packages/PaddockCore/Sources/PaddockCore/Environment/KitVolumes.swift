import Foundation

/// The volumes a sandbox's local kits declare (`volume@1`), checked against the ones sbx keeps for
/// its name before a create (PAD-174). sbx refuses `sbx create` when a kit asks for a different
/// size than a kept volume at the same path ("differs from the storage retained for sandbox ...",
/// capture:cli volume-changes, PAD-173), and Recreate removes the sandbox first: so Paddock
/// compares before it removes or creates anything.
public enum KitVolumes {
    /// One `volume@1` of a kit: its path in the sandbox, and size and mode as the kit wrote them
    /// (empty when unset; mode nil when the kit gave it as a YAML number, which sbx may read in
    /// another base, so it is not compared).
    public struct Declared: Sendable, Equatable {
        public let path: String
        public let size: String
        public let mode: String?

        public init(path: String, size: String = "", mode: String? = "") {
            self.path = path
            self.size = size
            self.mode = mode
        }
    }

    /// A kept volume the kit now asks for differently.
    public struct Conflict: Sendable, Equatable, CustomStringConvertible {
        public let path: String
        /// `size` or `mode`.
        public let field: String
        public let retained: String
        public let requested: String

        public var description: String {
            "the volume at \(path) is kept with \(field) \(Self.shown(retained)), and a kit now asks for \(Self.shown(requested))"
        }

        static func shown(_ value: String) -> String { value.isEmpty ? "none (sbx's default)" : value }
    }

    /// The kit's `volume@1` capabilities. A path that is not a plain string (a `${{ kit.env }}`
    /// reference) is left out: Paddock cannot tell where it lands.
    public static func declared(in descriptor: SbxKitDescriptor) -> [Declared] {
        descriptor.capabilities.compactMap { capability in
            guard SbxKitDescriptor.shortName(capability.type) == "volume@1",
                  case .object(let config)? = capability.config,
                  case .string(let path)? = config["path"], !path.contains("${{") else { return nil }
            let mode: String? = switch config["mode"] {
            case nil, .null?: ""
            case .string(let text)?: text
            default: nil
            }
            return Declared(path: path, size: text(config["size"]), mode: mode)
        }
    }

    /// The local kit's descriptor at `folder` (`<folder>/<name>.yaml`), when it reads as one.
    public static func descriptor(atFolder folder: String) -> SbxKitDescriptor? {
        let name = (folder as NSString).lastPathComponent
        guard folder.hasPrefix("/"), let data = FileManager.default.contents(atPath: "\(folder)/\(name).yaml") else { return nil }
        return try? SbxKitDescriptor.load(from: data)
    }

    /// Each declared volume whose kept one, at the same path, differs in size or mode. A path sbx
    /// keeps nothing for, and a kept volume no kit declares, are fine: sbx makes the one and keeps
    /// the other.
    public static func conflicts(_ declared: [Declared], retained: [SbxVolume]) -> [Conflict] {
        declared.flatMap { want -> [Conflict] in
            guard let kept = retained.first(where: { $0.path == want.path }) else { return [] }
            var found: [Conflict] = []
            if kept.size != want.size {
                found.append(Conflict(path: want.path, field: "size", retained: kept.size, requested: want.size))
            }
            if let mode = want.mode, kept.mode != mode {
                found.append(Conflict(path: want.path, field: "mode", retained: kept.mode, requested: mode))
            }
            return found
        }
    }

    /// Kept volumes no kit declares now: a recreate leaves them "not in the kit" (PAD-173), and only
    /// between its `sbx rm` and its create may they be removed (sbx refuses while the sandbox exists).
    public static func undeclared(_ declared: [Declared], retained: [SbxVolume]) -> [SbxVolume] {
        retained.filter { kept in !declared.contains { $0.path == kept.path } }
    }

    private static func text(_ value: JSONValue?) -> String {
        switch value {
        case nil, .null?: ""
        case .string(let text)?: text
        case .number(let number)?: number == number.rounded() && abs(number) < 1e15 ? String(Int(number)) : String(number)
        case let other?: String(describing: other)
        }
    }
}
