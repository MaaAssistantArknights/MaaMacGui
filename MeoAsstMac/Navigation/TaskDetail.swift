//
//  TaskDetail.swift
//  MAA
//
//  Created by hguandl on 19/4/2023.
//

import SwiftUI

struct TaskDetail: View {
    @EnvironmentObject private var viewModel: MAAViewModel
    @Environment(NewViewModel.self) private var newModel
    let id: UUID?

    var body: some View {
        VStack {
            switch newModel.dailyTasksDetailMode {
            case .taskConfig:
                if let id, let task = viewModel.tasks[id], viewModel.isTaskSupported(task) {
                    TaskConfigEditorView(
                        task: Binding {
                            task
                        } set: {
                            viewModel.tasks[id] = $0
                        },
                        taskID: id)
                } else {
                    Text("Please select one task to config")
                }
            case .log:
                LogView()
            case .timerConfig:
                TaskTimerView()
            }
        }
        .padding()
        .toolbar(content: detailToolbar)
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder private func detailToolbar() -> some ToolbarContent {
        ToolbarItemGroup {
            Menu {
                ForEach(viewModel.availableTaskConfigurations, id: \.type) { config in
                    Button(config.title) {
                        addTask(config: config)
                    }
                }
            } label: {
                Label("添加", systemImage: "plus")
            }
            .help("添加任务")
        }

        ToolbarItem {
            @Bindable var newModel = newModel
            Picker("内容", selection: $newModel.dailyTasksDetailMode) {
                Label("选项", systemImage: "gearshape").tag(MAAViewModel.DailyTasksDetailMode.taskConfig)
                Label("日志", systemImage: "note.text").tag(MAAViewModel.DailyTasksDetailMode.log)
                Label("定时", systemImage: "clock.arrow.2.circlepath").tag(MAAViewModel.DailyTasksDetailMode.timerConfig)
            }
            .pickerStyle(.segmented)
        }
    }

    // MARK: - Actions

    private func addTask<T: MAATaskConfiguration>(config: T) {
        viewModel.tasks.append(config: config)
        viewModel.newTaskAdded = true
    }
}

struct TaskDetail_Previews: PreviewProvider {
    static var previews: some View {
        let viewModel = MAAViewModel()
        let newModel = NewViewModel(parent: viewModel)
        TaskDetail(id: nil)
            .environmentObject(MAAViewModel())
            .environment(newModel)
    }
}
