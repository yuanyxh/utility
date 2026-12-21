import Foundation

/// One entry from the gateway-exported `prompts.json` contract.
struct PromptCatalogEntry: Codable, Equatable {
    let key: String
    let group: String
    let placeholders: [String]
    let jsonKeys: [String]
    let languages: [String]

    enum CodingKeys: String, CodingKey {
        case key, group, placeholders, languages
        case jsonKeys = "json_keys"
    }
}

private struct PromptContract: Codable {
    let contractVersion: Int
    let prompts: [PromptCatalogEntry]

    enum CodingKeys: String, CodingKey {
        case prompts
        case contractVersion = "contract_version"
    }
}

struct PromptGroup: Equatable {
    enum Runtime: String {
        case swift
        case gateway
    }

    let id: String
    let order: Int
    let runtime: Runtime
}

enum PromptValidationIssue: Equatable {
    case empty
    case tooLarge(bytes: Int)
    case missingPlaceholder(String)
    case undeclaredPlaceholder(String)
    case missingJSONKey(String)
    case unknownFeature(String)
    case invalidOverrideFile

    var message: String {
        switch self {
        case .empty: L10n.Settings.promptIssueEmpty
        case .tooLarge(let bytes):
            L10n.Settings.promptIssueTooLarge(bytes: String(bytes))
        case .missingPlaceholder(let name):
            L10n.Settings.promptIssueMissingPlaceholder(name: name)
        case .undeclaredPlaceholder(let name):
            L10n.Settings.promptIssueUndeclaredPlaceholder(name: name)
        case .missingJSONKey(let key):
            L10n.Settings.promptIssueMissingJsonKey(key: key)
        case .unknownFeature(let feature):
            L10n.Settings.promptIssueUnknownFeature(feature: feature)
        case .invalidOverrideFile:
            L10n.Settings.promptIssueInvalidOverride
        }
    }
}

/// Prompt catalog loaded from `Gateway/prompts.json` (development: sibling `agent-gateway/contracts/`).
final class PromptCatalog {
    static let shared = PromptCatalog(entries: PromptCatalog.loadFromContract())

    static let maxBodyBytes = 256 * 1024
    static let placeholderRegex = try? NSRegularExpression(
        pattern: #"\{([a-zA-Z_][a-zA-Z0-9_]*)\}"#
    )

    static let knownGroups: [PromptGroup] = [
        PromptGroup(id: "translation", order: 10, runtime: .swift),
        PromptGroup(id: "rss", order: 20, runtime: .swift),
        PromptGroup(id: "memory_summary", order: 30, runtime: .gateway),
        PromptGroup(id: "memory_brain", order: 40, runtime: .gateway),
        PromptGroup(id: "quality", order: 50, runtime: .gateway),
    ]

    let entries: [PromptCatalogEntry]
    private let byKey: [String: PromptCatalogEntry]

    init(entries: [PromptCatalogEntry]) {
        self.entries = entries
        byKey = Dictionary(uniqueKeysWithValues: entries.map { ($0.key, $0) })
    }

    func entry(for key: String) -> PromptCatalogEntry? {
        byKey[key]
    }

    static func runtime(for group: PromptGroup) -> PromptGroup.Runtime {
        knownGroups.first(where: { $0.id == group.id })?.runtime ?? .gateway
    }

    /// Known groups in display order, then any unknown contract groups sorted by id (never hidden).
    var groupedEntries: [(group: PromptGroup, entries: [PromptCatalogEntry])] {
        var buckets: [String: [PromptCatalogEntry]] = [:]
        for entry in entries {
            buckets[entry.group, default: []].append(entry)
        }
        var groups = Self.knownGroups.filter { buckets[$0.id] != nil }
        let known = Set(Self.knownGroups.map(\.id))
        let extra = buckets.keys.filter { !known.contains($0) }.sorted().map {
            PromptGroup(id: $0, order: 900, runtime: .gateway)
        }
        groups.append(contentsOf: extra)
        return groups.map { group in
            let items = (buckets[group.id] ?? []).sorted { $0.key < $1.key }
            return (group, items)
        }
    }

