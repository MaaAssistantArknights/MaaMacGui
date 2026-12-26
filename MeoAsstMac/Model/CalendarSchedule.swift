//
//  CalendarSchedule.swift
//  MAA
//
//  Created by MAA Contributors on 2026/12/26.
//

import SwiftUI

struct TaskPlan: Codable, Equatable, Identifiable, Sendable {
    enum PlanColor: String, CaseIterable, Codable, Hashable, Sendable {
        case blue
        case purple
        case orange
        case green
        case pink
        case teal

        var color: Color {
            switch self {
            case .blue: .blue
            case .purple: .purple
            case .orange: .orange
            case .green: .green
            case .pink: .pink
            case .teal: .teal
            }
        }

        var localizedName: String {
            switch self {
            case .blue: String(localized: "蓝色")
            case .purple: String(localized: "紫色")
            case .orange: String(localized: "橙色")
            case .green: String(localized: "绿色")
            case .pink: String(localized: "粉色")
            case .teal: String(localized: "青色")
            }
        }
    }

    let id: UUID
    var name: String
    var colorTag: PlanColor
    var tasks: [DailyTask]

    init(id: UUID = UUID(), name: String, colorTag: PlanColor = .blue, tasks: [DailyTask]) {
        self.id = id
        self.name = name
        self.colorTag = colorTag
        self.tasks = tasks
    }
}

enum DayScheduleAssignment: Codable, Equatable, Sendable {
    case plan(UUID)
    case customTasks([DailyTask])
}

struct CalendarSchedule: Codable, Equatable, Sendable {
    var isEnabled: Bool = false
    var plans: [TaskPlan] = []
    /// 星期排班：key 为游戏日星期（0 = 周日, 1 = 周一 ... 6 = 周六），value 为 TaskPlan.id
    var weekdayPlans: [Int: UUID] = [:]
    /// 单日覆盖：key 为 GameDateKey.rawValue（"yyyy-MM-dd"）
    var dateOverrides: [String: DayScheduleAssignment] = [:]

    func plan(id: UUID) -> TaskPlan? {
        plans.first { $0.id == id }
    }

    func resolve(
        for date: Date,
        calendar: HGCalendar,
        defaultTasks: [DailyTask]
    ) -> ResolvedDaySchedule {
        resolve(for: calendar.gameDateKey(for: date), calendar: calendar, defaultTasks: defaultTasks)
    }

    func resolve(
        for key: GameDateKey,
        calendar: HGCalendar,
        defaultTasks: [DailyTask]
    ) -> ResolvedDaySchedule {
        if let override = dateOverrides[key.rawValue] {
            switch override {
            case .customTasks(let customTasks):
                return ResolvedDaySchedule(dateKey: key, source: .dateCustom(key), tasks: customTasks)
            case .plan(let planID):
                if let plan = plan(id: planID) {
                    return ResolvedDaySchedule(dateKey: key, source: .datePlan(key, plan), tasks: plan.tasks)
                }
            }
        }

        let weekday = calendar.weekday(for: key)
        if let planID = weekdayPlans[weekday], let plan = plan(id: planID) {
            return ResolvedDaySchedule(dateKey: key, source: .weekdayPlan(weekday, plan), tasks: plan.tasks)
        }

        return ResolvedDaySchedule(dateKey: key, source: .defaultTasks, tasks: defaultTasks)
    }

    /// 清除指向已删除方案的周排班与单日覆盖引用。
    mutating func removePlanReferences(planID: UUID) {
        weekdayPlans = weekdayPlans.filter { $0.value != planID }
        dateOverrides = dateOverrides.filter { _, assignment in
            if case .plan(let id) = assignment, id == planID {
                return false
            }
            return true
        }
    }
}

struct ResolvedDaySchedule: Equatable {
    enum Source: Equatable {
        case dateCustom(GameDateKey)
        case datePlan(GameDateKey, TaskPlan)
        case weekdayPlan(Int, TaskPlan)
        case defaultTasks
    }

    let dateKey: GameDateKey
    let source: Source
    let tasks: [DailyTask]

    var displayName: String {
        switch source {
        case .dateCustom:
            String(localized: "单日自定义")
        case .datePlan(_, let plan), .weekdayPlan(_, let plan):
            plan.name
        case .defaultTasks:
            String(localized: "默认任务")
        }
    }

    var sourceLabel: String {
        switch source {
        case .dateCustom, .datePlan:
            String(localized: "指定日期")
        case .weekdayPlan:
            String(localized: "周排班")
        case .defaultTasks:
            String(localized: "默认")
        }
    }

    var isDateOverride: Bool {
        switch source {
        case .dateCustom, .datePlan: true
        case .weekdayPlan, .defaultTasks: false
        }
    }

    var accentColor: Color? {
        switch source {
        case .dateCustom:
            .indigo
        case .datePlan(_, let plan), .weekdayPlan(_, let plan):
            plan.colorTag.color
        case .defaultTasks:
            nil
        }
    }

    var enabledTaskCount: Int {
        tasks.filter(\.enabled).count
    }

    /// 提取当日首个已启用的刷理智关卡摘要（用于在月历格子中直观展示）。
    var primaryFightStageSummary: String? {
        for item in tasks where item.enabled {
            if case .fight(let config) = item.task {
                if config.stage.isEmpty {
                    return String(localized: "当前/上次")
                } else if config.stage == "Annihilation" {
                    return String(localized: "剿灭")
                } else {
                    return config.stage
                }
            }
        }
        return nil
    }
}

extension Array where Element == DailyTask {
    /// 克隆任务列表并生成全新 UUID，避免不同方案/日期共享任务标识。
    func clonedWithFreshIDs() -> [DailyTask] {
        map { DailyTask(id: UUID(), task: $0.task, enabled: $0.enabled) }
    }
}
