//
//  CalendarScheduleView.swift
//  MAA
//
//  Created by MAA Contributors on 2026/12/26.
//

import SwiftUI

// MARK: - Month Calendar View

struct CalendarMonthView: View {
    @EnvironmentObject private var viewModel: MAAViewModel
    let onCreatePlan: () -> Void
    let onSelectPlan: (UUID) -> Void

    @State private var displayYear: Int
    @State private var displayMonth: Int
    @State private var selectedDateKey: GameDateKey
    @State private var copiedAssignment: DayScheduleAssignment?
    @State private var editingCustomDateKey: GameDateKey?

    private let mondayFirstWeekdays = [1, 2, 3, 4, 5, 6, 0]
    private let gridColumns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 7)

    init(
        initialCalendar: HGCalendar,
        onCreatePlan: @escaping () -> Void,
        onSelectPlan: @escaping (UUID) -> Void
    ) {
        let today = initialCalendar.gameDateKey(for: .now)
        _displayYear = State(initialValue: today.year)
        _displayMonth = State(initialValue: today.month)
        _selectedDateKey = State(initialValue: today)
        self.onCreatePlan = onCreatePlan
        self.onSelectPlan = onSelectPlan
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            let calendar = viewModel.clientChannel.calendar
            let gameToday = calendar.gameDateKey(for: context.date)
            let cells = calendar.monthGrid(year: displayYear, month: displayMonth)

            VStack(spacing: 0) {
                calendarHeader(gameToday: gameToday, calendar: calendar)
                    .padding(.horizontal)
                    .padding(.top, 12)
                    .padding(.bottom, 8)

                // Weekday headers (Mon -> Sun)
                LazyVGrid(columns: gridColumns, spacing: 6) {
                    ForEach(mondayFirstWeekdays, id: \.self) { weekday in
                        Text(calendar.shortWeekdaySymbol(forWeekday: weekday))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                    }
                }
                .padding(.horizontal)
                .padding(.bottom, 4)

                // Month grid
                LazyVGrid(columns: gridColumns, spacing: 6) {
                    ForEach(Array(cells.enumerated()), id: \.offset) { _, maybeKey in
                        if let key = maybeKey {
                            let resolved = viewModel.resolvedSchedule(for: key)
                            CalendarDayCell(
                                dateKey: key,
                                isGameToday: key == gameToday,
                                isSelected: key == selectedDateKey,
                                resolved: resolved
                            )
                            .onTapGesture {
                                selectedDateKey = key
                            }
                            .contextMenu {
                                dayContextMenu(for: key, resolved: resolved)
                            }
                        } else {
                            Color.clear
                                .frame(height: 66)
                        }
                    }
                }
                .padding(.horizontal)
                .padding(.bottom, 10)

                Divider()

                // Inspector for selected date
                ScrollView {
                    CalendarDayInspector(
                        dateKey: selectedDateKey,
                        isGameToday: selectedDateKey == gameToday,
                        onEditCustomTasks: {
                            viewModel.ensureCustomDateTasks(for: selectedDateKey)
                            editingCustomDateKey = selectedDateKey
                        },
                        onCreatePlan: onCreatePlan,
                        onSelectPlan: onSelectPlan
                    )
                    .padding()
                }
            }
        }
        .sheet(item: $editingCustomDateKey) { key in
            CustomDateTasksSheet(dateKey: key)
                .environmentObject(viewModel)
        }
    }

    private func calendarHeader(gameToday: GameDateKey, calendar: HGCalendar) -> some View {
        HStack(spacing: 12) {
            Button {
                let prev = calendar.addingMonths(-1, toYear: displayYear, month: displayMonth)
                displayYear = prev.year
                displayMonth = prev.month
            } label: {
                Image(systemName: "chevron.left")
            }
            .buttonStyle(.borderless)
            .help("上个月")

            Text("\(String(displayYear))年\(displayMonth)月")
                .font(.title3.weight(.semibold))
                .monospacedDigit()
                .frame(minWidth: 108)

            Button {
                let next = calendar.addingMonths(1, toYear: displayYear, month: displayMonth)
                displayYear = next.year
                displayMonth = next.month
            } label: {
                Image(systemName: "chevron.right")
            }
            .buttonStyle(.borderless)
            .help("下个月")

            Button("回到今天") {
                displayYear = gameToday.year
                displayMonth = gameToday.month
                selectedDateKey = gameToday
            }
            .controlSize(.small)

            Spacer()

            HStack(spacing: 10) {
                legendDot(color: .indigo, label: "指定日期")
                legendDot(color: .teal, label: "周排班")
                legendDot(color: .secondary, label: "默认")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    private func legendDot(color: Color, label: LocalizedStringKey) -> some View {
        HStack(spacing: 4) {
            Circle()
                .fill(color)
                .frame(width: 7, height: 7)
            Text(label)
        }
    }

    @ViewBuilder
    private func dayContextMenu(for key: GameDateKey, resolved: ResolvedDaySchedule) -> some View {
        Button("自定义该日任务…") {
            selectedDateKey = key
            viewModel.ensureCustomDateTasks(for: key)
            editingCustomDateKey = key
        }

        if !viewModel.calendarSchedule.plans.isEmpty {
            Menu("指定方案") {
                ForEach(viewModel.calendarSchedule.plans) { plan in
                    Button(plan.name) {
                        selectedDateKey = key
                        viewModel.setDateAssignment(.plan(plan.id), for: key)
                    }
                }
            }
        }

        Divider()

        Button("复制该日排班") {
            if let override = viewModel.calendarSchedule.dateOverrides[key.rawValue] {
                copiedAssignment = override
            } else {
                switch resolved.source {
                case .weekdayPlan(_, let plan), .datePlan(_, let plan):
                    copiedAssignment = .plan(plan.id)
                case .dateCustom:
                    copiedAssignment = .customTasks(resolved.tasks)
                case .defaultTasks:
                    copiedAssignment = .customTasks(resolved.tasks)
                }
            }
        }

        if let copied = copiedAssignment {
            Button("粘贴排班到此日") {
                selectedDateKey = key
                switch copied {
                case .plan(let id):
                    viewModel.setDateAssignment(.plan(id), for: key)
                case .customTasks(let list):
                    viewModel.setDateAssignment(.customTasks(list.clonedWithFreshIDs()), for: key)
                }
            }
        }

        if viewModel.calendarSchedule.dateOverrides[key.rawValue] != nil {
            Divider()
            Button("清除单日设置", role: .destructive) {
                viewModel.setDateAssignment(nil, for: key)
            }
        }
    }
}

// MARK: - Calendar Day Cell

private struct CalendarDayCell: View {
    let dateKey: GameDateKey
    let isGameToday: Bool
    let isSelected: Bool
    let resolved: ResolvedDaySchedule

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Text("\(dateKey.day)")
                    .font(.system(.callout, design: .rounded).weight(isGameToday ? .bold : .medium))
                    .foregroundStyle(isGameToday ? Color.accentColor : .primary)

                if isGameToday {
                    Text("今")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(Color.accentColor, in: Capsule())
                }

                Spacer(minLength: 0)

                if resolved.isDateOverride {
                    Circle()
                        .fill(resolved.accentColor ?? .indigo)
                        .frame(width: 6, height: 6)
                }
            }

            // Plan / source pill
            Text(resolved.displayName)
                .font(.system(size: 10, weight: .medium))
                .lineLimit(1)
                .truncationMode(.tail)
                .padding(.horizontal, 5)
                .padding(.vertical, 1.5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(pillBackground, in: RoundedRectangle(cornerRadius: 4))
                .foregroundStyle(pillForeground)

            // Fight stage or enabled count hint
            HStack(spacing: 3) {
                if let stage = resolved.primaryFightStageSummary {
                    Text(stage)
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                } else {
                    Text("\(resolved.enabledTaskCount)项任务")
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
        }
        .padding(6)
        .frame(height: 66, alignment: .topLeading)
        .background(cellBackground, in: RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(borderColor, lineWidth: isSelected ? 2 : 0.75)
        )
        .contentShape(RoundedRectangle(cornerRadius: 8))
    }

    private var pillBackground: Color {
        if let accent = resolved.accentColor {
            return accent.opacity(resolved.isDateOverride ? 0.22 : 0.14)
        }
        return Color.secondary.opacity(0.1)
    }

    private var pillForeground: Color {
        if let accent = resolved.accentColor {
            return accent
        }
        return .secondary
    }

    private var cellBackground: Color {
        if isSelected {
            return Color.accentColor.opacity(0.09)
        }
        if isGameToday {
            return Color.accentColor.opacity(0.04)
        }
        return Color(nsColor: .controlBackgroundColor).opacity(0.6)
    }

    private var borderColor: Color {
        if isSelected {
            return Color.accentColor
        }
        if isGameToday {
            return Color.accentColor.opacity(0.55)
        }
        return Color.secondary.opacity(0.22)
    }
}

// MARK: - Selected Day Inspector

private struct CalendarDayInspector: View {
    @EnvironmentObject private var viewModel: MAAViewModel
    let dateKey: GameDateKey
    let isGameToday: Bool
    let onEditCustomTasks: () -> Void
    let onCreatePlan: () -> Void
    let onSelectPlan: (UUID) -> Void

    private enum AssignmentMode: Hashable {
        case inherit
        case plan
        case custom
    }

    var body: some View {
        let calendar = viewModel.clientChannel.calendar
        let weekdayName = calendar.weekdaySymbol(for: dateKey)
        let window = calendar.gameDayWindow(for: dateKey)
        let resolved = viewModel.resolvedSchedule(for: dateKey)
        let openStages = FightStage.tips(
            for: calendar.representativeDate(for: dateKey),
            stageActivity: .init(channel: viewModel.clientChannel, activities: nil))

        VStack(alignment: .leading, spacing: 12) {
            // Date & game-day window header
            HStack(alignment: .firstTextBaseline) {
                Text("\(String(dateKey.year))年\(dateKey.month)月\(dateKey.day)日（\(weekdayName)）")
                    .font(.headline)

                if isGameToday {
                    Text("游戏今日")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.accentColor, in: Capsule())
                }

                Spacer()

                Text("游戏时段：\(formatWindow(window, timeZone: calendar.calendar.timeZone))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }

            // Open Arknights stages for this game day
            if !openStages.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        Text("当日开放：")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        ForEach(openStages, id: \.code) { stage in
                            Text("\(stage.code) \(stage.drop)")
                                .font(.caption2)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.secondary.opacity(0.12), in: Capsule())
                        }
                    }
                }
            }

            // Assignment mode picker
            Picker("排班方式", selection: modeBinding) {
                Text("跟随周排班 / 默认").tag(AssignmentMode.inherit)
                Text("指定方案").tag(AssignmentMode.plan)
                Text("单日自定义").tag(AssignmentMode.custom)
            }
            .pickerStyle(.segmented)

            // Mode-specific controls
            switch currentMode {
            case .inherit:
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("当前继承：\(resolved.displayName)（\(resolved.sourceLabel)）")
                            .font(.subheadline.weight(.medium))
                        Text(taskSummaryLine(resolved.tasks))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("转为单日自定义") {
                        onEditCustomTasks()
                    }
                    .controlSize(.small)
                }
                .padding(10)
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))

            case .plan:
                if viewModel.calendarSchedule.plans.isEmpty {
                    HStack {
                        Text("尚未创建任何任务方案")
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("新建方案", action: onCreatePlan)
                    }
                    .padding(10)
                    .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Picker("选择方案", selection: selectedPlanIDBinding) {
                                ForEach(viewModel.calendarSchedule.plans) { plan in
                                    Text(plan.name).tag(Optional(plan.id))
                                }
                            }
                            if let id = selectedPlanIDBinding.wrappedValue {
                                Button("编辑方案") {
                                    onSelectPlan(id)
                                }
                                .controlSize(.small)
                            }
                        }
                        Text(taskSummaryLine(resolved.tasks))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(10)
                    .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                }

            case .custom:
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("该日独立任务列表（共 \(resolved.enabledTaskCount)/\(resolved.tasks.count) 项启用）")
                            .font(.subheadline.weight(.medium))
                        Spacer()
                        Button {
                            onEditCustomTasks()
                        } label: {
                            Label("编辑任务配置…", systemImage: "slider.horizontal.3")
                        }
                        .controlSize(.small)
                    }

                    // Quick inline toggles for every task in this day's custom list
                    VStack(spacing: 4) {
                        ForEach(customTasksBinding, id: \.id) { $item in
                            HStack(spacing: 8) {
                                Toggle("", isOn: $item.enabled)
                                    .labelsHidden()
                                Text(item.task.displayTitle)
                                    .font(.callout)
                                Text(item.task.displaySubtitle)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                Spacer()
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }
                .padding(10)
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
            }
        }
    }

    private var currentMode: AssignmentMode {
        switch viewModel.calendarSchedule.dateOverrides[dateKey.rawValue] {
        case .none:
            .inherit
        case .plan:
            .plan
        case .customTasks:
            .custom
        }
    }

    private var modeBinding: Binding<AssignmentMode> {
        Binding {
            currentMode
        } set: { newMode in
            switch newMode {
            case .inherit:
                viewModel.setDateAssignment(nil, for: dateKey)
            case .plan:
                if let firstPlan = viewModel.calendarSchedule.plans.first {
                    viewModel.setDateAssignment(.plan(firstPlan.id), for: dateKey)
                } else {
                    let created = viewModel.createTaskPlan(name: String(localized: "方案 1"))
                    viewModel.setDateAssignment(.plan(created.id), for: dateKey)
                }
            case .custom:
                viewModel.ensureCustomDateTasks(for: dateKey)
            }
        }
    }

    private var selectedPlanIDBinding: Binding<UUID?> {
        Binding {
            if case .plan(let id) = viewModel.calendarSchedule.dateOverrides[dateKey.rawValue] {
                return id
            }
            return nil
        } set: { newID in
            if let newID {
                viewModel.setDateAssignment(.plan(newID), for: dateKey)
            } else {
                viewModel.setDateAssignment(nil, for: dateKey)
            }
        }
    }

    private var customTasksBinding: Binding<[DailyTask]> {
        Binding {
            if case .customTasks(let list) = viewModel.calendarSchedule.dateOverrides[dateKey.rawValue] {
                return list
            }
            return []
        } set: { newList in
            viewModel.setDateAssignment(.customTasks(newList), for: dateKey)
        }
    }

    private func taskSummaryLine(_ list: [DailyTask]) -> String {
        let enabled = list.filter(\.enabled).map(\.task.displayTitle)
        if enabled.isEmpty {
            return String(localized: "无已启用的任务")
        }
        return enabled.joined(separator: " → ")
    }

    private func formatWindow(_ window: (start: Date, end: Date), timeZone: TimeZone) -> String {
        let formatter = DateFormatter()
        formatter.timeZone = timeZone
        formatter.dateFormat = "MM/dd HH:mm"
        return "\(formatter.string(from: window.start)) – \(formatter.string(from: window.end))"
    }
}

