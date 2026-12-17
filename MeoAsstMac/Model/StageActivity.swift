//
//  StageActivity.swift
//  MAA
//
//  Created by hguandl on 2026/9/11.
//

import Foundation

extension MAAStageActivity {
    struct SideStory: Decodable, Hashable {
        let Activity: Schedule?
        let MinimumRequired: String?
        let Stages: [Entry<Stage>]
    }

    struct Stage: Decodable, Hashable {
        let Display: String?
        let Value: String
        let Drop: String?
        let Activity: Schedule?
        let MinimumRequired: String?

        func label(itemNames: [String: String]) -> String {
            let name = Display.flatMap { $0.isEmpty ? nil : $0 } ?? Value
            guard let Drop, !Drop.isEmpty else { return name }
            let item = itemNames[Drop].flatMap { $0.isEmpty ? nil : $0 } ?? Drop
            return "\(name) · \(item)"
        }
    }

    struct Schedule: Decodable, Hashable {
        let StageName: String?
        let Tip: String?
        let UtcStartTime: String
        let UtcExpireTime: String
        let TimeZone: Double

        func contains(_ date: Date) -> Bool {
            guard (-18...18).contains(TimeZone),
                let zone = Foundation.TimeZone(secondsFromGMT: Int(TimeZone * 3600))
            else { return false }
            let parser = Date.ParseStrategy(
                format:
                    "\(year: .defaultDigits)/\(month: .twoDigits)/\(day: .twoDigits) \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits):\(second: .twoDigits)",
                locale: Locale(identifier: "en_US_POSIX"), timeZone: zone, isLenient: false)
            guard let start = try? parser.parse(UtcStartTime), let end = try? parser.parse(UtcExpireTime) else {
                return false
            }
            return start <= date && date <= end
        }
    }

    struct StageGroup: Identifiable {
        let id: String
        let title: String
        let stages: [Stage]
    }

    func activeStageGroups(at date: Date, version: String, excluding permanent: Set<String>) -> [StageGroup] {
        var seen = permanent
        return sideStoryStage.keys.sorted().compactMap { key in
            guard let group = sideStoryStage[key] else { return nil }
            let isOpen = group.Activity?.contains(date) ?? false
            let stages = group.Stages.compactMap(\.value).filter { stage in
                let required = stage.MinimumRequired ?? group.MinimumRequired
                return (stage.Activity?.contains(date) ?? isOpen)
                    && Self.supports(required, version: version)
                    && !stage.Value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    && seen.insert(stage.Value).inserted
            }
            guard !stages.isEmpty else { return nil }
            return StageGroup(id: key, title: group.Activity?.StageName ?? group.Activity?.Tip ?? key, stages: stages)
        }
    }

    private static func supports(_ minimum: String?, version: String) -> Bool {
        guard let minimum else { return true }
        // Release builds sort after their prereleases. Ignore build metadata and the optional v prefix.
        func parts(_ value: String) -> [Substring] {
            value.drop(while: { $0 == "v" }).prefix(while: { $0 != "+" }).split(separator: "-", maxSplits: 1)
        }
        let current = parts(version)
        let required = parts(minimum)
        guard let lhs = current.first, let rhs = required.first,
            lhs.first?.isNumber == true, rhs.first?.isNumber == true
        else { return false }
        let order = String(lhs).compare(String(rhs), options: .numeric)
        if order != .orderedSame { return order == .orderedDescending }
        if current.count == 1 { return true }
        return required.count == 2
            && String(current[1]).compare(String(required[1]), options: .numeric) != .orderedAscending
    }
}

struct StageActivityContext {
    let channel: MAAClientChannel
    let activities: MAAStageActivity?
}

extension StageActivityContext {
    func resourceCollectionStageIsOpen(at date: Date, in weekdays: [Int]?) -> Bool {
        if let weekdays, !weekdays.contains(channel.calendar.weekday(for: date)) {
            return false
        }
        return true
    }
}
