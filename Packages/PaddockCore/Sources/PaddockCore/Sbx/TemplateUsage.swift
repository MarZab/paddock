import Foundation

/// One of sbx's template images on the Templates page (backlog doc UI, Templates), with what it
/// is for. sbx does not report which image a sandbox runs; since PAD-73.4 Paddock builds no images
/// of its own (sbx builds a project kit's itself), so what an image is comes from its name.
public struct TemplateRow: Sendable, Equatable, Identifiable {
    public enum Kind: Sendable, Equatable {
        /// An agent's image (`docker/sandbox-templates:`, sbx's own `sbx/`, Docker's `docker/sbx-kit-`):
        /// what sbx starts that agent's sandboxes from, downloaded again when needed.
        case agentTemplate
        /// `sbx-kit-src:<kit>-<hash>`: a local kit sbx built at a create, built again when needed.
        case kitBuild
        /// `library/sandbox-kit-assembled:<hash>-kit-<n>`: the image sbx assembles from an agent's
        /// image and a sandbox's kits, built again when needed.
        case kitAssembled
        /// `paddock/<name>:<hash>`: a project image from Paddock's own builds before PAD-73.4;
        /// nothing uses it any more.
        case oldProjectImage
        /// Anything else loaded into sbx.
        case other
    }

    public let template: SbxTemplate
    /// `repository:tag` without `docker.io/`, as `sbx template rm` takes it.
    public let name: String
    public let kind: Kind
    /// A kit build with a newer build of the same kit next to it: the kit changed since, so
    /// nothing will start from this one again.
    public var isOlderBuild = false

    public var id: String { name + "@" + template.id }

    /// What uses it, in a few words.
    public var usedBy: String {
        switch kind {
        case .agentTemplate: "new \(template.flavor ?? template.tag) sandboxes"
        case .kitBuild: isOlderBuild ? "nothing (an older build of this kit)" : "a local kit sbx built"
        case .kitAssembled: "a sandbox's kits assembled by sbx"
        case .oldProjectImage: "nothing (Paddock's earlier image builds)"
        case .other: "not known"
        }
    }

    /// What removing it means, for the confirmation.
    public var removalNote: String {
        switch kind {
        case .agentTemplate: "sbx downloads it again for new \(template.flavor ?? template.tag) sandboxes"
        case .kitBuild where isOlderBuild: "a newer build of the kit exists; nothing uses this one"
        case .kitBuild: "sbx builds the kit again at the next create that names it"
        case .kitAssembled: "sbx assembles it again at the next create that needs it"
        case .oldProjectImage: "nothing uses it"
        case .other: "Paddock does not know what uses it"
        }
    }

    var sortGroup: Int {
        switch kind {
        case .oldProjectImage: 0
        case .other: 1
        case .kitBuild: 2
        case .kitAssembled: 2
        case .agentTemplate: 3
        }
    }
}

public enum TemplateUsage {
    public static func rows(_ templates: [SbxTemplate]) -> [TemplateRow] {
        var built = templates.map { template in
            let name = Self.name(of: template)
            let kind: TemplateRow.Kind
            if name.hasPrefix("docker/sandbox-templates:") || name.hasPrefix("sbx/") || name.hasPrefix("docker/sbx-kit-") {
                kind = .agentTemplate
            } else if name.hasPrefix("library/sandbox-kit-assembled:") {
                kind = .kitAssembled
            } else if name.hasPrefix("sbx-kit-src:") {
                kind = .kitBuild
            } else if name.hasPrefix("paddock/") {
                kind = .oldProjectImage
            } else {
                kind = .other
            }
            return TemplateRow(template: template, name: name, kind: kind)
        }
        // A kit's tag is `<kit>-<hash>`: all but the newest build of a kit are older ones.
        let newest = Dictionary(grouping: built.indices.filter { built[$0].kind == .kitBuild }, by: { kitName(of: built[$0]) })
            .compactMapValues { $0.max { built[$0].template.createdAt < built[$1].template.createdAt } }
        for (_, index) in newest {
            for other in built.indices where other != index && built[other].kind == .kitBuild
                && kitName(of: built[other]) == kitName(of: built[index]) {
                built[other].isOlderBuild = true
            }
        }
        return built
        .sorted { ($0.sortGroup, $0.name) < ($1.sortGroup, $1.name) }
    }

    /// The kit of an `sbx-kit-src:<kit>-<hash>` image.
    static func kitName(of row: TemplateRow) -> String {
        let tag = row.template.tag
        guard let dash = tag.lastIndex(of: "-") else { return tag }
        return String(tag[..<dash])
    }

