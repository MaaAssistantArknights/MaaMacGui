//
//  MAADepot.swift
//  MAA
//
//  Created by hguandl on 19/4/2023.
//

import Foundation
import JBirdCore

struct MAADepot: Equatable, Sendable {
    let done: Bool
    let items: [String: Int]
    let syncTime: Date?

    init(done: Bool, items: [String: Int], syncTime: Date? = nil) {
        self.done = done
        self.items = items
        self.syncTime = syncTime
    }

    /// 排除不计入仓库统计的物品 ID（对齐 WPF）。
    private static let excludedDropItemIDs: Set<String> = [
        "3401",  // 家具
        "3112", "3113", "3114",  // 碳
        "5001",  // 经验
    ]

    /// 返回有效（数量 >= 0）的库存快照；无任何有效物品时返回 nil。
    var validSnapshot: [String: Int]? {
        let valid = items.filter { $0.value >= 0 }
        return valid.isEmpty ? nil : valid
    }

    /// 将关卡掉落增量合并入当前仓库缓存；若无有效更新则返回 nil。
    func mergingDrops(_ drops: [(itemId: String, addQuantity: Int)]) -> MAADepot? {
        guard validSnapshot != nil else { return nil }

        var updated = items
        var hasUpdates = false

        for (itemId, addQuantity) in drops {
            guard !itemId.isEmpty, addQuantity > 0 else { continue }
            guard !Self.excludedDropItemIDs.contains(itemId), Int(itemId) != nil else { continue }

            if let existing = updated[itemId] {
                guard existing >= 0 else { continue }
                updated[itemId] = existing + addQuantity
                hasUpdates = true
            } else {
                updated[itemId] = addQuantity
                hasUpdates = true
            }
        }

        guard hasUpdates else { return nil }
        return MAADepot(done: done, items: updated, syncTime: syncTime)
    }

    /// 加工站合成一件产物后更新本地库存缓存（产物增加、配方消耗的原料扣减）。
    func applyingCraftedItem(itemId: String, count: Int, formula: [String: Int]?) -> MAADepot? {
        guard validSnapshot != nil, !itemId.isEmpty, count > 0 else { return nil }

        var updated = items
        updated[itemId] = max((updated[itemId] ?? 0), 0) + count
        if let formula {
            for (ingredientID, requiredPerCraft) in formula where requiredPerCraft > 0 {
                if let current = updated[ingredientID], current >= 0 {
                    updated[ingredientID] = max(current - requiredPerCraft * count, 0)
                }
            }
        }
        return MAADepot(done: done, items: updated, syncTime: syncTime)
    }
}

extension MAADepot: JSONInitializable {
    init(json: JSON) throws {
        done = try json["done"]
        do {
            items = try json["data"]
        } catch {
            let string: String = try json["data"]
            let data = try JSON(jsonString: string)
            items = try .init(json: data)
        }
        if let syncTimeStr: String = try? json["syncTime"] {
            syncTime = Self.parseISO8601Date(syncTimeStr)
        } else {
            syncTime = nil
        }
    }
}

// MARK: - Persistence

extension MAADepot {
    private struct PersistedPayload: Codable {
        let done: Bool
        let data: [String: Int]
        let syncTime: String?
    }

    static func parseISO8601Date(_ string: String) -> Date? {
        let withFractional = ISO8601DateFormatter()
        withFractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = withFractional.date(from: string) {
            return date
        }
        let standard = ISO8601DateFormatter()
        standard.formatOptions = [.withInternetDateTime]
        return standard.date(from: string)
    }

    static func formatISO8601Date(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }

    static func load(from url: URL) -> MAADepot? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        if let json = try? JSON(data), let parsed = try? MAADepot(json: json) {
            return parsed
        }
        return nil
    }

    func save(to url: URL) throws {
        let directory = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let payload = PersistedPayload(
            done: done,
            data: items.filter { $0.value >= 0 },
            syncTime: syncTime.map(Self.formatISO8601Date))
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let encoded = try encoder.encode(payload)
        try encoded.write(to: url, options: .atomic)
    }
}
