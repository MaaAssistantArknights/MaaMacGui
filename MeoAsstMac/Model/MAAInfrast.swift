//
//  MAAInfrast.swift
//  MAA
//
//  Created by hguandl on 20/4/2023.
//

import SwiftUI

struct MAAInfrast: Codable, Hashable {
    let title: String?
    let description: String?
    let plans: [Plan]

    struct Plan: Codable, Hashable {
        let name: String?
        let description: String?
        let description_post: String?
        let period: [[String]]?

        var hasPeriod: Bool {
            !(period ?? []).isEmpty
        }
    }

    /// 是否有任一计划配置了时间段，可用于按时间自动选择班次。
    var hasPlanPeriods: Bool {
        plans.contains { $0.hasPeriod }
    }
}

extension MAAInfrast {
    init(path: String) throws {
        let url = URL(fileURLWithPath: path)
        let data = try Data(contentsOf: url)
        self = try JSONDecoder().decode(MAAInfrast.self, from: data)
    }

    @ViewBuilder
    func planList(at date: Date) -> some View {
        if hasPlanPeriods {
            Text(timeScheduleLabel(at: date)).tag(-1)
        }
        ForEach(Array(plans.enumerated()), id: \.offset) { index, plan in
            Text(plan.name ?? "\(index)").tag(index)
        }
    }

    /// 返回给定时间所属计划的索引；与 WPF 一致，找不到匹配时回退到第一个计划。
    func currentPlanIndex(at date: Date = .now) -> Int? {
        let now = Self.minutesSinceMidnight(date)
        if let index = plans.firstIndex(where: { plan in
            plan.period?.contains(where: { period in
                guard period.count >= 2,
                    let start = Self.minutesSinceMidnight(period[0]),
                    let end = Self.minutesSinceMidnight(period[1])
                else { return false }
                return start <= now && now <= end
            }) ?? false
        }) {
            return index
        }
        return plans.isEmpty ? nil : 0
    }

    func currentPlan(at date: Date = .now) -> Plan? {
        guard let index = currentPlanIndex(at: date) else { return nil }
        return plans[index]
    }

    /// 与 WPF 的 ｢时间轮换 (计划名)｣ 显示文本保持一致。
    func timeScheduleLabel(at date: Date = .now) -> String {
        let name = currentPlan(at: date)?.name ?? "???"
        return String(format: String(localized: "时间轮换 (%@)"), name)
    }

    private static func minutesSinceMidnight(_ date: Date) -> Int {
        let components = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (components.hour ?? 0) * 60 + (components.minute ?? 0)
    }

    /// 解析 JSON 里的 hh:mm 时间，兼容不补零的写法（如 5:00）。
    private static func minutesSinceMidnight(_ time: String) -> Int? {
        let parts = time.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2,
            let hour = Int(parts[0].trimmingCharacters(in: .whitespaces)),
            let minute = Int(parts[1].trimmingCharacters(in: .whitespaces)),
            (0...23).contains(hour),
            (0...59).contains(minute)
        else { return nil }
        return hour * 60 + minute
    }
}
