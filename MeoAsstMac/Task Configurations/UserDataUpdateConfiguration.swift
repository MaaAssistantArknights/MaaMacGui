//
//  UserDataUpdateConfiguration.swift
//  MAA
//
//  Created by MAA Contributors on 2026/12/26.
//

import Foundation

struct UserDataUpdateConfiguration: MAATaskConfiguration {
    enum TriggerInterval: String, CaseIterable, Codable, Hashable, Sendable, CustomStringConvertible {
        case everyTime
        case daily
        case weekly

        var description: String {
            switch self {
            case .everyTime:
                String(localized: "每次")
            case .daily:
                String(localized: "每天")
            case .weekly:
                String(localized: "每周")
            }
        }
    }

    var type: MAATaskType { .UserDataUpdate }

    var update_oper_box: Bool
    var update_depot: Bool
    var trigger_interval: TriggerInterval

    var isTriggered: Bool {
        update_oper_box || update_depot
    }

    func isTriggerDue(lastSyncTime: Date?, calendar: HGCalendar, now: Date = .now) -> Bool {
        switch trigger_interval {
        case .everyTime:
            return true
        case .daily:
            guard let lastSyncTime else { return true }
            return !calendar.isDate(lastSyncTime, inSameDayAs: now)
        case .weekly:
            guard let lastSyncTime else { return true }
            return !calendar.isDate(lastSyncTime, inSameWeekAs: now)
        }
    }

    var title: String {
        type.description
    }

    var subtitle: String {
        var targets = [String]()
        if update_oper_box {
            targets.append(MAATaskType.OperBox.description)
        }
        if update_depot {
            targets.append(MAATaskType.Depot.description)
        }
        if targets.isEmpty {
            return String(localized: "未启用")
        }
        return targets.joined(separator: "、")
    }

    var summary: String {
        trigger_interval.description
    }

    var projectedTask: MAATask {
        .userDataUpdate(self)
    }

    typealias Params = [String: String]

    var params: Params {
        [:]
    }
}

extension UserDataUpdateConfiguration {
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.update_oper_box = try container.decodeIfPresent(Bool.self, forKey: .update_oper_box) ?? true
        self.update_depot = try container.decodeIfPresent(Bool.self, forKey: .update_depot) ?? true
        self.trigger_interval =
            try container.decodeIfPresent(TriggerInterval.self, forKey: .trigger_interval) ?? .everyTime
    }
}
