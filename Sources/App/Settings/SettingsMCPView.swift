import SwiftUI

struct MCPSettingsView: View {
    @ObservedObject var model: SettingsModel
    let subpage: SettingsSubpage?
    let onOpen: (SettingsSubpage) -> Void

    @ViewBuilder
    var body: some View {
        switch subpage {
        case .mcpEmbedding:
            embeddingPage
        case .mcpMemory:
            memoryPage
        case .mcpBrain:
            brainPage
        case .mcpTools:
            toolsPage
        default:
            rootPage
        }
    }

    private var rootPage: some View {
        Form {
            Section(L10n.Settings.groupMcp) {
                SettingsHint(L10n.Settings.hintMcpService)
                SettingsToggle(
                    title: L10n.Settings.fieldMcpEnabled,
                    isOn: model.mcpBinding(\.enabled),
                )
                SettingsIntField(
                    title: L10n.Settings.fieldMcpPort,
                    value: model.mcpBinding(\.port),
                    help: L10n.Settings.helpMcpPort,
                )
                SettingsPathField(
                    title: L10n.Settings.fieldMcpQdrantPath,
                    text: model.mcpBinding(\.qdrantPath),
                    chooseDirectory: true,
                    help: L10n.Settings.helpMcpQdrantPath,
                )
                SettingsPathField(
                    title: L10n.Settings.fieldMcpKnowledgeBasePath,
                    text: model.mcpBinding(\.knowledgeBasePath),
                    chooseDirectory: true,
                    help: L10n.Settings.helpMcpKnowledgeBasePath,
                )
                SettingsIntField(
                    title: L10n.Settings.fieldMcpMaxRestarts,
                    value: model.mcpBinding(\.maxRestarts),
                    help: L10n.Settings.helpMcpMaxRestarts,
                )
                SettingsIntField(
                    title: L10n.Settings.fieldMcpRestartDelay,
                    value: model.mcpBinding(\.restartDelayMs),
                    help: L10n.Settings.helpMcpRestartDelay,
                )
                SettingsHint(L10n.Settings.hintRestartRequired)
            }

            Section(L10n.Settings.groupMcpNotes) {
                SettingsHint(L10n.Settings.hintMcpNotes)
                SettingsStringList(
                    title: L10n.Settings.fieldMcpNoteExcludeDirs,
                    items: model.mcpBinding(\.noteExcludeDirs),
                    prompt: "Private",
                    help: L10n.Settings.helpMcpNoteExcludeDirs,
                )
                SettingsStringList(
                    title: L10n.Settings.fieldMcpNoteExtensions,
                    items: model.mcpBinding(\.noteExtensions),
                    prompt: "md",
                    help: L10n.Settings.helpMcpNoteExtensions,
                )
            }

            Section(L10n.Settings.groupMoreSettings) {
                ForEach(SettingsSubpage.mcpPages, id: \.self) { page in
                    SettingsNavigationRow(title: page.title) {
                        onOpen(page)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private var embeddingPage: some View {
        Form {
            Section(L10n.Settings.groupMcpEmbedder) {
                SettingsHint(L10n.Settings.hintMcpEmbedder)
                SettingsTextField(
                    title: L10n.Settings.fieldMcpEmbedderModel,
                    text: model.mcpBinding(\.embedderModel),
                    prompt: L10n.Settings.placeholderModelId,
                    help: L10n.Settings.helpMcpEmbedderModel,
                )
                SettingsPathField(
                    title: L10n.Settings.fieldMcpFastembedCacheDir,
                    text: model.mcpBinding(\.fastembedCacheDir),
                    chooseDirectory: true,
                    help: L10n.Settings.helpMcpFastembedCacheDir,
                )
                SettingsIntField(
                    title: L10n.Settings.fieldMcpEmbedderIdleUnload,
                    value: model.mcpBinding(\.embedderIdleUnloadSeconds),
                    help: L10n.Settings.helpMcpEmbedderIdleUnload,
                )
            }

            Section(L10n.Settings.groupMcpRanking) {
                SettingsHint(L10n.Settings.hintMcpRanking)
                SettingsDoubleField(
                    title: L10n.Settings.fieldMcpRankRecency,
                    value: model.mcpBinding(\.rankSignalRecency),
                    help: L10n.Settings.helpMcpRankRecency,
                )
                SettingsDoubleField(
                    title: L10n.Settings.fieldMcpRankAccess,
                    value: model.mcpBinding(\.rankSignalAccess),
                    help: L10n.Settings.helpMcpRankAccess,
                )
                SettingsDoubleField(
                    title: L10n.Settings.fieldMcpRankQuality,
                    value: model.mcpBinding(\.rankSignalQuality),
                    help: L10n.Settings.helpMcpRankQuality,
                )
            }
        }
        .formStyle(.grouped)
    }

    private var memoryPage: some View {
        Form {
            Section(L10n.Settings.groupMcpMemory) {
                SettingsHint(L10n.Settings.hintMcpMemory)
                SettingsIntField(
                    title: L10n.Settings.fieldMcpProtectImportance,
                    value: model.mcpBinding(\.memoryProtectImportance),
                    help: L10n.Settings.helpMcpProtectImportance,
                )
                SettingsIntField(
                    title: L10n.Settings.fieldMcpMaxContentChars,
                    value: model.mcpBinding(\.memoryMaxContentChars),
                    help: L10n.Settings.helpMcpMaxContentChars,
                )
                SettingsIntField(
                    title: L10n.Settings.fieldMcpMaxSummaries,
                    value: model.mcpBinding(\.memoryMaxSummaries),
                    help: L10n.Settings.helpMcpMaxSummaries,
                )
                SettingsIntField(
                    title: L10n.Settings.fieldMcpMaxSummariesPerEpisode,
                    value: model.mcpBinding(\.memoryMaxSummariesPerEpisode),
                    help: L10n.Settings.helpMcpMaxSummariesPerEpisode,
                )
            }

            Section(L10n.Settings.groupMcpNeuron) {
                SettingsHint(L10n.Settings.hintMcpNeuron)
                SettingsToggle(
                    title: L10n.Settings.fieldNeuronEnabled,
                    isOn: model.mcpBinding(\.neuron.enabled),
                    help: L10n.Settings.helpNeuronEnabled,
                )
                SettingsToggle(
                    title: L10n.Settings.fieldNeuronBuild,
                    isOn: model.mcpBinding(\.neuron.build),
                    help: L10n.Settings.helpNeuronBuild,
                )
                SettingsToggle(
                    title: L10n.Settings.fieldNeuronMaintenance,
                    isOn: model.mcpBinding(\.neuron.maintenance),
                    help: L10n.Settings.helpNeuronMaintenance,
                )
                SettingsIntField(
                    title: L10n.Settings.fieldNeuronMaxDepth,
                    value: model.mcpBinding(\.neuron.maxDepth),
                    help: L10n.Settings.helpNeuronMaxDepth,
                )
                SettingsIntField(
                    title: L10n.Settings.fieldNeuronBeam,
                    value: model.mcpBinding(\.neuron.beam),
                    help: L10n.Settings.helpNeuronBeam,
                )
                SettingsDoubleField(
                    title: L10n.Settings.fieldNeuronActivationFloor,
                    value: model.mcpBinding(\.neuron.activationFloor),
                    help: L10n.Settings.helpNeuronActivationFloor,
                )
                SettingsIntField(
                    title: L10n.Settings.fieldNeuronArchiveDays,
                    value: model.mcpBinding(\.neuron.archiveDays),
                    help: L10n.Settings.helpNeuronArchiveDays,
                )
                SettingsIntField(
                    title: L10n.Settings.fieldNeuronTrashDays,
                    value: model.mcpBinding(\.neuron.trashDays),
                    help: L10n.Settings.helpNeuronTrashDays,
                )
                SettingsIntField(
                    title: L10n.Settings.fieldNeuronLlmPairs,
                    value: model.mcpBinding(\.neuron.llmPairs),
                    help: L10n.Settings.helpNeuronLlmPairs,
                )
                SettingsIntField(
                    title: L10n.Settings.fieldNeuronReviewConcurrency,
                    value: model.mcpBinding(\.neuron.reviewConcurrency),
                    help: L10n.Settings.helpNeuronReviewConcurrency,
                )
                SettingsIntField(
                    title: L10n.Settings.fieldNeuronOrphanSweep,
                    value: model.mcpBinding(\.neuron.orphanSweep),
                    help: L10n.Settings.helpNeuronOrphanSweep,
                )
                SettingsIntField(
                    title: L10n.Settings.fieldNeuronOrphanLlmPairs,
                    value: model.mcpBinding(\.neuron.orphanLlmPairs),
                    help: L10n.Settings.helpNeuronOrphanLlmPairs,
                )
            }
        }
        .formStyle(.grouped)
    }

    private var brainPage: some View {
        Form {
            Section(L10n.Settings.groupMcpBrain) {
                SettingsHint(L10n.Settings.hintBrainV3)
                SettingsPicker(
                    title: L10n.Settings.fieldBrainPairMode,
                    selection: model.mcpBinding(\.brain.pairMode),
                    help: L10n.Settings.helpBrainPairMode,
                ) {
                    Text("v3").tag("v3")
                    Text("v2").tag("v2")
                    let current = model.config.mcp?.brain.pairMode ?? "v3"
                    if current != "v3", current != "v2" {
                        Text(L10n.Settings.optionInvalid(value: current)).tag(current)
                    }
                }
                SettingsDoubleField(
                    title: L10n.Settings.fieldBrainSparseFloor,
                    value: model.mcpBinding(\.brain.sparseFloor),
                    help: L10n.Settings.helpBrainSparseFloor,
                )
                SettingsToggle(
                    title: L10n.Settings.fieldBrainAttractor,
                    isOn: model.mcpBinding(\.brain.attractor),
                    help: L10n.Settings.helpBrainAttractor,
                )
                SettingsToggle(
                    title: L10n.Settings.fieldBrainForgetting,
                    isOn: model.mcpBinding(\.brain.forgetting),
                    help: L10n.Settings.helpBrainForgetting,
                )
                SettingsToggle(
                    title: L10n.Settings.fieldBrainBuffer,
                    isOn: model.mcpBinding(\.brain.buffer),
                    help: L10n.Settings.helpBrainBuffer,
                )
                SettingsToggle(
                    title: L10n.Settings.fieldBrainReplay,
                    isOn: model.mcpBinding(\.brain.replay),
                    help: L10n.Settings.helpBrainReplay,
                )
                SettingsToggle(
                    title: L10n.Settings.fieldBrainSemantic,
                    isOn: model.mcpBinding(\.brain.semantic),
                    help: L10n.Settings.helpBrainSemantic,
                )
            }

            Section(L10n.Settings.groupMcpSummary) {
                SettingsHint(L10n.Settings.hintMcpSummary)
                SettingsToggle(
                    title: L10n.Settings.fieldMcpSummaryEnabled,
                    isOn: model.mcpBinding(\.summaryEnabled),
                )
                SettingsIntField(
                    title: L10n.Settings.fieldMcpSummaryHour,
                    value: model.mcpBinding(\.summaryHour),
                    help: L10n.Settings.helpMcpSummaryHour,
                )
                SettingsStringList(
                    title: L10n.Settings.fieldMcpExcludeTags,
                    items: model.mcpBinding(\.excludeTags),
                    prompt: "consolidated",
                    help: L10n.Settings.helpMcpExcludeTags,
                )
            }
        }
        .formStyle(.grouped)
    }

    private var toolsPage: some View {
        Form {
            Section(L10n.Settings.groupMcpSynonyms) {
                SettingsHint(L10n.Settings.hintMcpSynonyms)
                SettingsMapEditor(
                    title: L10n.Settings.fieldMcpSynonyms,
                    map: model.mcpBinding(\.synonyms),
                )
            }

            Section(L10n.Settings.groupMcpToolDefaults) {
                SettingsHint(L10n.Settings.hintMcpToolDefaults)
                SettingsToolDefaultsEditor(
                    title: L10n.Settings.fieldMcpToolDefaults,
                    defaults: model.mcpBinding(\.toolDefaults),
                )
            }
        }
        .formStyle(.grouped)
    }
}
