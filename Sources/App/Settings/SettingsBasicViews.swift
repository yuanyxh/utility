import AppKit
import SwiftUI

struct AppSettingsView: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        Form {
            Section(L10n.Settings.groupApp) {
                Toggle(
                    L10n.Settings.fieldHideDockIcon,
                    isOn: $model.config.app.hideDockIcon,
                )
                .settingsRow()
                Toggle(
                    L10n.Settings.fieldShowTerminalOnLaunch,
                    isOn: $model.config.app.showTerminalOnLaunch,
                )
                .settingsRow()
            }
            Section(L10n.Settings.groupNotifications) {
                Toggle(
                    L10n.Settings.fieldNotificationsEnabled,
                    isOn: $model.config.notifications.enabled,
                )
                .settingsRow()
            }
            Section(L10n.Settings.groupRuntime) {
                Toggle(
                    L10n.Settings.fieldRuntimeSelfManaged,
                    isOn: $model.config.runtime.selfManaged,
                )
                .settingsRow()
                SettingsHint(L10n.Settings.hintRestartRequired)
            }
        }
        .formStyle(.grouped)
    }
}

struct GeneralSettingsView: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        Form {
            Section(L10n.Settings.groupGeneral) {
                Picker(
                    L10n.Settings.fieldLanguage,
                    selection: $model.config.general.language,
                ) {
                    Text(L10n.Settings.languageSystem).tag("")
                    Text(L10n.Settings.languageZh).tag("zh")
                    Text(L10n.Settings.languageEn).tag("en")
                }
                .settingsRow()
                Toggle(
                    L10n.Settings.fieldProxyEnabled,
                    isOn: $model.config.general.proxyEnabled,
                )
                .settingsRow()
                SettingsIntField(
                    title: L10n.Settings.fieldLogMaxSize,
                    value: $model.config.general.logMaxSize,
                )
                SettingsIntField(
                    title: L10n.Settings.fieldLogBackupCount,
                    value: $model.config.general.logBackupCount,
                )
                SettingsDoubleField(
                    title: L10n.Settings.fieldHttpTimeout,
                    value: $model.config.general.httpTimeout,
                )
                SettingsIntField(
                    title: L10n.Settings.fieldHttpRetryCount,
                    value: $model.config.general.httpRetryCount,
                )
            }
            Section(L10n.Settings.groupAi) {
                SettingsTextField(
                    title: L10n.Settings.fieldAiBaseURL,
                    text: $model.config.ai.baseURL,
                    prompt: "https://api.example.com/v1",
                )
                SettingsSecureField(
                    title: L10n.Settings.fieldAiApiKey,
                    text: $model.config.ai.apiKey,
                )
                SettingsTextField(
                    title: L10n.Settings.fieldAiModel,
                    text: $model.config.ai.model,
                )
                SettingsDoubleField(
                    title: L10n.Settings.fieldAiLlmTimeout,
                    value: $model.config.ai.llmTimeout,
                )
            }
        }
        .formStyle(.grouped)
    }
}

struct ClipboardSettingsView: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        Form {
            Section(L10n.Settings.groupClipboard) {
                SettingsIntField(
                    title: L10n.Settings.fieldClipboardMaxDays,
                    value: $model.config.clipboard.maxDays,
                )
                SettingsDoubleField(
                    title: L10n.Settings.fieldClipboardPollInterval,
                    value: $model.config.clipboard.pollInterval,
                )
                SettingsTextField(
                    title: L10n.Settings.fieldClipboardHotkey,
                    text: $model.config.clipboard.hotkey,
                )
                SettingsHint(L10n.Settings.fieldRestartHint)
                SettingsAppList(
                    title: L10n.Settings.fieldClipboardExcludeApps,
                    items: $model.config.clipboard.excludeApps,
                )
            }
        }
        .formStyle(.grouped)
    }
}

