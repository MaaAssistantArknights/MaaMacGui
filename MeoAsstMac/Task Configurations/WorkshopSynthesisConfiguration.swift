//
//  WorkshopSynthesisConfiguration.swift
//  MAA
//
//  Created by MAA Contributors on 2026/12/27.
//

import Foundation
import os

struct WorkshopMaterial: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let rarity: Int  // 3 = 紫材(T4), 4 = 金材(T5)
    let sortId: Int
    let formula: [String: Int]

    var rarityLabel: String {
        switch rarity {
        case 4: String(localized: "金")
        case 3: String(localized: "紫")
        default: "T\(rarity + 1)"
        }
    }

    /// 根据当前库存计算当前原料最多可直接合成的数量（不递归合成下级材料）。
    func maxCraftableCount(in depot: [String: Int]) -> Int {
        guard !formula.isEmpty else { return 0 }
        var limit = Int.max
        for (subID, required) in formula where required > 0 {
            let have = max(depot[subID] ?? 0, 0)
            limit = min(limit, have / required)
        }
        return limit == Int.max ? 0 : limit
    }
}

struct WorkshopSynthesisConfiguration: MAATaskConfiguration {
    struct TargetItem: Codable, Hashable, Identifiable, Sendable {
        let id: String
        var targetCount: Int
    }

    var type: MAATaskType { .WorkshopSynthesis }

    var operatorName: String
    var useFiammetta: Bool
    var targets: [TargetItem]

    var title: String {
        type.description
    }

    var subtitle: String {
        let op = operatorName.trimmingCharacters(in: .whitespacesAndNewlines)
        let displayOp = op.isEmpty ? "年" : op
        if useFiammetta {
            return "\(displayOp) + " + String(localized: "菲亚梅塔")
        }
        return displayOp
    }

    var summary: String {
        if targets.isEmpty {
            return String(localized: "未配置目标")
        }
        return String(localized: "\(targets.count)种材料")
    }

    var projectedTask: MAATask {
        .workshopSynthesis(self)
    }

    struct CoreItem: Encodable, Sendable {
        let id: String
        let count: Int
    }

    struct Params: Encodable, Sendable {
        let enable: Bool
        let `operator`: String
        let use_fiammetta: Bool
        let items: [CoreItem]
    }

    var params: Params {
        makeCoreParams(items: targets.map { CoreItem(id: $0.id, count: max($0.targetCount, 1)) })
    }

    func makeCoreParams(items: [CoreItem], enable: Bool? = nil) -> Params {
        let trimmedOp = operatorName.trimmingCharacters(in: .whitespacesAndNewlines)
        let op = trimmedOp.isEmpty ? "年" : trimmedOp
        return Params(
            enable: enable ?? !items.isEmpty,
            operator: op,
            use_fiammetta: useFiammetta,
            items: items)
    }

    /// 结合当前仓库库存快照与材料配方，按优先级顺序计算每种目标紫/金材料本次需要且原料足够直接合成的数量。
    func computeCraftableItems(depotSnapshot: [String: Int]) -> [CoreItem] {
        let catalog = Self.materialsByID()
        var simulatedDepot = depotSnapshot
        var result = [CoreItem]()

        for target in targets where target.targetCount > 0 {
            let have = max(simulatedDepot[target.id] ?? 0, 0)
            let deficit = max(target.targetCount - have, 0)
            guard deficit > 0 else { continue }

            let craftable: Int
            if let mat = catalog[target.id], !mat.formula.isEmpty {
                craftable = min(deficit, mat.maxCraftableCount(in: simulatedDepot))
                if craftable > 0 {
                    for (subID, required) in mat.formula where required > 0 {
                        let cur = max(simulatedDepot[subID] ?? 0, 0)
                        simulatedDepot[subID] = max(cur - required * craftable, 0)
                    }
                    simulatedDepot[target.id] = have + craftable
                }
            } else {
                craftable = deficit
            }

            if craftable > 0 {
                result.append(CoreItem(id: target.id, count: craftable))
            }
        }

        return result
    }
}

extension WorkshopSynthesisConfiguration {
    static let defaultPurpleTargetCount = 20
    static let defaultGoldTargetCount = 5

    static func defaultTargets() -> [TargetItem] {
        eliteMaterials().map { mat in
            TargetItem(
                id: mat.id,
                targetCount: mat.rarity >= 4 ? defaultGoldTargetCount : defaultPurpleTargetCount)
        }
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.operatorName = try container.decodeIfPresent(String.self, forKey: .operatorName) ?? "年"
        self.useFiammetta = try container.decodeIfPresent(Bool.self, forKey: .useFiammetta) ?? true
        self.targets = try container.decodeIfPresent([TargetItem].self, forKey: .targets) ?? Self.defaultTargets()
    }
}

// MARK: - Purple / Gold Elite Material Catalog

extension WorkshopSynthesisConfiguration {
    private static let chipCatalystID = "32001"
    private static let materialCache = OSAllocatedUnfairLock(initialState: [WorkshopMaterial]())

    static func eliteMaterials() -> [WorkshopMaterial] {
        let cached = materialCache.withLock { $0 }
        if !cached.isEmpty {
            return cached
        }
        let loaded = loadEliteMaterials()
        if !loaded.isEmpty {
            materialCache.withLock { $0 = loaded }
        }
        return loaded
    }

    static func materialsByID() -> [String: WorkshopMaterial] {
        Dictionary(uniqueKeysWithValues: eliteMaterials().map { ($0.id, $0) })
    }

    static func formula(for itemID: String) -> [String: Int]? {
        materialsByID()[itemID]?.formula
    }

    private static func loadEliteMaterials() -> [WorkshopMaterial] {
        let documentsResourceURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?
            .appendingPathComponent("resource")
        let bundleResourceURL = Bundle.main.resourceURL?.appendingPathComponent("resource")
        let candidateBases = [documentsResourceURL, bundleResourceURL].compactMap { $0 }

        for base in candidateBases {
            let url = base.appendingPathComponent("item_index.json")
            guard let data = try? Data(contentsOf: url),
                let items = try? JSONDecoder().decode([String: DropItem].self, from: data)
            else {
                continue
            }

            var list = [WorkshopMaterial]()
            for (id, item) in items {
                guard Int(id) != nil,
                    item.classifyType == "MATERIAL",
                    (100000..<200000).contains(item.sortId),
                    let rarity = item.rarity,
                    rarity == 3 || rarity == 4,
                    let formula = item.formula,
                    !formula.isEmpty,
                    formula[chipCatalystID] == nil
                else {
                    continue
                }
                list.append(
                    WorkshopMaterial(
                        id: id,
                        name: item.name,
                        rarity: rarity,
                        sortId: item.sortId,
                        formula: formula))
            }

            list.sort {
                if $0.rarity != $1.rarity {
                    return $0.rarity < $1.rarity  // 先紫材(3)后金材(4)
                }
                return $0.sortId < $1.sortId
            }
            return list
        }

        return []
    }
}
