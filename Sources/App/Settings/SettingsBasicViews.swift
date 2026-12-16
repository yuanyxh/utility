import AppKit
import SwiftUI

struct AppSettingsView: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        Form {
            Section(L10n.Settings.groupApp) {
                SettingsToggle(
                    title: L10n.Settings.fieldHideDockIcon,
                    isOn: $model.config.app.hideDockIcon,
                    help: L10n.Settings.helpHideDockIcon,
                )
                SettingsToggle(
                    title: L10n.Settings.fieldShowTerminalOnLaunch,
                    isOn: $model.config.app.showTerminalOnLaunch,
                )
            }
            Section(L10n.Settings.groupNotifications) {
                SettingsToggle(
                    title: L10n.Settings.fieldNotificationsEnabled,
                    isOn: $model.config.notifications.enabled,
                )
            }
            Section(L10n.Settings.groupRuntime) {
                SettingsToggle(
                    title: L10n.Settings.fieldRuntimeSelfManaged,
                    isOn: $model.config.runtime.selfManaged,
                    help: L10n.Settings.helpRuntimeSelfManaged,
                )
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
                SettingsPicker(
                    title: L10n.Settings.fieldLanguage,
                    selection: $model.config.general.language,
                    help: L10n.Settings.helpLanguage,
                ) {
                    Text(L10n.Settings.languageSystem).tag("")
                    Text(L10n.Settings.languageZh).tag("zh")
                    Text(L10n.Settings.languageEn).tag("en")
                }
                SettingsToggle(
                    title: L10n.Settings.fieldProxyEnabled,
                    isOn: $model.config.general.proxyEnabled,
                    help: L10n.Settings.helpSystemProxy,
                )
                SettingsIntField(
                    title: L10n.Settings.fieldLogMaxSize,
                    value: $model.config.general.logMaxSize,
                    help: L10n.Settings.helpLogMaxSize,
                )
                SettingsIntField(
                    title: L10n.Settings.fieldLogBackupCount,
                    value: $model.config.general.logBackupCount,
                    help: L10n.Settings.helpLogBackupCount,
                )
                SettingsDoubleField(
                    title: L10n.Settings.fieldHttpTimeout,
                    value: $model.config.general.httpTimeout,
                    help: L10n.Settings.helpHttpTimeout,
                )
                SettingsIntField(
                    title: L10n.Settings.fieldHttpRetryCount,
                    value: $model.config.general.httpRetryCount,
                    help: L10n.Settings.helpHttpRetryCount,
                )
            }
            Section(L10n.Settings.groupAi) {
                SettingsTextField(
                    title: L10n.Settings.fieldAiBaseURL,
                    text: $model.config.ai.baseURL,
                    prompt: "https://api.example.com/v1",
                    help: L10n.Settings.helpAiBaseURL,
                )
                SettingsSecureField(
                    title: L10n.Settings.fieldAiApiKey,
                    text: $model.config.ai.apiKey,
                    help: L10n.Settings.helpAiApiKey,
                )
                SettingsTextField(
                    title: L10n.Settings.fieldAiModel,
                    text: $model.config.ai.model,
                    help: L10n.Settings.helpAiModel,
                )
                SettingsDoubleField(
                    title: L10n.Settings.fieldAiLlmTimeout,
                    value: $model.config.ai.llmTimeout,
                    help: L10n.Settings.helpAiLlmTimeout,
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
                    help: L10n.Settings.helpClipboardMaxDays,
                )
                SettingsDoubleField(
                    title: L10n.Settings.fieldClipboardPollInterval,
                    value: $model.config.clipboard.pollInterval,
                    help: L10n.Settings.helpClipboardPollInterval,
                )
                SettingsTextField(
                    title: L10n.Settings.fieldClipboardHotkey,
                    text: $model.config.clipboard.hotkey,
                    help: L10n.Settings.helpClipboardHotkey,
                )
                SettingsHint(L10n.Settings.fieldRestartHint)
                SettingsAppList(
                    title: L10n.Settings.fieldClipboardExcludeApps,
                    items: $model.config.clipboard.excludeApps,
                    help: L10n.Settings.helpClipboardExcludeApps,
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
                    help: L10n.Settings.helpTranslationHotkey,
                )
                SettingsTextField(
                    title: L10n.Settings.fieldTranslationHotkeyOcr,
                    text: $model.config.translation.hotkeyOCR,
                    help: L10n.Settings.helpTranslationHotkeyOcr,
                )
                SettingsHint(L10n.Settings.fieldRestartHint)
                SettingsLanguagePicker(
                    title: L10n.Settings.fieldSourceLang,
                    selection: $model.config.translation.sourceLang,
                    help: L10n.Settings.helpTranslationSourceLang,
                )
                SettingsLanguagePicker(
                    title: L10n.Settings.fieldTargetLang,
                    selection: $model.config.translation.targetLang,
                    help: L10n.Settings.helpTranslationTargetLang,
                )
                SettingsLanguagePicker(
                    title: L10n.Settings.fieldFirstLang,
                    selection: $model.config.translation.firstLang,
                    allowAuto: false,
                    help: L10n.Settings.helpTranslationFirstLang,
                )
                SettingsLanguagePicker(
                    title: L10n.Settings.fieldSecondLang,
                    selection: $model.config.translation.secondLang,
                    allowAuto: false,
                    help: L10n.Settings.helpTranslationSecondLang,
                )
                SettingsTextArea(
                    title: L10n.Settings.fieldTranslationPrompt,
                    text: $model.config.translation.prompt,
                    help: L10n.Settings.helpTranslationPrompt,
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
                SettingsHint(L10n.Settings.hintStageIntro)
                SettingsToggle(
                    title: L10n.Settings.fieldStageMoveOnDragOut,
                    isOn: $model.config.stage.moveOnDragOut,
                    help: L10n.Settings.helpStageMoveOnDragOut,
                )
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
                SettingsToggle(
                    title: L10n.Settings.fieldTerminalEnabled,
                    isOn: $model.config.terminal.enabled,
                )
                SettingsTextField(
                    title: L10n.Settings.fieldTerminalHotkey,
                    text: $model.config.terminal.hotkey,
                    help: L10n.Settings.helpTerminalHotkey,
                )
                SettingsHint(L10n.Settings.fieldRestartHint)
                SettingsDoubleField(
                    title: L10n.Settings.fieldFontSize,
                    value: $model.config.terminal.fontSize,
                )
                SettingsIntField(
                    title: L10n.Settings.fieldTerminalMaxSessions,
                    value: $model.config.terminal.maxSessions,
                    help: L10n.Settings.helpTerminalMaxSessions,
                )
                SettingsToggle(
                    title: L10n.Settings.fieldTerminalRestoreSessions,
                    isOn: $model.config.terminal.restoreSessions,
                    help: L10n.Settings.helpTerminalRestoreSessions,
                )
                SettingsToggle(
                    title: L10n.Settings.fieldAlwaysOnTop,
                    isOn: $model.config.terminal.alwaysOnTop,
                    help: L10n.Settings.helpTerminalAlwaysOnTop,
                )
                SettingsPathField(
                    title: L10n.Settings.fieldShell,
                    text: $model.config.terminal.shell,
                    chooseDirectory: false,
                    help: L10n.Settings.helpTerminalShell,
                )
                SettingsPathField(
                    title: L10n.Settings.fieldWorkingDirectory,
                    text: $model.config.terminal.workingDirectory,
                    chooseDirectory: true,
                    help: L10n.Settings.helpTerminalWorkingDirectory,
                )
            }
            Section(L10n.Settings.groupWorkspace) {
                SettingsTextField(
                    title: L10n.Settings.fieldWorkspaceAgentCli,
                    text: $model.config.workspace.agentCli,
                    prompt: "/opt/homebrew/bin/claude --continue",
                    help: L10n.Settings.helpWorkspaceAgentCli,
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
                SettingsToggle(
                    title: L10n.Settings.fieldGraphEnabled,
                    isOn: $model.config.graph.enabled,
                    help: L10n.Settings.helpGraphEnabled,
                )
                SettingsBuiltinLanguageList(
                    title: L10n.Settings.fieldGraphLanguages,
                    selection: $model.config.graph.languages,
                    help: L10n.Settings.helpGraphLanguages,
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
                    help: L10n.Settings.helpSearchTimeout,
                )
                SettingsToggle(
                    title: L10n.Settings.fieldSearchParallel,
                    isOn: $model.config.search.runtime.parallel,
                    help: L10n.Settings.helpSearchParallel,
                )
                SettingsIntField(
                    title: L10n.Settings.fieldSearchConcurrency,
                    value: $model.config.search.runtime.concurrency,
                    help: L10n.Settings.helpSearchConcurrency,
                )
            }
        }
        .formStyle(.grouped)
    }
}
