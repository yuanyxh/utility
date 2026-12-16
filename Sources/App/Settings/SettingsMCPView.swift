import SwiftUI

struct MCPSettingsView: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        Form {
            Section(L10n.Settings.groupMcp) {
                Toggle(L10n.Settings.fieldMcpEnabled, isOn: model.mcpBinding(\.enabled))
                    .settingsRow()
                SettingsIntField(
                    title: L10n.Settings.fieldMcpPort,
                    value: model.mcpBinding(\.port),
                )
                SettingsPathField(
                    title: L10n.Settings.fieldMcpQdrantPath,
                    text: model.mcpBinding(\.qdrantPath),
                    chooseDirectory: true,
                )
                SettingsPathField(
                    title: L10n.Settings.fieldMcpKnowledgeBasePath,
                    text: model.mcpBinding(\.knowledgeBasePath),
                    chooseDirectory: true,
                )
                SettingsPathField(
                    title: L10n.Settings.fieldMcpFastembedCacheDir,
                    text: model.mcpBinding(\.fastembedCacheDir),
                    chooseDirectory: true,
                )
                SettingsHint(L10n.Settings.hintDefaultPath)
                SettingsIntField(
                    title: L10n.Settings.fieldMcpMaxRestarts,
                    value: model.mcpBinding(\.maxRestarts),
                )
                SettingsIntField(
                    title: L10n.Settings.fieldMcpRestartDelay,
                    value: model.mcpBinding(\.restartDelayMs),
                )
                SettingsHint(L10n.Settings.hintRestartRequired)
            }

            Section(L10n.Settings.groupMcpNotes) {
                SettingsStringList(
                    title: L10n.Settings.fieldMcpNoteExcludeDirs,
                    items: model.mcpBinding(\.noteExcludeDirs),
                    prompt: "Private",
                )
                SettingsStringList(
                    title: L10n.Settings.fieldMcpNoteExtensions,
                    items: model.mcpBinding(\.noteExtensions),
                    prompt: "md",
                )
            }

            Section(L10n.Settings.groupMcpEmbedder) {
                SettingsTextField(
                    title: L10n.Settings.fieldMcpEmbedderModel,
                    text: model.mcpBinding(\.embedderModel),
                    prompt: "sentence-transformers/all-MiniLM-L6-v2",
                )
                SettingsIntField(
                    title: L10n.Settings.fieldMcpEmbedderIdleUnload,
                    value: model.mcpBinding(\.embedderIdleUnloadSeconds),
                )
            }

            Section(L10n.Settings.groupMcpMemory) {
                SettingsIntField(
                    title: L10n.Settings.fieldMcpHotRetentionDays,
                    value: model.mcpBinding(\.hotRetentionDays),
                )
                SettingsIntField(
                    title: L10n.Settings.fieldMcpArchiveDays,
                    value: model.mcpBinding(\.archiveDays),
                )
                SettingsIntField(
                    title: L10n.Settings.fieldMcpProtectImportance,
                    value: model.mcpBinding(\.memoryProtectImportance),
                )
                SettingsIntField(
                    title: L10n.Settings.fieldMcpMaxContentChars,
                    value: model.mcpBinding(\.memoryMaxContentChars),
                )
                SettingsIntField(
                    title: L10n.Settings.fieldMcpMaxSummaries,
                    value: model.mcpBinding(\.memoryMaxSummaries),
                )
                SettingsIntField(
                    title: L10n.Settings.fieldMcpMaxSummariesPerEpisode,
                    value: model.mcpBinding(\.memoryMaxSummariesPerEpisode),
                )
            }

            Section(L10n.Settings.groupMcpRanking) {
                SettingsDoubleField(
                    title: L10n.Settings.fieldMcpRankRecency,
                    value: model.mcpBinding(\.rankSignalRecency),
                )
                SettingsDoubleField(
                    title: L10n.Settings.fieldMcpRankAccess,
                    value: model.mcpBinding(\.rankSignalAccess),
                )
                SettingsDoubleField(
                    title: L10n.Settings.fieldMcpRankQuality,
                    value: model.mcpBinding(\.rankSignalQuality),
                )
            }

