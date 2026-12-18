import Foundation

enum RSSFilterType: String, CaseIterable, Hashable {
    case personalNarrative = "personal_narrative"
    case statisticsOnly = "statistics_only"
    case releaseAnnouncement = "release_announcement"
    case advertisement = "advertisement"
    case toolShowcase = "tool_showcase"
    case duplicate = "duplicate"
    case outdated = "outdated"
    case shallow = "shallow"
    case policyAdvocacy = "policy_advocacy"
    case institutionalStatement = "institutional_statement"
    case productLaunch = "product_launch"
    case podcastEpisode = "podcast_episode"
    case securityRoundup = "security_roundup"
    case datasetRelease = "dataset_release"
    case opinionRoundup = "opinion_roundup"

    var zhLabel: String {
        switch self {
        case .personalNarrative: "个人叙事"
        case .statisticsOnly: "纯统计"
        case .releaseAnnouncement: "发版公告"
        case .advertisement: "广告"
        case .toolShowcase: "工具展示"
        case .duplicate: "重复"
        case .outdated: "过时"
        case .shallow: "过浅"
        case .policyAdvocacy: "政策倡议"
        case .institutionalStatement: "机构声明"
        case .productLaunch: "模型/产品发布"
        case .podcastEpisode: "播客节目单"
        case .securityRoundup: "例行安全更新汇总"
        case .datasetRelease: "数据集发布"
        case .opinionRoundup: "观点汇总"
        }
    }

    var enLabel: String {
        switch self {
        case .personalNarrative: "Personal narrative"
        case .statisticsOnly: "Pure statistics"
        case .releaseAnnouncement: "Release announcement"
        case .advertisement: "Advertisement"
        case .toolShowcase: "Tool showcase"
        case .duplicate: "Duplicate"
        case .outdated: "Outdated"
        case .shallow: "Shallow"
        case .policyAdvocacy: "Policy advocacy"
        case .institutionalStatement: "Institutional statement"
        case .productLaunch: "Model / product launch"
        case .podcastEpisode: "Podcast episode"
        case .securityRoundup: "Routine security roundup"
        case .datasetRelease: "Dataset release"
        case .opinionRoundup: "Opinion roundup"
        }
    }

    var label: String {
        switch self {
        case .personalNarrative: L10n.RSS.typePersonalNarrative
        case .statisticsOnly: L10n.RSS.typeStatisticsOnly
        case .releaseAnnouncement: L10n.RSS.typeReleaseAnnouncement
        case .advertisement: L10n.RSS.typeAdvertisement
        case .toolShowcase: L10n.RSS.typeToolShowcase
        case .duplicate: L10n.RSS.typeDuplicate
        case .outdated: L10n.RSS.typeOutdated
        case .shallow: L10n.RSS.typeShallow
        case .policyAdvocacy: L10n.RSS.typePolicyAdvocacy
        case .institutionalStatement: L10n.RSS.typeInstitutionalStatement
        case .productLaunch: L10n.RSS.typeProductLaunch
        case .podcastEpisode: L10n.RSS.typePodcastEpisode
        case .securityRoundup: L10n.RSS.typeSecurityRoundup
        case .datasetRelease: L10n.RSS.typeDatasetRelease
        case .opinionRoundup: L10n.RSS.typeOpinionRoundup
        }
    }

    private static let aliases: [String: RSSFilterType] = {
        var map: [String: RSSFilterType] = [:]
        for type in RSSFilterType.allCases {
            map[normalize(type.rawValue)] = type
            map[normalize(type.zhLabel)] = type
            map[normalize(type.enLabel)] = type
        }
        let legacy: [(String, RSSFilterType)] = [
            ("内容过浅", .shallow), ("内容过时", .outdated), ("赞助", .advertisement),
            ("招聘", .advertisement), ("发版", .releaseAnnouncement),
            ("policy", .policyAdvocacy), ("statement", .institutionalStatement),
            ("podcast", .podcastEpisode), ("数据集", .datasetRelease),
        ]
        for (alias, type) in legacy {
            map[normalize(alias)] = type
        }
        return map
    }()

    private static func normalize(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "／", with: "/")
    }

    static func resolve(_ raw: String) -> RSSFilterType? {
        aliases[normalize(raw)]
    }

    static func resolveSet(_ values: [String]) -> Set<RSSFilterType> {
        Set(values.compactMap(resolve))
    }

    static func matching(
        _ types: [String]?,
        configured: Set<RSSFilterType>
    ) -> [RSSFilterType] {
        guard !configured.isEmpty, let types else { return [] }
        var matched: [RSSFilterType] = []
        for raw in types {
            guard let type = resolve(raw), configured.contains(type), !matched.contains(type)
            else { continue }
            matched.append(type)
        }
        return matched
    }
}

/// Structural preclassification only; content-type judgments come from quality scoring.
enum RSSPreclassifier {
    struct Result {
        let kind: String
    }

    static func classify(title: String, link: String, feed: String) -> Result {
        Result(kind: isDigest(title: title, link: link, feed: feed) ? "digest" : "article")
    }

    static func isDigest(title: String, link: String, feed: String) -> Bool {
        let titleLower = title.lowercased()
        let feedLower = feed.lowercased()
        if let url = URL(string: link) {
            let path = url.path.lowercased()
            let parts = path.split(separator: "/").filter { !$0.isEmpty }
            if path.range(
                of: #"^/(issues?|editions?|archive|vol(?:ume)?)/\d+/?$"#,
                options: .regularExpression
            ) != nil {
                return true
            }
            if parts.count >= 4,
                parts.contains(where: { ["issues", "pull", "releases", "discussions"].contains(String($0)) })
            {
                return false
            }
            if parts.count == 2, !parts.contains(where: { Int($0) != nil }) {
                return false
            }
        }
        let hay = "\(titleLower) \(feedLower)"
        if matches(
            #"\b(weekly|newsletter|digest)\b|周刊|周报|新闻简报|电子报|this week in"#,
            hay)
        {
            return true
        }
        if matches(#"\b(issue|vol\.?|volume)\s*#?\d+\b"#, titleLower) { return true }
        if feedLower.contains("weekly"), matches(#"#\d+"#, titleLower) { return true }
        return false
    }

    private static func matches(_ pattern: String, _ text: String) -> Bool {
        text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }
}
