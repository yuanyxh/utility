import SwiftUI

struct RSSSettingsView: View {
    @ObservedObject var model: SettingsModel
    let subpage: SettingsSubpage?
    let onOpen: (SettingsSubpage) -> Void

    @ViewBuilder
    var body: some View {
        switch subpage {
        case .rssFetch:
            fetchPage
        case .rssQuality:
            qualityPage
        case .rssFeeds:
            feedsPage
        default:
            rootPage
        }
    }

    private var rootPage: some View {
        Form {
            Section(L10n.Settings.groupRssDaily) {
                SettingsHint(L10n.Settings.hintRssDaily)
                SettingsToggle(
                    title: L10n.Settings.fieldRssDailyEnabled,
                    isOn: $model.config.rss.daily.enabled,
                )
                SettingsTextField(
                    title: L10n.Settings.fieldRssDailyCron,
                    text: $model.config.rss.daily.cron,
                    prompt: "0 10 * * *",
                    help: L10n.Settings.helpRssDailyCron,
                )
                SettingsPathField(
                    title: L10n.Settings.fieldRssOutputDir,
                    text: $model.config.rss.daily.outputDir,
                    chooseDirectory: true,
                    help: L10n.Settings.helpRssOutputDir,
                )
                SettingsToggle(
                    title: L10n.Settings.fieldRssMarkRead,
                    isOn: $model.config.rss.daily.markRead,
                    help: L10n.Settings.helpRssMarkRead,
                )
            }

            Section(L10n.Settings.groupMoreSettings) {
                ForEach(SettingsSubpage.rssPages, id: \.self) { page in
                    SettingsNavigationRow(title: page.title) {
                        onOpen(page)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private var fetchPage: some View {
        Form {
            Section(L10n.Settings.groupRssFetch) {
                SettingsIntField(
                    title: L10n.Settings.fieldRssMaxConcurrency,
                    value: $model.config.rss.daily.maxConcurrency,
                    help: L10n.Settings.helpRssMaxConcurrency,
                )
                SettingsIntField(
                    title: L10n.Settings.fieldRssArticleMaxChars,
                    value: $model.config.rss.daily.articleMaxChars,
                    help: L10n.Settings.helpRssArticleMaxChars,
                )
                SettingsIntField(
                    title: L10n.Settings.fieldRssPreviewChars,
                    value: $model.config.rss.daily.previewChars,
                    help: L10n.Settings.helpRssPreviewChars,
                )
                SettingsIntField(
                    title: L10n.Settings.fieldRssFilterBatch,
                    value: $model.config.rss.daily.filterBatch,
                    help: L10n.Settings.helpRssFilterBatch,
                )
                SettingsIntField(
                    title: L10n.Settings.fieldRssSummaryBatch,
                    value: $model.config.rss.daily.summaryBatch,
                    help: L10n.Settings.helpRssSummaryBatch,
                )
                SettingsIntField(
                    title: L10n.Settings.fieldMaxAgeDays,
                    value: $model.config.rss.daily.maxAgeDays,
                    help: L10n.Settings.helpRssMaxAgeDays,
                )
                SettingsIntField(
                    title: L10n.Settings.fieldRssMaxDigestLinks,
                    value: $model.config.rss.daily.maxDigestLinks,
                    help: L10n.Settings.helpRssMaxDigestLinks,
                )
                SettingsIntField(
                    title: L10n.Settings.fieldRssFetchTimeout,
                    value: $model.config.rss.daily.fetchTimeout,
                    help: L10n.Settings.helpRssFetchTimeout,
                )
                SettingsIntField(
                    title: L10n.Settings.fieldRssLlmTimeout,
                    value: $model.config.rss.daily.llmTimeout,
                    help: L10n.Settings.helpRssLlmTimeout,
                )
                SettingsStringList(
                    title: L10n.Settings.fieldRssFilterTypes,
                    items: $model.config.rss.daily.filterTypes,
                    help: L10n.Settings.helpRssFilterTypes,
                )
            }
        }
        .formStyle(.grouped)
    }

    private var qualityPage: some View {
        Form {
            Section(L10n.Settings.groupRssQuality) {
                SettingsHint(L10n.Settings.hintRssQuality)
                SettingsPicker(
                    title: L10n.Settings.fieldRssQualityProfile,
                    selection: $model.config.rss.daily.quality.profile,
                    help: L10n.Settings.helpRssQualityProfile,
                ) {
                    ForEach(model.qualityProfileOptions, id: \.self) { name in
                        Text(
                            name == "default"
                                ? L10n.Settings.optionDefaultProfile : name
                        ).tag(name)
                    }
                    let current = model.config.rss.daily.quality.profile
                    if !model.qualityProfileOptions.contains(current) {
                        Text(L10n.Settings.optionInvalid(value: current)).tag(current)
                    }
                }
                SettingsIntField(
                    title: L10n.Settings.fieldRssQualityThreshold,
                    value: $model.config.rss.daily.quality.threshold,
                    help: L10n.Settings.helpRssQualityThreshold,
                )
                SettingsIntField(
                    title: L10n.Settings.fieldRssQualityMaxChars,
                    value: $model.config.rss.daily.quality.maxChars,
                    help: L10n.Settings.helpRssQualityMaxChars,
                )
                SettingsIntField(
                    title: L10n.Settings.fieldRssQualityTimeout,
                    value: $model.config.rss.daily.quality.timeout,
                    help: L10n.Settings.helpRssQualityTimeout,
                )
                SettingsIntField(
                    title: L10n.Settings.fieldRssQualityBatchSize,
                    value: $model.config.rss.daily.quality.batchSize,
                    help: L10n.Settings.helpRssQualityBatchSize,
                )
                SettingsIntField(
                    title: L10n.Settings.fieldRssQualityMaxItems,
                    value: $model.config.rss.daily.quality.maxItems,
                    help: L10n.Settings.helpRssQualityMaxItems,
                )
                SettingsPicker(
                    title: L10n.Settings.fieldRssQualityOnError,
                    selection: $model.config.rss.daily.quality.onError,
                    help: L10n.Settings.helpRssQualityOnError,
                ) {
                    Text(L10n.Settings.optionKeep).tag("keep")
                    Text(L10n.Settings.optionFilter).tag("filter")
                    let current = model.config.rss.daily.quality.onError
                    if current != "keep", current != "filter" {
                        Text(L10n.Settings.optionInvalid(value: current)).tag(current)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private var feedsPage: some View {
        Form {
            Section(L10n.Settings.groupRssFeeds) {
                SettingsHint(L10n.Settings.hintRssFeeds)
                FeedsEditor(feeds: $model.config.rss.feeds)
            }
        }
        .formStyle(.grouped)
    }
}

private struct FeedsEditor: View {
    @Binding var feeds: [RSSFeedConfig]

    var body: some View {
        VStack(alignment: .leading, spacing: SettingsLayout.sectionSpacing) {
            if feeds.isEmpty {
                Text(L10n.Settings.emptyEntries)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            ForEach(feeds.indices, id: \.self) { index in
                FeedCard(
                    index: index,
                    feed: $feeds[index],
                    onDelete: { feeds.remove(at: index) },
                )
            }
            Button {
                feeds.append(RSSFeedConfig(name: "", url: "", tags: []))
            } label: {
                Label(L10n.Settings.addItem, systemImage: "plus")
            }
            .buttonStyle(.borderless)
        }
    }
}

private struct FeedCard: View {
    let index: Int
    @Binding var feed: RSSFeedConfig
    let onDelete: () -> Void

    private var title: String {
        let name = feed.name.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? "\(L10n.Settings.fieldFeedName) \(index + 1)" : name
    }

    var body: some View {
        SettingsCard(title: title, onDelete: onDelete) {
            SettingsTextField(
                title: L10n.Settings.fieldFeedName,
                text: $feed.name,
                help: L10n.Settings.helpFeedName,
            )
            SettingsTextField(
                title: L10n.Settings.fieldFeedURL,
                text: $feed.url,
                prompt: "https://example.com/feed.xml",
                help: L10n.Settings.helpFeedURL,
            )
            SettingsStringList(
                title: L10n.Settings.fieldFeedTags,
                items: $feed.tags,
                help: L10n.Settings.helpFeedTags,
            )
        }
    }
}