struct TranslationSettingsView: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        Form {
            Section(L10n.Settings.groupTranslation) {
                SettingsTextField(
                    title: L10n.Settings.fieldTranslationHotkey,
                    text: $model.config.translation.hotkey,
                )
                SettingsTextField(
                    title: L10n.Settings.fieldTranslationHotkeyOcr,
                    text: $model.config.translation.hotkeyOCR,
                )
                SettingsHint(L10n.Settings.fieldRestartHint)
                SettingsLanguagePicker(
                    title: L10n.Settings.fieldSourceLang,
                    selection: $model.config.translation.sourceLang,
                )
                SettingsLanguagePicker(
                    title: L10n.Settings.fieldTargetLang,
                    selection: $model.config.translation.targetLang,
                )
                SettingsLanguagePicker(
                    title: L10n.Settings.fieldFirstLang,
                    selection: $model.config.translation.firstLang,
                )
                SettingsLanguagePicker(
                    title: L10n.Settings.fieldSecondLang,
                    selection: $model.config.translation.secondLang,
                )
                SettingsTextArea(
                    title: L10n.Settings.fieldTranslationPrompt,
                    text: $model.config.translation.prompt,
                )
            }
        }
        .formStyle(.grouped)
    }
}

struct StageSettingsView: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        Form {
            Section(L10n.Settings.groupStage) {
                Toggle(
                    L10n.Settings.fieldStageMoveOnDragOut,
                    isOn: $model.config.stage.moveOnDragOut,
                )
                .settingsRow()
            }
        }
        .formStyle(.grouped)
    }
}

struct TerminalSettingsView: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        Form {
            Section(L10n.Settings.groupTerminal) {
                Toggle(
                    L10n.Settings.fieldTerminalEnabled,
                    isOn: $model.config.terminal.enabled,
                )
                .settingsRow()
                SettingsTextField(
                    title: L10n.Settings.fieldTerminalHotkey,
                    text: $model.config.terminal.hotkey,
                )
                SettingsHint(L10n.Settings.fieldRestartHint)
                SettingsDoubleField(
                    title: L10n.Settings.fieldFontSize,
                    value: $model.config.terminal.fontSize,
                )
                SettingsIntField(
                    title: L10n.Settings.fieldTerminalMaxSessions,
                    value: $model.config.terminal.maxSessions,
                )
                Toggle(
                    L10n.Settings.fieldTerminalRestoreSessions,
                    isOn: $model.config.terminal.restoreSessions,
                )
                .settingsRow()
                Toggle(
                    L10n.Settings.fieldAlwaysOnTop,
                    isOn: $model.config.terminal.alwaysOnTop,
                )
                .settingsRow()
                SettingsPathField(
                    title: L10n.Settings.fieldShell,
                    text: $model.config.terminal.shell,
                    chooseDirectory: false,
                )
                SettingsPathField(
                    title: L10n.Settings.fieldWorkingDirectory,
                    text: $model.config.terminal.workingDirectory,
                    chooseDirectory: true,
                )
            }
            Section(L10n.Settings.groupWorkspace) {
                SettingsTextField(
                    title: L10n.Settings.fieldWorkspaceAgentCli,
                    text: $model.config.workspace.agentCli,
                    prompt: "/opt/homebrew/bin/claude --continue",
                )
            }
        }
        .formStyle(.grouped)
    }
}

struct GraphSettingsView: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        Form {
            Section(L10n.Settings.groupGraph) {
                Toggle(
                    L10n.Settings.fieldGraphEnabled,
                    isOn: $model.config.graph.enabled,
                )
                .settingsRow()
                SettingsBuiltinLanguageList(
                    title: L10n.Settings.fieldGraphLanguages,
                    selection: $model.config.graph.languages,
                )
                SettingsHint(L10n.Settings.hintGraphLanguages)
            }
        }
        .formStyle(.grouped)
    }
}

struct SearchSettingsView: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        Form {
            Section(L10n.Settings.groupSearch) {
                SettingsDoubleField(
                    title: L10n.Settings.fieldSearchTimeout,
                    value: $model.config.search.runtime.timeoutSeconds,
                )
                Toggle(
                    L10n.Settings.fieldSearchParallel,
                    isOn: $model.config.search.runtime.parallel,
                )
                .settingsRow()
                SettingsIntField(
                    title: L10n.Settings.fieldSearchConcurrency,
                    value: $model.config.search.runtime.concurrency,
                )
            }
        }
        .formStyle(.grouped)
    }
}
