//
//  TasksContent.swift
//  MAA
//
//  Created by hguandl on 14/4/2023.
//

import SwiftUI

struct TasksContent: View {
    @EnvironmentObject private var viewModel: MAAViewModel
    @Binding var selection: UUID?

    var body: some View {
        VStack(spacing: 0) {
            if viewModel.calendarSchedule.isEnabled {
                TimelineView(.periodic(from: .now, by: 60)) { context in
                    let calendar = viewModel.clientChannel.calendar
                    let todayKey = calendar.gameDateKey(for: context.date)
                    let weekdayName = calendar.weekdaySymbol(for: todayKey)
                    let resolved = viewModel.resolvedSchedule(for: todayKey)

                    HStack(spacing: 6) {
                        Image(systemName: "calendar.badge.checkmark")
                            .foregroundStyle(resolved.accentColor ?? Color.accentColor)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("日历排班已启用 · \(todayKey.month)/\(todayKey.day)（\(weekdayName)）")
                                .font(.caption.weight(.medium))
                            Text("今日执行：\(resolved.displayName)（\(resolved.sourceLabel)）")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background((resolved.accentColor ?? Color.accentColor).opacity(0.1))
                }
                Divider()
            }

            List(selection: $selection) {
                ForEach($viewModel.tasks, id: \.id) { $task in
                    if viewModel.isTaskSupported(task.task) {
                        DailyTaskRowView(task: $task)
                    }
                }
                .onMove(perform: moveTask)
            }

            Divider()

            HStack {
                switch viewModel.status {
                case .pending:
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small)
                        Text("启动中…")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                case .busy:
                    Button(action: stop) {
                        Label("停止当前任务", systemImage: "stop.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.regular)
                case .idle:
                    Button(action: startDefaultListOnly) {
                        Label("单独运行此列表", systemImage: "play.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.regular)
                    .help("忽略日历排班，仅执行当前「一键长草」页面的任务列表")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .onChange(of: selection, updateViewMode)
        .toolbar(content: listToolbar)
        .animation(.default, value: viewModel.tasks)
        .onReceive(viewModel.$newTaskAdded, perform: selectLastTask)
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder private func listToolbar() -> some ToolbarContent {
        ToolbarItemGroup {
            Button(action: deleteSelectedTask) {
                Label("删除", systemImage: "trash")
            }
            .help("删除任务")
            .disabled(shouldDisableDeletion)
        }

        ToolbarItemGroup {
            switch viewModel.status {
            case .pending:
                Button(action: {}) {
                    ProgressView().controlSize(.small)
                }
                .disabled(true)
            case .busy:
                Button(action: stop) {
                    Label("停止", systemImage: "stop.fill")
                }
                .help("停止")
            case .idle:
                Button(action: start) {
                    Label("开始", systemImage: "play.fill")
                }
                .help(viewModel.calendarSchedule.isEnabled ? "按日历排班开始今日任务" : "开始")
            }
        }
    }

    // MARK: - Actions

    private func start() {
        Task {
            await viewModel.tryStartTasks()
        }
    }

    private func startDefaultListOnly() {
        Task {
            await viewModel.tryStartTasks(ignoreCalendarSchedule: true)
        }
    }

    private func stop() {
        Task {
            try? await viewModel.stop()
        }
    }

    private func deleteSelectedTask() {
        guard viewModel.tasks.count > 1,
            let selection,
            let index = viewModel.tasks.firstIndex(id: selection)
        else {
            return
        }
        viewModel.tasks.remove(id: selection)
        if index >= viewModel.tasks.count {
            self.selection = viewModel.tasks.last?.id
        } else {
            self.selection = viewModel.tasks[index].id
        }
    }

    private func moveTask(from: IndexSet, to: Int) {
        viewModel.tasks.moveFiltered(
            where: { viewModel.isTaskSupported($0.task) },
            fromOffsets: from,
            toOffset: to)
    }

    private func selectLastTask(_ shouldSelect: Bool) {
        if shouldSelect {
            selection = viewModel.tasks.last?.id
        }
    }

    private func updateViewMode(_: UUID?, selectedTaskID: UUID?) {
        guard selectedTaskID != nil else { return }
        viewModel.logStore?.setDailyTasksDetailMode(.taskConfig)
    }

    // MARK: - State Wrappers

    private var shouldDisableDeletion: Bool {
        if let selection, case .startup = viewModel.tasks[selection] {
            // 判断是否只剩一个 .startup
            var startupCount = 0
            for task in viewModel.tasks {  // 预期多账号也应在 1e2 以内
                if case .startup(_) = task.task {
                    startupCount += 1
                    if startupCount > 1 { break }  // 发现第二个时立即终止遍历
                }
            }
            return startupCount == 1
        } else {
            return selection == nil
        }
    }
}

struct TasksContent_Previews: PreviewProvider {
    static var previews: some View {
        TasksContent(selection: .constant(nil))
            .environmentObject(MAAViewModel())
    }
}
