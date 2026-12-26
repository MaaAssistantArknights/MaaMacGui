//
//  FightConfiguration.swift
//  MAA
//
//  Created by hguandl on 16/4/2023.
//

import Foundation
import os

struct FightConfiguration: MAATaskConfiguration {
    var type: MAATaskType { .Fight }

    var stage: String
    var medicine: Int?
    var medicine_expire_days: Int
    var stone: Int?
    var times: Int?
    var series: Int?
    var drops: [String: Int]?
    var is_inventory_target: Bool

    var report_to_penguin: Bool
    var penguin_id: String
    var server: String
    var client_type: String
    var DrGrandet: Bool

    var title: String {
        type.description
    }

    var subtitle: String {
        if stage == "" {
            return String(localized: "当前/上次")
        } else {
            return stage
        }
    }

    var summary: String {
        var parts = [String]()

        if let medicine {
            parts.append(String(localized: "理智药") + "\(medicine)")
        }

        if let stone {
            parts.append(String(localized: "源石") + "\(stone)")
        }

        if let times {
            parts.append("\(times)" + String(localized: "次"))
        }

        if let drop = specifiedDrop {
            let name = Self.cachedDropItemName(for: drop.id)
            if is_inventory_target {
                parts.append("\(name)≥\(drop.count)")
            } else {
                parts.append("\(name)×\(drop.count)")
            }
        }

        return parts.joined(separator: ";")
    }

    var projectedTask: MAATask {
        .fight(self)
    }

    var specifiedDrop: (id: String, count: Int)? {
        guard let entry = drops?.first, !entry.key.isEmpty else { return nil }
        return (id: entry.key, count: entry.value)
    }

    var isInventoryTargetEnabled: Bool {
        is_inventory_target && specifiedDrop != nil
    }

    struct Params: Encodable {
        let stage: String
        let medicine: Int?
        let medicine_expire_days: Int
        let stone: Int?
        let times: Int?
        let series: Int?
        let drops: [String: Int]?
        let report_to_penguin: Bool
        let penguin_id: String
        let server: String
        let client_type: String
        let DrGrandet: Bool
    }

    var params: Params {
        makeParams()
    }

    func makeParams(dropsOverride: [String: Int]?? = nil, timesOverride: Int?? = nil) -> Params {
        let effectiveDrops: [String: Int]? =
            if let dropsOverride {
                dropsOverride
            } else if let drops, !drops.isEmpty {
                drops
            } else {
                nil
            }
        let effectiveTimes: Int? = timesOverride ?? times

        return Params(
            stage: stage,
            medicine: medicine,
            medicine_expire_days: medicine_expire_days,
            stone: stone,
            times: effectiveTimes,
            series: series,
            drops: effectiveDrops,
            report_to_penguin: report_to_penguin,
            penguin_id: penguin_id,
            server: server,
            client_type: client_type,
            DrGrandet: DrGrandet)
    }

    // 掉落物品列表
    @MainActor static var dropItems: [(id: String, item: DropItem)] = []
    @MainActor static var id2index: [String: Int] = [:]  // (id -> idx of dropItems)
    private static let dropNameCache = OSAllocatedUnfairLock(initialState: [String: String]())

    static func cachedDropItemName(for id: String) -> String {
        if let cached = dropNameCache.withLock({ $0[id] }) {
            return cached
        }
        let loaded = loadItemIndexNames()
        if !loaded.isEmpty {
            dropNameCache.withLock { $0 = loaded }
            if let name = loaded[id] {
                return name
            }
        }
        return id
    }

    private static func loadItemIndexNames() -> [String: String] {
        let documentsResourceURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?
            .appendingPathComponent("resource")
        let bundleResourceURL = Bundle.main.resourceURL?.appendingPathComponent("resource")
        let candidateBases = [documentsResourceURL, bundleResourceURL].compactMap { $0 }
        for base in candidateBases {
            let url = base.appendingPathComponent("item_index.json")
            if let data = try? Data(contentsOf: url),
                let json = try? JSONDecoder().decode([String: DropItem].self, from: data)
            {
                return json.mapValues(\.name)
            }
        }
        return [:]
    }
    static let _excludedValues = Set([
        3213, 3223, 3233, 3243,  // 双芯片
        3253, 3263, 3273, 3283,  // 双芯片
        7001, 7002, 7003, 7004,  // 许可
        3105, 3131, 3132, 3133,  // 龙骨/加固建材
        6001,  // 演习卷
        4004, 4005,  // 凭证
        3141, 4002,  // 源石
        32001,  // 芯片助剂
        30115,  // 聚合剂
        30125,  // 双极纳米片
        30135,  // D32钢
        30145,  // 晶体电子单元
        30155,  // 烧结核凝晶
        30165,  // 重相位对映体
    ])