// MARK: - Custom Date Tasks Sheet

private struct CustomDateTasksSheet: View {
    @EnvironmentObject private var viewModel: MAAViewModel
    @Environment(\.dismiss) private var dismiss
    let dateKey: GameDateKey

    var body: some View {
        let calendar = viewModel.clientChannel.calendar
        let weekdayName = calendar.weekdaySymbol(for: dateKey)

        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(String(dateKey.year))年\(dateKey.month)月\(dateKey.day)日（\(weekdayName)）自定义任务")
                        .font(.headline)
                    Text("游戏时段：本日 04:00 至 次日 03:59")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("完成") {
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
            .padding()

            Divider()

            ScheduleTaskEditorView(tasks: customTasksBinding)
        }
        .frame(minWidth: 680, minHeight: 460)
    }

    private var customTasksBinding: Binding<[DailyTask]> {
        Binding {
            if case .customTasks(let list) = viewModel.calendarSchedule.dateOverrides[dateKey.rawValue] {
                return list
            }
            return []
        } set: { newList in
            viewModel.setDateAssignment(.customTasks(newList), for: dateKey)
        }
    }
}

// MARK: - Weekly Schedule Template View

struct WeeklyScheduleView: View {
    @EnvironmentObject private var viewModel: MAAViewModel
    let onCreatePlan: () -> Void
    let onSelectPlan: (UUID) -> Void

