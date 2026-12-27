//
//  ScheduleTaskEditorView.swift
//  MAA
//
//  Created by MAA Contributors on 2026/12/26.
//

import SwiftUI

/// 通用任务配置编辑器，供「一键长草」和「日历排班」共用。
struct TaskConfigEditorView: View {
    @Binding var task: MAATask
    let taskID: UUID

    var body: some View {
        switch task {
        case .startup(let config):
            StartupSettingsView(config: binding(config))
        case .recruit(let config):
            RecruitSettingsView(config: binding(config))
        case .infrast(let config):
            InfrastSettingsView(config: binding(config))
        case .fight(let config):
            FightSettingsView(config: binding(config), taskID: taskID)
        case .mall(let config):
            MallSettingsView(config: binding(config))
        case .award(let config):
            AwardSettingsView(config: binding(config))
        case .switchTheme(let config):
            SwitchThemeSettingsView(config: binding(config))
        case .roguelike(let config):
            RoguelikeSettingsView(config: binding(config))
        case .reclamation(let config):
            ReclamationSettingsView(config: binding(config))
        case .userDataUpdate(let config):
            UserDataUpdateSettingsView(config: binding(config))
        case .workshopSynthesis(let config):
            WorkshopSynthesisSettingsView(config: binding(config))
        case .closedown:
            Text("关闭游戏任务无需额外配置")
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func binding<T: MAATaskConfiguration>(_ value: T) -> Binding<T> {
        Binding {
            value
        } set: {
            task = $0.projectedTask
        }
    }
}

/// 通用任务列表行视图，供「一键长草」和「日历排班」共用。
struct DailyTaskRowView: View {
    @Binding var task: DailyTask

    var body: some View {
        switch task.task {
        case .startup(let config):
            TaskCell(id: task.id, config: config, enabled: $task.enabled)
        case .closedown(let config):
            TaskCell(id: task.id, config: config, enabled: $task.enabled)
        case .recruit(let config):
            TaskCell(id: task.id, config: config, enabled: $task.enabled)
        case .infrast(let config):
            TaskCell(id: task.id, config: config, enabled: $task.enabled)
        case .fight(let config):
            TaskCell(id: task.id, config: config, enabled: $task.enabled)
        case .mall(let config):
            TaskCell(id: task.id, config: config, enabled: $task.enabled)
        case .award(let config):
            TaskCell(id: task.id, config: config, enabled: $task.enabled)
        case .switchTheme(let config):
            TaskCell(id: task.id, config: config, enabled: $task.enabled)
        case .roguelike(let config):
            TaskCell(id: task.id, config: config, enabled: $task.enabled)
        case .reclamation(let config):
            TaskCell(id: task.id, config: config, enabled: $task.enabled)
        case .userDataUpdate(let config):
            TaskCell(id: task.id, config: config, enabled: $task.enabled)
        case .workshopSynthesis(let config):
            TaskCell(id: task.id, config: config, enabled: $task.enabled)
        }
    }
}

/// 可嵌入方案页或单日弹窗的完整任务列表 + 参数配置编辑器。
struct ScheduleTaskEditorView: View {
    @EnvironmentObject private var viewModel: MAAViewModel
    @Binding var tasks: [DailyTask]
    @State private var selectedTaskID: UUID?

    private var visibleTasks: [DailyTask] {
        tasks.filter { viewModel.isTaskSupported($0.task) }
    }

    var body: some View {
        HSplitView {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Menu {
                        ForEach(viewModel.availableTaskConfigurations, id: \.type) { config in
                            Button(config.title) {
                                let item = DailyTask(config: config)
                                tasks.append(item)
                                selectedTaskID = item.id
                            }
                        }
                    } label: {
                        Label("添加任务", systemImage: "plus")
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()

                    Spacer()

                    Button {
                        deleteSelectedTask()
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.borderless)
                    .help("删除选中任务")
                    .disabled(selectedTaskID == nil || visibleTasks.count <= 1)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)

                Divider()

                List(selection: $selectedTaskID) {
                    ForEach($tasks, id: \.id) { $item in
                        if viewModel.isTaskSupported(item.task) {
                            DailyTaskRowView(task: $item)
                        }
                    }
                    .onMove { from, to in
                        tasks.moveFiltered(
                            where: { viewModel.isTaskSupported($0.task) },
                            fromOffsets: from,
                            toOffset: to)
                    }
                }
            }
            .frame(minWidth: 220, idealWidth: 250, maxWidth: 320)

            Group {
                if let id = selectedTaskID,
                    let index = tasks.firstIndex(id: id),
                    viewModel.isTaskSupported(tasks[index].task)
                {
                    ScrollView {
                        TaskConfigEditorView(
                            task: Binding {
                                tasks[index].task
                            } set: { newTask in
                                let enabled = tasks[index].enabled
                                tasks[index] = DailyTask(id: id, task: newTask, enabled: enabled)
                            },
                            taskID: id)
                    }
                } else {
                    ContentUnavailableView(
                        "选择一个任务以编辑配置",
                        systemImage: "slider.horizontal.3",
                        description: Text("在左侧勾选、拖拽排序或点击任意任务修改参数"))
                }
            }
            .frame(minWidth: 320, maxWidth: .infinity, maxHeight: .infinity)
        }
        .onAppear {
            syncSelectionToVisibleTasks()
        }
        .onChange(of: tasks.map(\.id)) {
            syncSelectionToVisibleTasks()
        }
        .onChange(of: viewModel.isWorkshopSynthesisSupported) {
            syncSelectionToVisibleTasks()
        }
    }

    private func syncSelectionToVisibleTasks() {
        if let id = selectedTaskID,
            let idx = tasks.firstIndex(id: id),
            viewModel.isTaskSupported(tasks[idx].task)
        {
            return
        }
        selectedTaskID = visibleTasks.first?.id
    }

    private func deleteSelectedTask() {
        guard visibleTasks.count > 1,
            let id = selectedTaskID,
            let idx = tasks.firstIndex(id: id)
        else {
            return
        }
        tasks.remove(at: idx)
        syncSelectionToVisibleTasks()
    }
}