    /// `repository:tag` without `docker.io/`.
    static func name(of template: SbxTemplate) -> String {
        let repository = template.repository.hasPrefix("docker.io/") ? String(template.repository.dropFirst(10)) : template.repository
        return repository + ":" + template.tag
    }

    /// The bytes the rows take, for the page's total and the confirmation.
    public static func size(of rows: [TemplateRow]) -> Int64 {
        rows.reduce(0) { $0 + $1.template.size }
    }

    /// The removal confirmation lists this many images; the rest are summed up, so it fits the
    /// screen however many were chosen (PAD-80).
    public static let confirmationLimit = 8

    /// The images a removal confirmation names, and the ones it only counts.
    public static func confirmationList(_ rows: [TemplateRow], limit: Int = confirmationLimit) -> (named: [TemplateRow], more: [TemplateRow]) {
        // One summed-up line in place of a single image saves nothing.
        let shown = rows.count > limit + 1 ? limit : rows.count
        return (Array(rows.prefix(shown)), Array(rows.dropFirst(shown)))
    }

    /// `sbx template rm`: `--force` because sbx asks for confirmation on a terminal Paddock does
    /// not have (backlog doc UI, Templates); Paddock asked already.
    static func removeArguments(_ name: String) -> [String] {
        ["template", "rm", "--force", name]
    }
}

extension TemplateUsage {
    /// `sbx df` and `sbx template prune` as Paddock uses them need sbx 0.55 (`prune` is new there);
    /// an older sbx leaves the Templates page without them.
    public static let diskUsageVersion = SemanticVersion(0, 55, 0)

    /// `sbx template prune`: without `all`, the unused untagged and digest-only images; with it,
    /// unused tagged images and saved templates too. sbx keeps every image a sandbox uses.
    /// `--force` because sbx asks on a terminal Paddock does not have; Paddock asked already,
    /// with the dry run's list.
    static func pruneArguments(all: Bool, dryRun: Bool) -> [String] {
        ["template", "prune"] + (all ? ["--all"] : []) + (dryRun ? ["--dry-run", "--json"] : ["--force"])
    }
}

/// The images `sbx template prune` would remove, for the confirmation (backlog doc UI, Templates).
/// A candidate carries no size: it comes from the image of the same id in `sbx df`.
public struct UnusedImages: Sendable, Equatable {
    public struct Image: Sendable, Equatable, Identifiable {
        public let id: String
        /// `repository:tag` or `repository@sha256:<12 digits>`, without `docker.io/`.
        public let name: String
        /// What only this image holds (`sbx df`'s `unique_size`); nil when `sbx df` does not list it.
        public let size: Int64?
        public let createdAt: Date
    }

    /// With unused tagged images and saved templates (`--all`).
    public let all: Bool
    /// Largest first, so the confirmation names the ones that matter.
    public let images: [Image]

    /// About what the prune frees: layers the removed images share with each other are not counted.
    public var size: Int64 { Self.size(of: images) }

    public static func size(of images: [Image]) -> Int64 {
        images.reduce(0) { $0 + ($1.size ?? 0) }
    }

    public init(all: Bool, preview: SbxTemplatePrune, usage: SbxDiskUsage) {
        let sizes = Dictionary(usage.images.map { ($0.id, $0.uniqueSize) }, uniquingKeysWith: { first, _ in first })
        self.all = all
        images = preview.candidates
            .map { Image(id: $0.id, name: Self.shortName($0.name), size: sizes[$0.id], createdAt: $0.createdAt) }
            .sorted { ($0.size ?? 0, $1.name) > ($1.size ?? 0, $0.name) }
    }

    /// The images a confirmation names, and the ones it only counts (`TemplateUsage.confirmationLimit`).
    public func confirmationList(limit: Int = TemplateUsage.confirmationLimit) -> (named: [Image], more: [Image]) {
        let shown = images.count > limit + 1 ? limit : images.count
        return (Array(images.prefix(shown)), Array(images.dropFirst(shown)))
    }

    /// Without `docker.io/` (and `library/`), a digest cut to 12 digits.
    static func shortName(_ name: String) -> String {
        var short = name.hasPrefix("docker.io/") ? String(name.dropFirst(10)) : name
        if short.hasPrefix("library/") { short = String(short.dropFirst(8)) }
        guard let at = short.range(of: "@sha256:") else { return short }
        return String(short[..<at.upperBound]) + short[at.upperBound...].prefix(12)
    }
}

/// What `ProjectRunner.removeTemplates` did.
public struct TemplateRemoval: Sendable, Equatable {
    public struct Failure: Sendable, Equatable {
        public let name: String
        /// Refused by the fresh check, gone already, or sbx's error.
        public let reason: String
    }

    public var removed: [String] = []
    public var failed: [Failure] = []
}