    @MainActor static func initDropItems(_ language: String) throws {
        if !dropItems.isEmpty { return }
        let local: String? =
            switch language {
            case "zh-tw": "txwy"
            case "en-us": "YoStarEN"
            case "ja-jp": "YoStarJP"
            case "ko-kr": "YoStarKR"
            default: nil
            }
        let documentsResourceURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?
            .appendingPathComponent("resource")
        let bundleResourceURL = Bundle.main.resourceURL!
            .appendingPathComponent("resource")
        let candidateBases = [documentsResourceURL, bundleResourceURL].compactMap { $0 }

        var resolvedURL: URL?
        for base in candidateBases {
            let mid =
                if let local {
                    base.appendingPathComponent("global")
                        .appendingPathComponent(local)
                        .appendingPathComponent("resource")
                } else {
                    base
                }
            let url = mid.appendingPathComponent("item_index.json")
            if FileManager.default.fileExists(atPath: url.path) {
                resolvedURL = url
                break
            }
        }

        let url =
            resolvedURL
            ?? (local.map {
                bundleResourceURL.appendingPathComponent("global")
                    .appendingPathComponent($0)
                    .appendingPathComponent("resource")
            } ?? bundleResourceURL).appendingPathComponent("item_index.json")
        let data = try Data(contentsOf: url)
        let json = try JSONDecoder().decode([String: DropItem].self, from: data)
        for item in json {
            guard let k = Int(item.key) else { continue }
            guard !_excludedValues.contains(k) else { continue }
            dropItems.append((id: item.key, item: item.value))
        }
        dropItems.sort { $0.1.name.localizedCompare($1.1.name) == .orderedAscending }
        for (idx, item) in dropItems.enumerated() {
            id2index[item.0] = idx
        }
        let nameMap = Dictionary(uniqueKeysWithValues: dropItems.map { ($0.id, $0.item.name) })
        dropNameCache.withLock { $0.merge(nameMap) { _, new in new } }
    }
}

struct DropItem: Codable, Equatable, Sendable {
    let classifyType: String?
    let description: String?
    let icon: String
    let name: String
    let rarity: Int?
    let formula: [String: Int]?
    let sortId: Int
    let usage: String?
}

private enum LegacyCodingKeys: String, CodingKey {
    case expiring_medicine
}

extension FightConfiguration {
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.stage = try container.decodeIfPresent(String.self, forKey: .stage) ?? ""
        self.medicine = try container.decodeIfPresent(Int.self, forKey: .medicine)
        if let days = try container.decodeIfPresent(Int.self, forKey: .medicine_expire_days) {
            medicine_expire_days = days
        } else {
            let legacyContainer = try decoder.container(keyedBy: LegacyCodingKeys.self)
            let medicine = try legacyContainer.decodeIfPresent(Int.self, forKey: .expiring_medicine)
            medicine_expire_days = (medicine ?? 0) > 0 ? 2 : 0
        }
        self.stone = try container.decodeIfPresent(Int.self, forKey: .stone)
        self.times = try container.decodeIfPresent(Int.self, forKey: .times)
        self.series = try container.decodeIfPresent(Int.self, forKey: .series)
        self.drops = try container.decodeIfPresent([String: Int].self, forKey: .drops)
        self.is_inventory_target = try container.decodeIfPresent(Bool.self, forKey: .is_inventory_target) ?? false
        self.report_to_penguin = try container.decodeIfPresent(Bool.self, forKey: .report_to_penguin) ?? false
        self.penguin_id = try container.decodeIfPresent(String.self, forKey: .penguin_id) ?? ""
        self.server = try container.decodeIfPresent(String.self, forKey: .server) ?? "CN"
        self.client_type = try container.decodeIfPresent(String.self, forKey: .client_type) ?? ""
        self.DrGrandet = try container.decodeIfPresent(Bool.self, forKey: .DrGrandet) ?? false
    }
}

extension FightConfiguration {
    var localizedExpiry: LocalizedStringResource {
        switch medicine_expire_days {
        case 0: "不启用"
        case 1: "24小时内"
        case let d: "\(d - 1)天内"
        }
    }
}
