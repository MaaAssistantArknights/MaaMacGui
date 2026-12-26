//
//  ScheduleDetail.swift
//  MAA
//
//  Created by MAA Contributors on 2026/12/26.
//

import SwiftUI

struct ScheduleDetail: View {
    @EnvironmentObject private var viewModel: MAAViewModel
    @Binding var section: ScheduleSection
    @State private var showLog = false

    var body: some View {
        Group {
            if showLog {
                LogView()
                    .padding()
            } else {
                switch section {
                case .calendar:
                    CalendarMonthView(
                        initialCalendar: viewModel.clientChannel.calendar,
                        onCreatePlan: createNewPlan,
                        onSelectPlan: { section = .plan($0) })
                case .weekly:
                    WeeklyScheduleView(
                        onCreatePlan: createNewPlan,
                        onSelectPlan: { section = .plan($0) })
                case .plan(let id):
                    TaskPlanEditorView(
                        planID: id,
                        onDeleted: { section = .calendar },
                        onDuplicated: { section = .plan($0) })
                }
            }
        }
        .toolbar {
            ToolbarItem {
                Picker("内容", selection: $showLog) {
                    Label("排班", systemImage: "calendar").tag(false)
                    Label("日志", systemImage: "note.text").tag(true)
                }
                .pickerStyle(.segmented)
            }
        }
        .onChange(of: viewModel.status) { oldValue, newValue in
            if oldValue != .busy && newValue == .busy {
                showLog = true
            }
        }
    }

    private func createNewPlan() {
        let index = viewModel.calendarSchedule.plans.count + 1
        let plan = viewModel.createTaskPlan(name: String(localized: "方案 \(index)"))
        section = .plan(plan.id)
    }
}
