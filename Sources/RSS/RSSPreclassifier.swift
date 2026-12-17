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

    /// 形式类标签在阈值前硬否决；发布/声明/安全/过浅不独立否决
    var hardFilter: Bool {
        switch self {
        case .releaseAnnouncement, .institutionalStatement, .productLaunch,
            .securityRoundup, .shallow:
            false
        default:
            true
        }
    }

    private static let aliases: [String: RSSFilterType] = {
        var map: [String: RSSFilterType] = [:]
        for type in RSSFilterType.allCases {
            map[normalize(type.rawValue)] = type
            map[normalize(type.zhLabel)] = type
            map[normalize(type.enLabel)] = type
        }
        let extra: [(String, RSSFilterType)] = [
            ("内容过浅", .shallow), ("内容过时", .outdated), ("赞助", .advertisement),
            ("招聘", .advertisement), ("发版", .releaseAnnouncement),
            ("policy", .policyAdvocacy), ("statement", .institutionalStatement),
            ("podcast", .podcastEpisode), ("数据集", .datasetRelease),
        ]
        for (alias, type) in extra {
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

enum RSSPreclassifier {
    struct Result {
        let kind: String
        let types: [RSSFilterType]
    }

    private static let digestHosts = [
        "javascriptweekly.com", "nodeweekly.com", "react.statuscode.com",
        "aiweekly.co", "frontendfoc.us", "vueweekly.com", "bytes.dev",
        "tldr.tech", "goweekly.com", "rustweekly.com", "css-weekly.com",
        "statuscode.com", "newsletter",
    ]

    private static let digestHints = [
        "weekly", "newsletter", "digest", "roundup", "周刊", "周报", "早报",
        "速递", "汇总", "this week in", "today in", "react status", "frontend focus",
    ]

    private static let podcastHosts = [
        "podcasts.apple.com", "open.spotify.com", "spotify.com", "soundcloud.com",
        "buzzsprout.com", "transistor.fm", "podbean.com", "anchor.fm",
        "simplecast.com", "overcast.fm", "pocketcasts.com", "youtube.com",
        "youtu.be",
    ]

    private static let codeHosts = ["github.com", "gitlab.com"]

    private static let reservedRepoOwners: Set<String> = [
        "about", "collections", "explore", "features", "login", "marketplace",
        "orgs", "pricing", "search", "settings", "signup", "sponsors",
        "topics", "trending",
    ]

    static func classify(
        title: String,
        link: String,
        feed: String,
        now: Date = Date()
    ) -> Result {
        let kind = isDigest(title: title, link: link, feed: feed) ? "digest" : "article"
        let types = filterTypes(title: title, link: link, feed: feed, now: now)
        return Result(kind: kind, types: types)
    }

    static func isDigest(title: String, link: String, feed: String) -> Bool {
        let lowerLink = link.lowercased()
        let titleLower = title.lowercased()
        let feedLower = feed.lowercased()
        if lowerLink.contains("github.com/") || lowerLink.contains("gitlab.com/") {
            return false
        }
        if let host = URL(string: link)?.host?.lowercased() {
            if digestHosts.contains(where: { host == $0 || host.hasSuffix(".\($0)") }) {
                return true
            }
            let path = URL(string: link)?.path.lowercased() ?? ""
            if path.range(of: #"/issues?/\d+"#, options: .regularExpression) != nil {
                return true
            }
        }
        let hay = "\(titleLower) \(feedLower)"
        if hay.contains("github trending") { return false }
        if digestHints.contains(where: { hay.contains($0) }) { return true }
        if matches(#"\b(issue|vol\.?|volume)\s*#?\d+\b"#, titleLower) { return true }
        if feedLower.contains("weekly"), matches(#"#\d+"#, titleLower) { return true }
        return false
    }

    static func filterTypes(
        title: String,
        link: String,
        feed: String,
        now: Date = Date()
    ) -> [RSSFilterType] {
        var found: [RSSFilterType] = []
        func add(_ type: RSSFilterType) {
            if !found.contains(type) { found.append(type) }
        }
        let text = title.lowercased()
        let host = URL(string: link)?.host?.lowercased() ?? ""
        let path = URL(string: link)?.path.lowercased() ?? ""
        let hay = text

        if isPodcast(title: text, host: host, path: path, hay: hay) {
            add(.podcastEpisode)
        }
        if isRepoHomepage(host: host, path: path) {
            add(.toolShowcase)
        }
        if matches(
            #"\bhow i\b|\bi (built|made|spent|wrote|tried|left|quit|switched|migrated)\b|\bmy (setup|workflow|journey|experience|story)\b|个人叙事|个人经历|我的.{0,6}(经历|故事|实践|折腾)"#,
            hay
        ) {
            add(.personalNarrative)
        }
        if matches(
            #"\bby the numbers\b|\bsurvey (results|findings)\b|\bstatistics (show|report|overview)\b|纯统计|统计报告|数据概览|调查结果"#,
            hay
        ) {
            add(.statisticsOnly)
        }
        if matches(
            #"\breleased?\b.*\bv?\d+\.\d+|\bv?\d+\.\d+(\.\d+)?\s+(is\s+)?(released|out|now available)\b|\b(release notes|changelog)\b.*\bv?\d+\.\d+|\bv?\d+\.\d+.*\b(release notes|changelog)\b|版本发布|发版公告|发布 v?\d+\.\d+|现已发布"#,
            hay
        ) {
            add(.releaseAnnouncement)
        }
        if matches(
            #"\b(sponsored|advertisement|promo code|discount code|affiliate)\b|广告|赞助|推广码|优惠码|招聘"#,
            hay
        ) {
            add(.advertisement)
        }
        if matches(
            #"\bshow hn\b|\bi (built|made) (a|an) .*(tool|app|cli|library|plugin|extension|site|website)\b|\bintroducing\b.*\b(tool|cli|app|library|plugin|extension|sdk)\b|工具推荐|在线工具|工具展示|项目展示|开源工具推荐"#,
            hay
        ) {
            add(.toolShowcase)
        }
        if matches(
            #"\b(announcing|introducing|unveil(s|ed)?|launch(es|ed|ing)?)\b\s+(our\s+|the\s+|a\s+|new\s+)?[\w\-\s]{0,40}\b(model|llm|product|api|sdk|app|tool|library|framework|version|v\d+\.\d+|gpt|claude|gemini|llama|qwen)\b|\b(now available|general availability)\b|\bopen[- ]sourc(e|ed|ing)\b.*\b(release[sd]?|launch(es|ed)?|available|model|weights?|checkpoint|dataset|library|framework)\b|正式发布|正式推出|新品发布|产品发布|模型发布|开源发布"#,
            hay
        ) {
            add(.productLaunch)
        }
        if matches(
            #"\bopen letter\b|\bpetition\b|\bpolicy (brief|paper|proposal|recommendation|advocacy)\b|公开信|请愿|倡议书|政策建议|政策倡议|联署"#,
            hay
        ) {
            add(.policyAdvocacy)
        }
        if matches(
            #"\b(official|institutional|joint) statement\b|\bposition (paper|statement)\b|\bmanifesto\b|机构声明|联合声明|基金会声明|立场文件|声明公告"#,
            hay
        ) {
            add(.institutionalStatement)
        }
        if matches(
            #"\bsecurity (roundup|weekly|digest|bulletin|newsletter)\b|\b(security|vulnerability|cve) (updates?|patches?) (roundup|summary|digest)\b|\bsecurity updates? for (the )?(week|weekend|monday|tuesday|wednesday|thursday|friday|saturday|sunday|\d{4}-\d{2}-\d{2})\b|\broutine security\b|\bthis week in security\b|安全更新汇总|安全周报|安全简报|漏洞汇总|漏洞周报|例行安全更新"#,
            hay
        ) {
            add(.securityRoundup)
        }
        if matches(
            #"\b(new\s+)?datasets?\s+(release|released|launch|launched|available|open[- ]sourced)\b|\b(release[sd]?|publish(es)?|announce[sd]?)\b.*\b(dataset|benchmark)\b|数据集发布|数据集开源|数据集上线|新数据集|基准数据集发布"#,
            hay
        ) {
            add(.datasetRelease)
        }
        if matches(
            #"\bopinion roundup\b|\broundup of (opinions|views)\b|\bwhat (people|experts) are saying\b|\breactions? (to|from)\b|观点汇总|观点集锦|观点摘编|众说纷纭"#,
            hay
        ) {
            add(.opinionRoundup)
        }
        if isOutdated(title: title, link: link, now: now) {
            add(.outdated)
        }
        if matches(#"内容过浅|水文|凑字数|标题党"#, hay) {
            add(.shallow)
        }
        return found
    }

    private static func isRepoHomepage(host: String, path: String) -> Bool {
        guard codeHosts.contains(where: { host == $0 || host.hasSuffix(".\($0)") })
        else { return false }
        let parts = path.split(separator: "/").map(String.init)
        guard parts.count == 2 else { return false }
        return !reservedRepoOwners.contains(parts[0].lowercased())
    }

    private static func isPodcast(
        title: String,
        host: String,
        path: String,
        hay: String
    ) -> Bool {
        if podcastHosts.contains(where: { host == $0 || host.hasSuffix(".\($0)") }) {
            return true
        }
        if [".mp3", ".m4a", ".mp4", ".wav", ".ogg"].contains(where: { path.hasSuffix($0) }) {
            return true
        }
        return matches(
            #"\bpodcast (episode|show|ep\.?\s*\d+)\b|^\s*(podcast|播客)\b|\bepisode\s*#?\d+\b|\bep\.?\s*\d+\b|播客节目|节目单|单集"#,
            hay)
    }

    private static func isOutdated(title: String, link: String, now: Date = Date()) -> Bool {
        let currentYear = Calendar(identifier: .gregorian).component(.year, from: now)
        let cutoff = currentYear - 3
        let hay = "\(title) \(link)"
        guard let regex = try? NSRegularExpression(pattern: #"\b(20[0-2]\d)\b"#) else {
            return false
        }
        let range = NSRange(hay.startIndex..., in: hay)
        for match in regex.matches(in: hay, range: range) {
            guard let yearRange = Range(match.range(at: 1), in: hay),
                let year = Int(hay[yearRange])
            else { continue }
            if year <= cutoff { return true }
        }
        return false
    }

    private static func matches(_ pattern: String, _ text: String) -> Bool {
        text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }
}