    private let mondayFirstWeekdays = [1, 2, 3, 4, 5, 6, 0]

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            let calendar = viewModel.clientChannel.calendar
            let todayWeekday = calendar.weekday(for: context.date)

            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("周排班模板")
                        .font(.title3.weight(.semibold))
                    Text("按游戏日星期（每日 04:00 刷新）自动匹配对应任务方案；若在月历中为某日设置了单日排班，将优先执行单日设置。")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal)
                .padding(.top, 12)

                List {
                    ForEach(mondayFirstWeekdays, id: \.self) { weekday in
                        let sampleDate = representativeDate(forWeekday: weekday, calendar: calendar)
                        let stages = FightStage.tips(
                            for: sampleDate,
                            stageActivity: .init(channel: viewModel.clientChannel, activities: nil))

                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 6) {
                                    Text(calendar.weekdaySymbol(forWeekday: weekday))
                                        .font(.headline)
                                    if weekday == todayWeekday {
                                        Text("游戏今日")
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(.white)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 1)
                                            .background(Color.accentColor, in: Capsule())
                                    }
                                }

                                Text(stages.map { "\($0.code) \($0.drop)" }.joined(separator: " · "))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }

                            Spacer()

                            Picker("", selection: weekdayPlanBinding(weekday)) {
                                Text("默认任务").tag(UUID?.none)
                                ForEach(viewModel.calendarSchedule.plans) { plan in
                                    Text(plan.name).tag(Optional(plan.id))
                                }
                            }
                            .labelsHidden()
                            .frame(width: 160)

                            if let planID = viewModel.calendarSchedule.weekdayPlans[weekday] {
                                Button {
                                    onSelectPlan(planID)
                                } label: {
                                    Image(systemName: "arrow.right.circle")
                                }
                                .buttonStyle(.borderless)
                                .help("编辑该方案")
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }

                if viewModel.calendarSchedule.plans.isEmpty {
                    HStack {
                        Text("提示：先创建一个任务方案（如「龙门币日」「剿灭日」），即可在此按星期分配。")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("新建方案", action: onCreatePlan)
                    }
                    .padding(.horizontal)
                    .padding(.bottom, 12)
                }
            }
        }
    }

    private func weekdayPlanBinding(_ weekday: Int) -> Binding<UUID?> {
        Binding {
            viewModel.calendarSchedule.weekdayPlans[weekday]
        } set: { newID in
            viewModel.setWeekdayPlan(weekday: weekday, planID: newID)
        }
    }

    /// 构造落在目标游戏日星期的代表日期，用于查询该星期开放的常驻/芯片关卡。
    private func representativeDate(forWeekday targetWeekday: Int, calendar: HGCalendar) -> Date {
        let today = calendar.gameDateKey(for: .now)
        let todayWeekday = calendar.weekday(for: today)
        let delta = (targetWeekday - todayWeekday + 7) % 7
        let base = calendar.representativeDate(for: today)
        return calendar.calendar.date(byAdding: .day, value: delta, to: base) ?? base
    }
}

