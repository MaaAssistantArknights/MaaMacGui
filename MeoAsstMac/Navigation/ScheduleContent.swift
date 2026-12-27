//
//  ScheduleContent.swift
//  MAA
//
//  Created by MAA Contributors on 2026/12/26.
//

import SwiftUI

enum ScheduleSection: Hashable, Codable {
    case calendar
    case weekly
    case plan(UUID)
}

struct ScheduleContent: View {
    @EnvironmentObject private var viewModel: MAAViewModel
    @Binding var selection: ScheduleSection

    var body: some View {
        VStack(spacing: 0) {
            scheduleStatusCard
                .padding(12)

            Divider()

            List(selection: Binding<ScheduleSection?> {
                selection
            } set: { newValue in
                if let newValue {
                    selection = newValue
                }
            }) {
                Section("排班") {
                    Label("月历视图", systemImage: "calendar")
                        .tag(ScheduleSection.calendar)

                    Label("周排班模板", systemImage: "calendar.badge.clock")
                        .tag(ScheduleSection.weekly)
                }

                Section {
                    ForEach(viewModel.calendarSchedule.plans) { plan in
                        HStack(spacing: 8) {
                            Circle()
                                .fill(plan.colorTag.color)
                                .frame(width: 8, height: 8)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(plan.name)
                                    .lineLimit(1)
                                Text("\(plan.tasks.filter(\.enabled).count) 项启用")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .tag(ScheduleSection.plan(plan.id))
                        .contextMenu {
                            Button("复制方案") {
                                if let copy = viewModel.duplicateTaskPlan(id: plan.id) {
                                    selection = .plan(copy.id)
                                }
                            }
                            Button("删除方案", role: .destructive) {
                                if selection == .plan(plan.id) {
                                    selection = .calendar
                                }
                                viewModel.deleteTaskPlan(id: plan.id)
                            }
                        }
                    }

                    Button {
                        createNewPlan()
                    } label: {
                        Label("新建任务方案", systemImage: "plus.circle")
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.accentColor)
                } header: {
                    Text("任务方案")
                }
            }
        }
        .toolbar(content: listToolbar)
    }

    private var scheduleStatusCard: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            let calendar = viewModel.clientChannel.calendar
            let todayKey = calendar.gameDateKey(for: context.date)
            let weekdayName = calendar.weekdaySymbol(for: todayKey)
            let resolved = viewModel.resolvedSchedule(for: todayKey)

            VStack(alignment: .leading, spacing: 8) {
                Toggle("启用日历排班", isOn: $viewModel.calendarSchedule.isEnabled)
                    .toggleStyle(.switch)
                    .font(.headline)

                VStack(alignment: .leading, spacing: 3) {
                    Text("游戏今日：\(todayKey.rawValue)（\(weekdayName)）")
                        .font(.caption.weight(.medium))
                        .monospacedDigit()
                    Text("按本日 04:00 – 次日 03:59 计算")
                        .font(.caption2)
                        .foregroundStyle(.secondary)

                    if viewModel.calendarSchedule.isEnabled {
                        HStack(spacing: 4) {
                            Text("今日生效：")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(resolved.displayName)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(resolved.accentColor ?? .primary)
                            Text("(\(resolved.sourceLabel))")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.top, 2)
                    } else {
                        Text("未启用时执行「一键长草」默认列表")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .padding(.top, 2)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
        }
    }

    @ToolbarContentBuilder private func listToolbar() -> some ToolbarContent {
        ToolbarItemGroup {
            Button(action: createNewPlan) {
                Label("新建方案", systemImage: "plus")
            }
            .help("基于当前默认任务新建方案")
        }

        ToolbarItemGroup {
            switch viewModel.status {
            case .pending:
                Button(action: {}) {
                    ProgressView().controlSize(.small)
                }
                .disabled(true)
            case .busy:
                Button {
                    Task { try? await viewModel.stop() }
                } label: {
                    Label("停止", systemImage: "stop.fill")
                }
                .help("停止")
            case .idle:
                Button {
                    Task { await viewModel.tryStartTasks() }
                } label: {
                    Label("开始", systemImage: "play.fill")
                }
                .help("执行今日任务")
            }
        }
    }

    private func createNewPlan() {
        let index = viewModel.calendarSchedule.plans.count + 1
        let plan = viewModel.createTaskPlan(name: String(localized: "方案 \(index)"))
        selection = .plan(plan.id)
    }
}
