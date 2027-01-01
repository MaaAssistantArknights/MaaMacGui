//
//  InfrastConfiguration.swift
//  MAA
//
//  Created by hguandl on 16/4/2023.
//

import Foundation

struct InfrastConfiguration: MAATaskConfiguration {
    var type: MAATaskType { .Infrast }

    enum Mode: Int, Codable {
        case `default` = 0
        case custom = 10000
        case rotation = 20000
    }

    enum Facility: String, CaseIterable, Codable {
        case Mfg
        case Trade
        case Power
        case Control
        case Reception
        case Office
        case Recycle
        case Dorm
        case Processing
        case Training
        case AssistantChange
    }

    enum DroneUsage: String, CaseIterable, Codable {
        case NotUse = "_NotUse"
        case Money
        case SyntheticJade
        case CombatRecord
        case PureGold
        case OriginStone
        case Chip
    }

    var mode: Mode

    var facility: [Facility]
    var drones: DroneUsage
    var threshold: Double
    var replenish: Bool

    var dorm_notstationed_enabled: Bool
    var dorm_trust_enabled: Bool

    var continue_training: Bool
    var reception_message_board: Bool

    var filename: String
    var plan_index: Int
    var plan_selection_version: Int = 1

    var title: String {
        type.description
    }

    var subtitle: String {
        if mode != .custom {
            return String(localized: "默认换班")
        }

        if let plan = try? MAAInfrast(path: filename) {
            return plan.title ?? filename
        } else {
            return String(localized: "无法识别配置")
        }
    }

    var summary: String {
        if mode != .custom {
            return String(localized: "单设施最优解")
        }

        guard let plan = try? MAAInfrast(path: filename) else {
            return String(localized: "未知排班")
        }

        if plan_index == -1 {
            guard !plan.plans.isEmpty else {
                return String(localized: "未知排班")
            }
            return plan.timeScheduleLabel()
        }

        if plan.plans.indices.contains(plan_index) {
            return plan.plans[plan_index].name ?? "\(plan_index)"
        } else {
            return String(localized: "未知排班")
        }
    }

    var projectedTask: MAATask {
        .infrast(self)
    }

    typealias Params = Self

    var params: Self {
        guard mode == .custom, plan_index == -1 else {
            return self
        }

        var config = self
        config.plan_index = customPlan?.currentPlanIndex() ?? 0
        return config
    }

    private var customPlan: MAAInfrast? {
        guard mode == .custom else { return nil }
        return try? MAAInfrast(path: filename)
    }
}

extension InfrastConfiguration.Facility: CustomStringConvertible, Identifiable {
    var id: String { rawValue }

    var description: String {
        switch self {
        case .Mfg:
            return String(localized: "制造站")
        case .Trade:
            return String(localized: "贸易站")
        case .Power:
            return String(localized: "发电站")
        case .Control:
            return String(localized: "控制中枢")
        case .Reception:
            return String(localized: "会客室")
        case .Office:
            return String(localized: "办公室")
        case .Recycle:
            return String(localized: "回收站")
        case .Dorm:
            return String(localized: "宿舍")
        case .Processing:
            return String(localized: "加工站")
        case .Training:
            return String(localized: "训练室")
        case .AssistantChange:
            return String(localized: "副手换人")
        }
    }
}

extension InfrastConfiguration.DroneUsage: CustomStringConvertible {
    var description: String {
        switch self {
        case .NotUse:
            return String(localized: "不使用无人机")
        case .Money:
            return String(localized: "贸易站-龙门币")
        case .SyntheticJade:
            return String(localized: "贸易站-合成玉")
        case .CombatRecord:
            return String(localized: "制造站-经验书")
        case .PureGold:
            return String(localized: "制造站-赤金")
        case .OriginStone:
            return String(localized: "制造站-源石碎片")
        case .Chip:
            return String(localized: "制造站-芯片组")
        }
    }
}

extension InfrastConfiguration {
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.mode = try container.decodeIfPresent(InfrastConfiguration.Mode.self, forKey: .mode) ?? .default
        self.facility =
            try container.decodeIfPresent([InfrastConfiguration.Facility].self, forKey: .facility) ?? [
                .Mfg, .Trade, .Control, .Power, .Reception, .Office, .Recycle, .Dorm, .Processing, .Training,
                .AssistantChange,
            ]
        self.drones = try container.decodeIfPresent(InfrastConfiguration.DroneUsage.self, forKey: .drones) ?? .NotUse
        self.threshold = try container.decodeIfPresent(Double.self, forKey: .threshold) ?? 0.3
        self.replenish = try container.decodeIfPresent(Bool.self, forKey: .replenish) ?? false
        self.dorm_notstationed_enabled =
            try container.decodeIfPresent(Bool.self, forKey: .dorm_notstationed_enabled) ?? false
        self.dorm_trust_enabled = try container.decodeIfPresent(Bool.self, forKey: .dorm_trust_enabled) ?? false
        self.filename = try container.decodeIfPresent(String.self, forKey: .filename) ?? ""
        self.plan_index = try container.decodeIfPresent(Int.self, forKey: .plan_index) ?? 0
        self.continue_training = try container.decodeIfPresent(Bool.self, forKey: .continue_training) ?? true
        self.reception_message_board =
            try container.decodeIfPresent(Bool.self, forKey: .reception_message_board) ?? true

        let decodedSelectionVersion =
            try container.decodeIfPresent(Int.self, forKey: .plan_selection_version) ?? 0
        self.plan_selection_version = 1
        if decodedSelectionVersion == 0, self.mode == .custom, self.plan_index >= 0,
            let plan = try? MAAInfrast(path: self.filename), plan.hasPlanPeriods
        {
            self.plan_index = -1
        }
    }
}
