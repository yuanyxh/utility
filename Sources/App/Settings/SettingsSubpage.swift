import SwiftUI

/// Second-level pages inside a long settings category. The sidebar stays flat;
/// each category root keeps its primary options and links here for the rest.
enum SettingsSubpage: Hashable, Identifiable {
    case proxyProviders
    case proxyPricing
    case proxyOutputFilter
    case proxyClientText
    case classifierAdapters
    case classifierRules
    case mcpEmbedding
    case mcpMemory
    case mcpBrain
    case mcpTools
    case rssFetch
    case rssQuality
    case rssFeeds
    case promptGroup(String)

    static let proxyPages: [SettingsSubpage] = [
        .proxyProviders,
        .proxyPricing,
        .proxyOutputFilter,
        .proxyClientText,
    ]
    static let classifierPages: [SettingsSubpage] = [
        .classifierAdapters,
        .classifierRules,
    ]
    static let mcpPages: [SettingsSubpage] = [
        .mcpEmbedding,
        .mcpMemory,
        .mcpBrain,
        .mcpTools,
    ]
    static let rssPages: [SettingsSubpage] = [
        .rssFetch,
        .rssQuality,
        .rssFeeds,
    ]

    /// Static subpages plus one prompt editor page per prompt group, used by
    /// `settings-check --render` to cover every level of the settings UI.
    static var renderable: [SettingsSubpage] {
        proxyPages + classifierPages + mcpPages + rssPages
            + PromptCatalog.shared.groupedEntries.map { .promptGroup($0.group.id) }
    }

    var id: String { slug }

    var category: SettingsCategory {
        switch self {
        case .proxyProviders, .proxyPricing, .proxyOutputFilter, .proxyClientText:
            .proxy
        case .classifierAdapters, .classifierRules:
            .classifier
        case .mcpEmbedding, .mcpMemory, .mcpBrain, .mcpTools:
            .mcp
        case .rssFetch, .rssQuality, .rssFeeds:
            .rss
        case .promptGroup:
            .prompts
        }
    }

    var title: String {
        switch self {
        case .proxyProviders: L10n.Settings.groupProxyProviders
        case .proxyPricing: L10n.Settings.groupProxyPricing
        case .proxyOutputFilter: L10n.Settings.groupProxyOutputFilter
        case .proxyClientText: L10n.Settings.groupProxyClientText
        case .classifierAdapters: L10n.Settings.subpageClassifierAdapters
        case .classifierRules: L10n.Settings.subpageClassifierRules
        case .mcpEmbedding: L10n.Settings.subpageMcpEmbedding
        case .mcpMemory: L10n.Settings.subpageMcpMemory
        case .mcpBrain: L10n.Settings.subpageMcpBrain
        case .mcpTools: L10n.Settings.subpageMcpTools
        case .rssFetch: L10n.Settings.groupRssFetch
        case .rssQuality: L10n.Settings.groupRssQuality
        case .rssFeeds: L10n.Settings.groupRssFeeds
        case .promptGroup(let id): Self.promptGroupTitle(id)
        }
    }

    var slug: String {
        switch self {
        case .proxyProviders: "proxy-providers"
        case .proxyPricing: "proxy-pricing"
        case .proxyOutputFilter: "proxy-output-filter"
        case .proxyClientText: "proxy-client-text"
        case .classifierAdapters: "classifier-adapters"
        case .classifierRules: "classifier-rules"
        case .mcpEmbedding: "mcp-embedding"
        case .mcpMemory: "mcp-memory"
        case .mcpBrain: "mcp-brain"
        case .mcpTools: "mcp-tools"
        case .rssFetch: "rss-fetch"
        case .rssQuality: "rss-quality"
        case .rssFeeds: "rss-feeds"
        case .promptGroup(let id): "prompts-\(Self.safeSlug(id))"
        }
    }

    private static func promptGroupTitle(_ id: String) -> String {
        let group =
            PromptCatalog.knownGroups.first { $0.id == id }
            ?? PromptGroup(id: id, order: 900, runtime: .gateway)
        return PromptCatalog.localizedGroupTitle(group)
    }

    private static func safeSlug(_ id: String) -> String {
        id.map { character in
            character.isLetter || character.isNumber || character == "_" || character == "-"
                ? String(character) : "_"
        }.joined()
    }
}

struct SettingsSubpageScaffold<Content: View>: View {
    let categoryTitle: String
    let title: String
    let onBack: () -> Void
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button(action: onBack) {
                    Label(L10n.Settings.back, systemImage: "chevron.left")
                }
                .buttonStyle(.borderless)
                Divider()
                    .frame(height: 14)
                Text(categoryTitle)
                    .foregroundStyle(.secondary)
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                Text(title)
                    .font(.headline)
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            Divider()
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

struct SettingsNavigationRow: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(title)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .settingsRow()
    }
}