// MARK: - Task Plan Editor View

struct TaskPlanEditorView: View {
    @EnvironmentObject private var viewModel: MAAViewModel
    let planID: UUID
    let onDeleted: () -> Void
    let onDuplicated: (UUID) -> Void

    @State private var showRotationReference = true

    var body: some View {
        if let index = viewModel.calendarSchedule.plans.firstIndex(where: { $0.id == planID }) {
            let planBinding = $viewModel.calendarSchedule.plans[index]
            VStack(spacing: 0) {
                VStack(spacing: 10) {
                    HStack(spacing: 12) {
                        TextField("方案名称", text: planBinding.name)
                            .textFieldStyle(.roundedBorder)
                            .frame(maxWidth: 220)

                        HStack(spacing: 6) {
                            ForEach(TaskPlan.PlanColor.allCases, id: \.self) { tag in
                                Circle()
                                    .fill(tag.color)
                                    .frame(width: 16, height: 16)
                                    .overlay(
                                        Circle()
                                            .strokeBorder(
                                                Color.primary,
                                                lineWidth: planBinding.wrappedValue.colorTag == tag ? 2 : 0
                                            )
                                            .padding(-2)
                                    )
                                    .onTapGesture {
                                        planBinding.wrappedValue.colorTag = tag
                                    }
                                    .help(tag.localizedName)
                            }
                        }

                        Spacer()

                        Button {
                            if let copy = viewModel.duplicateTaskPlan(id: planID) {
                                onDuplicated(copy.id)
                            }
                        } label: {
                            Label("复制方案", systemImage: "doc.on.doc")
                        }
                        .controlSize(.small)

                        Button(role: .destructive) {
                            viewModel.deleteTaskPlan(id: planID)
                            onDeleted()
                        } label: {
                            Label("删除", systemImage: "trash")
                        }
                        .controlSize(.small)
                    }

                    WeeklyStageRotationBar(
                        planID: planID,
                        planColor: planBinding.wrappedValue.colorTag.color,
                        isExpanded: $showRotationReference)
                }
                .padding(.horizontal)
                .padding(.vertical, 12)

                Divider()

                ScheduleTaskEditorView(tasks: planBinding.tasks)
            }
        } else {
            ContentUnavailableView(
                "未找到该方案",
                systemImage: "tray",
                description: Text("该方案可能已被删除"))
        }
    }
}

