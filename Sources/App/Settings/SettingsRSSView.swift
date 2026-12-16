import SwiftUI

struct RSSSettingsView: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        Form {
            Section(L10n.Settings.groupRssFeeds) {
                FeedsEditor(feeds: $model.config.rss.feeds)
            }

            Section(L10n.Settings.groupRssDaily) {
                Toggle(
                    L10n.Settings.fieldRssDailyEnabled,
                    isOn: $model.config.rss.daily.enabled,
                )
                .settingsRow()
                SettingsTextField(
                    title: L10n.Settings.fieldRssDailyCron,
                    text: $model.config.rss.daily.cron,
                    prompt: "0 10 * * *",
                )
                SettingsPathField(
                    title: L10n.Settings.fieldRssOutputDir,
                    text: $model.config.rss.daily.outputDir,
                    chooseDirectory: true,
                )
                SettingsHint(L10n.Settings.hintRssOutputDir)
                Toggle(
                    L10n.Settings.fieldRssMarkRead,
                    isOn: $model.config.rss.daily.markRead,
                )
                .settingsRow()
                SettingsIntField(
                    title: L10n.Settings.fieldRssMaxConcurrency,
                    value: $model.config.rss.daily.maxConcurrency,
                )
                SettingsIntField(
                    title: L10n.Settings.fieldRssArticleMaxChars,
                    value: $model.config.rss.daily.articleMaxChars,
                )
                SettingsIntField(
                    title: L10n.Settings.fieldRssPreviewChars,
                    value: $model.config.rss.daily.previewChars,
                )
                SettingsIntField(
                    title: L10n.Settings.fieldRssFilterBatch,
                    value: $model.config.rss.daily.filterBatch,
                )
                SettingsIntField(
                    title: L10n.Settings.fieldRssSummaryBatch,
                    value: $model.config.rss.daily.summaryBatch,
                )
                SettingsIntField(
                    title: L10n.Settings.fieldMaxAgeDays,
                    value: $model.config.rss.daily.maxAgeDays,
                )
                SettingsIntField(
                    title: L10n.Settings.fieldRssMaxDigestLinks,
                    value: $model.config.rss.daily.maxDigestLinks,
                )
                SettingsIntField(
                    title: L10n.Settings.fieldRssFetchTimeout,
                    value: $model.config.rss.daily.fetchTimeout,
                )
                SettingsIntField(
                    title: L10n.Settings.fieldRssLlmTimeout,
                    value: $model.config.rss.daily.llmTimeout,
                )
                SettingsStringList(
                    title: L10n.Settings.fieldRssFilterTypes,
                    items: $model.config.rss.daily.filterTypes,
                )
            }

            Section(L10n.Settings.groupRssQuality) {
                SettingsTextField(
                    title: L10n.Settings.fieldRssQualityProfile,
                    text: $model.config.rss.daily.quality.profile,
                )
                SettingsIntField(
                    title: L10n.Settings.fieldRssQualityThreshold,
                    value: $model.config.rss.daily.quality.threshold,
                )
                SettingsIntField(
                    title: L10n.Settings.fieldRssQualityMaxChars,
                    value: $model.config.rss.daily.quality.maxChars,
                )
                SettingsIntField(
                    title: L10n.Settings.fieldRssQualityTimeout,
                    value: $model.config.rss.daily.quality.timeout,
                )
                SettingsIntField(
                    title: L10n.Settings.fieldRssQualityBatchSize,
                    value: $model.config.rss.daily.quality.batchSize,
                )
                SettingsIntField(
                    title: L10n.Settings.fieldRssQualityMaxItems,
                    value: $model.config.rss.daily.quality.maxItems,
                )
                Picker(
                    L10n.Settings.fieldRssQualityOnError,
                    selection: $model.config.rss.daily.quality.onError,
                ) {
                    Text(L10n.Settings.optionKeep).tag("keep")
                    Text(L10n.Settings.optionFilter).tag("filter")
                    let current = model.config.rss.daily.quality.onError
                    if current != "keep", current != "filter" {
                        Text(current).tag(current)
                    }
                }
                .settingsRow()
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
            SettingsTextField(title: L10n.Settings.fieldFeedName, text: $feed.name)
            SettingsTextField(
                title: L10n.Settings.fieldFeedURL,
                text: $feed.url,
                prompt: "https://example.com/feed.xml",
            )
            SettingsStringList(title: L10n.Settings.fieldFeedTags, items: $feed.tags)
        }
    }
}