            Section(L10n.Settings.groupMcpNeuron) {
                Toggle(L10n.Settings.fieldNeuronEnabled, isOn: model.mcpBinding(\.neuron.enabled))
                    .settingsRow()
                Toggle(L10n.Settings.fieldNeuronBuild, isOn: model.mcpBinding(\.neuron.build))
                    .settingsRow()
                Toggle(
                    L10n.Settings.fieldNeuronMaintenance,
                    isOn: model.mcpBinding(\.neuron.maintenance),
                )
                .settingsRow()
                SettingsIntField(
                    title: L10n.Settings.fieldNeuronMaxDepth,
                    value: model.mcpBinding(\.neuron.maxDepth),
                )
                SettingsIntField(
                    title: L10n.Settings.fieldNeuronBeam,
                    value: model.mcpBinding(\.neuron.beam),
                )
                SettingsDoubleField(
                    title: L10n.Settings.fieldNeuronActivationFloor,
                    value: model.mcpBinding(\.neuron.activationFloor),
                )
                SettingsIntField(
                    title: L10n.Settings.fieldNeuronArchiveDays,
                    value: model.mcpBinding(\.neuron.archiveDays),
                )
                SettingsIntField(
                    title: L10n.Settings.fieldNeuronTrashDays,
                    value: model.mcpBinding(\.neuron.trashDays),
                )
                SettingsIntField(
                    title: L10n.Settings.fieldNeuronLlmPairs,
                    value: model.mcpBinding(\.neuron.llmPairs),
                )
                SettingsIntField(
                    title: L10n.Settings.fieldNeuronReviewConcurrency,
                    value: model.mcpBinding(\.neuron.reviewConcurrency),
                )
                SettingsIntField(
                    title: L10n.Settings.fieldNeuronOrphanSweep,
                    value: model.mcpBinding(\.neuron.orphanSweep),
                )
                SettingsIntField(
                    title: L10n.Settings.fieldNeuronOrphanLlmPairs,
                    value: model.mcpBinding(\.neuron.orphanLlmPairs),
                )
            }

            Section(L10n.Settings.groupMcpBrain) {
                Picker(
                    L10n.Settings.fieldBrainPairMode,
                    selection: model.mcpBinding(\.brain.pairMode),
                ) {
                    Text("v3").tag("v3")
                    Text("v2").tag("v2")
                    let current = model.config.mcp?.brain.pairMode ?? "v3"
                    if current != "v3", current != "v2" {
                        Text(current).tag(current)
                    }
                }
                .settingsRow()
                SettingsDoubleField(
                    title: L10n.Settings.fieldBrainSparseFloor,
                    value: model.mcpBinding(\.brain.sparseFloor),
                )
                Toggle(
                    L10n.Settings.fieldBrainAttractor,
                    isOn: model.mcpBinding(\.brain.attractor),
                )
                .settingsRow()
                Toggle(
                    L10n.Settings.fieldBrainForgetting,
                    isOn: model.mcpBinding(\.brain.forgetting),
                )
                .settingsRow()
                Toggle(L10n.Settings.fieldBrainBuffer, isOn: model.mcpBinding(\.brain.buffer))
                    .settingsRow()
                Toggle(L10n.Settings.fieldBrainReplay, isOn: model.mcpBinding(\.brain.replay))
                    .settingsRow()
                Toggle(
                    L10n.Settings.fieldBrainSemantic,
                    isOn: model.mcpBinding(\.brain.semantic),
                )
                .settingsRow()
                SettingsHint(L10n.Settings.hintBrainV3)
            }

            Section(L10n.Settings.groupMcpSummary) {
                Toggle(
                    L10n.Settings.fieldMcpSummaryEnabled,
                    isOn: model.mcpBinding(\.summaryEnabled),
                )
                .settingsRow()
                SettingsIntField(
                    title: L10n.Settings.fieldMcpSummaryHour,
                    value: model.mcpBinding(\.summaryHour),
                )
                SettingsStringList(
                    title: L10n.Settings.fieldMcpExcludeTags,
                    items: model.mcpBinding(\.excludeTags),
                    prompt: "consolidated",
                )
            }

            Section(L10n.Settings.groupMcpSynonyms) {
                SettingsMapEditor(
                    title: L10n.Settings.fieldMcpSynonyms,
                    map: model.mcpBinding(\.synonyms),
                )
                SettingsHint(L10n.Settings.hintIncremental)
            }

            Section(L10n.Settings.groupMcpToolDefaults) {
                SettingsToolDefaultsEditor(
                    title: L10n.Settings.fieldMcpToolDefaults,
                    defaults: model.mcpBinding(\.toolDefaults),
                )
                SettingsHint(L10n.Settings.hintIncremental)
            }
        }
        .formStyle(.grouped)
    }
}
