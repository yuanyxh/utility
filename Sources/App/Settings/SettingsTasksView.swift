import SwiftUI

struct TasksSettingsView: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        Form {
            Section(L10n.Settings.groupTasks) {
                SettingsHint(L10n.Settings.hintTasks)
                TasksEditor(tasks: $model.config.tasks)
            }
        }
        .formStyle(.grouped)
    }
}

private struct TasksEditor: View {
    @Binding var tasks: [TaskConfig]

    var body: some View {
        VStack(alignment: .leading, spacing: SettingsLayout.sectionSpacing) {
            if tasks.isEmpty {
                Text(L10n.Settings.emptyEntries)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            ForEach(tasks.indices, id: \.self) { index in
                TaskCard(
                    index: index,
                    task: $tasks[index],
                    onDelete: { tasks.remove(at: index) },
                )
            }
            Button {
                tasks.append(TaskConfig())
            } label: {
                Label(L10n.Settings.addItem, systemImage: "plus")
            }
            .buttonStyle(.borderless)
        }
    }
}

private struct TaskCard: View {
    let index: Int
    @Binding var task: TaskConfig
    let onDelete: () -> Void

    private var title: String {
        let name = task.name.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? "\(L10n.Settings.fieldTaskName) \(index + 1)" : name
    }

    private var modeBinding: Binding<String> {
        Binding(
            get: { task.mode.rawValue },
            set: { task.mode = TaskTriggerMode(rawValue: $0) ?? .cron },
        )
    }

    private var execTypeBinding: Binding<String> {
        Binding(
            get: { task.exec.typeName },
            set: { task.exec = TaskExecConfig.make(type: $0, command: task.exec.commandText) },
        )
    }

    private var execCommandBinding: Binding<String> {
        Binding(
            get: { task.exec.commandText },
            set: { task.exec = TaskExecConfig.make(type: task.exec.typeName, command: $0) },
        )
    }

    var body: some View {
        SettingsCard(title: title, onDelete: onDelete) {
            SettingsTextField(title: L10n.Settings.fieldTaskName, text: $task.name)
            SettingsTextField(
                title: L10n.Settings.fieldTaskTrigger,
                text: $task.trigger,
                help: L10n.Settings.helpTaskTrigger,
            )
            SettingsPicker(
                title: L10n.Settings.fieldTaskMode,
                selection: modeBinding,
                help: L10n.Settings.helpTaskMode,
            ) {
                Text(L10n.Settings.optionCron).tag("cron")
                Text(L10n.Settings.optionManual).tag("manual")
            }
            SettingsToggle(
                title: L10n.Settings.fieldTaskEnabled,
                isOn: $task.enabled,
                help: L10n.Settings.helpTaskEnabled,
            )
            SettingsPicker(
                title: L10n.Settings.fieldTaskExecType,
                selection: execTypeBinding,
                help: L10n.Settings.helpTaskExecType,
            ) {
                Text(L10n.Settings.execSh).tag("sh")
                Text(L10n.Settings.execJs).tag("js")
                Text(L10n.Settings.execShortcuts).tag("shortcuts")
                Text(L10n.Settings.execPy).tag("py")
            }
            SettingsTextArea(
                title: L10n.Settings.fieldTaskExecCommand,
                text: execCommandBinding,
                minHeight: 50,
                help: L10n.Settings.helpTaskExecCommand,
            )
        }
    }
}

struct PromptsSettingsView: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        Form {
            Section(L10n.Settings.groupPrompts) {
                SettingsHint(L10n.Settings.hintPromptsFiles)
                SettingsPromptTemplatesEditor(
                    title: L10n.Settings.fieldPromptsTemplates,
                    templates: $model.config.prompts.templates,
                    help: L10n.Settings.helpPromptsTemplates,
                )
            }
        }
        .formStyle(.grouped)
    }
}