/// 方案编辑页顶部内嵌的每周物资与芯片轮换参考栏。
private struct WeeklyStageRotationBar: View {
    @EnvironmentObject private var viewModel: MAAViewModel
    let planID: UUID
    let planColor: Color
    @Binding var isExpanded: Bool

    private let mondayFirstWeekdays = [1, 2, 3, 4, 5, 6, 0]

    var body: some View {
        let calendar = viewModel.clientChannel.calendar
        let todayWeekday = calendar.weekday(for: .now)

        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        isExpanded.toggle()
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                            .font(.caption2.weight(.semibold))
                        Text("每周关卡轮换参考")
                            .font(.caption.weight(.semibold))
                    }
                    .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)

                Text("· LS-6 经验每日开放 · 游戏日 04:00 刷新")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)

                Spacer()
            }

            if isExpanded {
                HStack(spacing: 6) {
                    ForEach(mondayFirstWeekdays, id: \.self) { weekday in
                        let sampleDate = representativeDate(forWeekday: weekday, calendar: calendar)
                        let stages = FightStage.tips(
                            for: sampleDate,
                            stageActivity: .init(channel: viewModel.clientChannel, activities: nil))
                        let isAssignedToThisPlan = viewModel.calendarSchedule.weekdayPlans[weekday] == planID
                        let isToday = weekday == todayWeekday

                        let supplies = stages.filter { !$0.code.hasPrefix("PR-") && $0.code != "LS-6" }
                        let chips = stages.filter { $0.code.hasPrefix("PR-") }
                        let chipCodes = chips.map { String($0.code.prefix(4)) }
                        let fullTooltip = stages.map { "\($0.code) \($0.drop)" }.joined(separator: " · ")

                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 3) {
                                Text(calendar.weekdaySymbol(forWeekday: weekday))
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(isAssignedToThisPlan ? planColor : (isToday ? Color.accentColor : .primary))
                                Spacer(minLength: 0)
                                if isAssignedToThisPlan {
                                    Circle()
                                        .fill(planColor)
                                        .frame(width: 5, height: 5)
                                }
                            }

                            Text(supplies.map(\.drop).joined(separator: "·"))
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)

                            Text(chipCodes.joined(separator: " "))
                                .font(.system(size: 9.5, design: .monospaced))
                                .foregroundStyle(.primary.opacity(0.82))
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 5)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            (isAssignedToThisPlan
                                ? planColor.opacity(0.12)
                                : Color(nsColor: .controlBackgroundColor).opacity(0.75)),
                            in: RoundedRectangle(cornerRadius: 6)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 6)
                                .strokeBorder(
                                    isAssignedToThisPlan
                                        ? planColor.opacity(0.6)
                                        : (isToday ? Color.accentColor.opacity(0.45) : Color.secondary.opacity(0.2)),
                                    lineWidth: isAssignedToThisPlan ? 1.2 : 0.75)
                        )
                        .help("\(calendar.weekdaySymbol(forWeekday: weekday))：\(fullTooltip)")
                    }
                }
            }
        }
    }

    private func representativeDate(forWeekday targetWeekday: Int, calendar: HGCalendar) -> Date {
        let today = calendar.gameDateKey(for: .now)
        let todayWeekday = calendar.weekday(for: today)
        let delta = (targetWeekday - todayWeekday + 7) % 7
        let base = calendar.representativeDate(for: today)
        return calendar.calendar.date(byAdding: .day, value: delta, to: base) ?? base
    }
}

// MARK: - MAATask Display Helpers

extension MAATask {
    var displayTitle: String {
        switch self {
        case .startup(let c): c.title
        case .closedown(let c): c.title
        case .recruit(let c): c.title
        case .infrast(let c): c.title
        case .fight(let c): c.title
        case .mall(let c): c.title
        case .award(let c): c.title
        case .switchTheme(let c): c.title
        case .roguelike(let c): c.title
        case .reclamation(let c): c.title
        case .userDataUpdate(let c): c.title
        case .workshopSynthesis(let c): c.title
        }
    }

    var displaySubtitle: String {
        switch self {
        case .startup(let c): c.subtitle
        case .closedown(let c): c.subtitle
        case .recruit(let c): c.subtitle
        case .infrast(let c): c.subtitle
        case .fight(let c): c.subtitle
        case .mall(let c): c.subtitle
        case .award(let c): c.subtitle
        case .switchTheme(let c): c.subtitle
        case .roguelike(let c): c.subtitle
        case .reclamation(let c): c.subtitle
        case .userDataUpdate(let c): c.subtitle
        case .workshopSynthesis(let c): c.subtitle
        }
    }
}
