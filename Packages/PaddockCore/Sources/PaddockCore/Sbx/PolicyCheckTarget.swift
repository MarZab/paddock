import Foundation

/// What the operator typed to check on the Network page (backlog doc UI, Network): a host, a
/// host and port, or a URL, which sbx reduces to host and port itself. It goes into sbx's argv,
/// so it may not read as a flag or hold anything but one word.
public enum PolicyCheckTarget {
    public enum Problem: Error, Equatable, CustomStringConvertible {
        case empty
        case notOneWord
        case looksLikeAFlag
        case tooLong

        public var description: String {
            switch self {
            case .empty: "type a host, such as api.example.com or api.example.com:443"
            case .notOneWord: "a host has no spaces"
            case .looksLikeAFlag: "a host does not start with a dash"
            case .tooLong: "that is too long for a host"
            }
        }
    }

    public static let maximumLength = 2048

    public static func validated(_ text: String) throws(Problem) -> String {
        let target = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !target.isEmpty else { throw .empty }
        guard !target.unicodeScalars.contains(where: { CharacterSet.whitespacesAndNewlines.contains($0) || CharacterSet.controlCharacters.contains($0) }) else {
            throw .notOneWord
        }
        guard !target.hasPrefix("-") else { throw .looksLikeAFlag }
        guard target.utf8.count <= maximumLength else { throw .tooLong }
        return target
    }
}