    func validate(feature: String, body: String) -> [PromptValidationIssue] {
        guard let entry = byKey[feature] else {
            return [.unknownFeature(feature)]
        }
        var issues: [PromptValidationIssue] = []
        if body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            issues.append(.empty)
        }
        let bytes = body.utf8.count
        if bytes > Self.maxBodyBytes {
            issues.append(.tooLarge(bytes: bytes))
        }
        let actual = Self.placeholders(in: body)
        for name in entry.placeholders where !actual.contains(name) {
            issues.append(.missingPlaceholder(name))
        }
        for name in actual where !entry.placeholders.contains(name) {
            issues.append(.undeclaredPlaceholder(name))
        }
        for key in entry.jsonKeys where !body.contains("\"\(key)\"") {
            issues.append(.missingJSONKey(key))
        }
        return issues
    }

    static func placeholders(in text: String) -> [String] {
        guard let regex = placeholderRegex else { return [] }
        let ns = text as NSString
        var seen: [String] = []
        for match in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            let name = ns.substring(with: match.range(at: 1))
            if !seen.contains(name) { seen.append(name) }
        }
        return seen
    }

    static func localizedGroupTitle(_ group: PromptGroup) -> String {
        switch group.id {
        case "translation": L10n.Settings.promptGroupTranslation
        case "rss": L10n.Settings.promptGroupRss
        case "memory_summary": L10n.Settings.promptGroupMemorySummary
        case "memory_brain": L10n.Settings.promptGroupMemoryBrain
        case "quality": L10n.Settings.promptGroupQuality
        case "other": L10n.Settings.promptGroupOther
        default: group.id
        }
    }

    static func localizedName(for key: String) -> String {
        switch key {
        case "translate": L10n.Settings.promptNameTranslate
        case "translate_auto": L10n.Settings.promptNameTranslateAuto
        case "rss_digest": L10n.Settings.promptNameRssDigest
        case "rss_summary": L10n.Settings.promptNameRssSummary
        case "rss_titles": L10n.Settings.promptNameRssTitles
        case "aggregate": L10n.Settings.promptNameAggregate
        case "merge_cross_batch": L10n.Settings.promptNameMergeCrossBatch
        case "extract_keywords": L10n.Settings.promptNameExtractKeywords
        case "decide_merge": L10n.Settings.promptNameDecideMerge
        case "gen_new": L10n.Settings.promptNameGenNew
        case "gen_merge": L10n.Settings.promptNameGenMerge
        case "extract_rules": L10n.Settings.promptNameExtractRules
        case "prune_rules": L10n.Settings.promptNamePruneRules
        case "quality_judge": L10n.Settings.promptNameQualityJudge
        case "quality_judge_user": L10n.Settings.promptNameQualityJudgeUser
        case "entity_extract": L10n.Settings.promptNameEntityExtract
        case "fact_classify": L10n.Settings.promptNameFactClassify
        case "entity_merge": L10n.Settings.promptNameEntityMerge
        case "contradiction": L10n.Settings.promptNameContradiction
        case "consolidate": L10n.Settings.promptNameConsolidate
        case "neuron_link": L10n.Settings.promptNameNeuronLink
        case "replay_sequence": L10n.Settings.promptNameReplaySequence
        case "anchor_relevance": L10n.Settings.promptNameAnchorRelevance
        case "anchor_validate": L10n.Settings.promptNameAnchorValidate
        case "quality_score": L10n.Settings.promptNameQualityScore
        default: key
        }
    }

    private static func loadFromContract() -> [PromptCatalogEntry] {
        guard let path = GatewayResources.contractPath(named: "prompts.json") else {
            debugLog("[PromptCatalog] prompts.json not found")
            return []
        }
        guard let data = FileManager.default.contents(atPath: path) else {
            debugLog("[PromptCatalog] cannot read \(path)")
            return []
        }
        do {
            let contract = try JSONDecoder().decode(PromptContract.self, from: data)
            guard contract.contractVersion == ProtocolConventions.contractVersion else {
                debugLog("[PromptCatalog] contract_version mismatch at \(path)")
                return []
            }
            debugLog("[PromptCatalog] loaded \(contract.prompts.count) entries from \(path)")
            return contract.prompts
        } catch {
            debugLog("[PromptCatalog] decode failed \(path): \(error)")
            return []
        }
    }
}
