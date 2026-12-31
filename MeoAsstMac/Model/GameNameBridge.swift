//
//  GameNameBridge.swift
//  MAA
//

import Foundation
import OSLog
import SwiftUI

private let logger = Logger(subsystem: "com.hguandl.MeoAsstMac", category: "GameNameBridge")

/// 国服名称与国际服名称的双向对照。
///
/// 配置始终保存国服名称，英文界面显示并接受国际服名称。
/// 对照关系来自 MAA 资源文件，不单独维护。
struct GameNameBridge: Sendable {
    private let globalNames: [String: String]
    private let canonicalNames: [String: String]

    /// 仅保留一一对应的名称，以保证双向转换可逆。
    init(pairs: [(canonical: String, global: String)]) {
        let byCanonical = Dictionary(grouping: pairs, by: \.canonical).mapValues { Set($0.map(\.global)) }
        let byGlobal = Dictionary(grouping: pairs, by: \.global).mapValues { Set($0.map(\.canonical)) }
        let unique = pairs.filter {
            byCanonical[$0.canonical]?.count == 1 && byGlobal[$0.global]?.count == 1
        }
        globalNames = Dictionary(unique.map { ($0.canonical, $0.global) }, uniquingKeysWith: { first, _ in first })
        canonicalNames = Dictionary(unique.map { ($0.global, $0.canonical) }, uniquingKeysWith: { first, _ in first })
    }

    func globalName(for name: String) -> String {
        globalNames[name] ?? name
    }

    func canonicalName(for name: String) -> String {
        canonicalNames[name] ?? name
    }
}

// MARK: - Resources

extension GameNameBridge {
    private static let current = OSAllocatedUnfairLock(initialState: load())

    static var shared: GameNameBridge {
        current.withLock { $0 }
    }

    /// 资源更新后重新读取名称，与 Core 使用的资源保持一致。
    static func reload() {
        let bridge = load()
        current.withLock { $0 = bridge }
    }

    private static func load() -> GameNameBridge {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        do {
            return try GameNameBridge(
                bundled: Bundle.main.resourceURL!.appending(path: "resource"),
                updated: documents.appending(path: "resource"))
        } catch {
            logger.error("Failed to load game names: \(error)")
            return GameNameBridge(pairs: [])
        }
    }

    /// 与 Core 的加载顺序相同，外部资源覆盖内置资源；外部资源可以只包含部分文件。
    init(bundled: URL, updated: URL) throws {
        let global = "global/YoStarEN/resource"
        let canonicalItems = try Self.itemNames(in: [bundled, updated])
        let globalItems = try Self.itemNames(in: [bundled.appending(path: global), updated.appending(path: global)])
        let items = canonicalItems.compactMap { id, name in
            globalItems[id].map { (canonical: name, global: $0) }
        }

        // 支援道具不在 item_index.json 中
        let tools = [(canonical: "荧光棒", global: "Glow Stick")]

        let paradigms = try Self.collapsalParadigms(
            in: [bundled.appending(path: global), updated.appending(path: global)])

        let operators = try Self.operatorNames(in: [bundled, updated])

        self.init(pairs: items + tools + paradigms + operators)
    }

    private struct ItemName: Decodable {
        let name: String
    }

    private struct OcrTask: Decodable {
        let ocrReplace: [[String]]?
    }

    private struct BattleData: Decodable {
        struct Character: Decodable {
            let name: String
            let name_en: String?
        }

        let chars: [String: Character]
    }

    private static func itemNames(in directories: [URL]) throws -> [String: String] {
        try layers(of: "item_index.json", in: directories, as: [String: ItemName].self)
            .reduce(into: [:]) { names, layer in
                names.merge(layer.mapValues(\.name)) { _, updated in updated }
            }
    }

    /// battle_data.json 同时包含召唤物与装置，只取干员。
    private static func operatorNames(in directories: [URL]) throws -> [(canonical: String, global: String)] {
        try layers(of: "battle_data.json", in: directories, as: BattleData.self)
            .reduce(into: [String: BattleData.Character]()) { chars, layer in
                chars.merge(layer.chars) { _, updated in updated }
            }
            .compactMap { id, char in
                guard id.hasPrefix("char_"), let global = char.name_en, !global.isEmpty, global != char.name else {
                    return nil
                }
                return (canonical: char.name, global: global)
            }
    }

    private static func collapsalParadigms(in directories: [URL]) throws -> [(canonical: String, global: String)] {
        let task = "Sami@Roguelike@CheckCollapsalParadigms"
        let replacements = try layers(of: "tasks/Roguelike/Sami.json", in: directories, as: [String: OcrTask].self)
            .compactMap { $0[task]?.ocrReplace }
        return (replacements.last ?? []).compactMap {
            $0.count == 2 ? (canonical: $0[1], global: $0[0]) : nil
        }
    }

    /// 依次读取各目录中的同名文件，内置资源必须存在。
    private static func layers<T: Decodable>(of path: String, in directories: [URL], as type: T.Type) throws -> [T] {
        try directories.enumerated().compactMap { index, directory in
            let url = directory.appending(path: path)
            guard index == 0 || FileManager.default.fileExists(atPath: url.path) else { return nil }
            return try JSONDecoder().decode(type, from: Data(contentsOf: url))
        }
    }
}

// MARK: - Display

extension GameNameBridge {
    private static var showsGlobalNames: Bool {
        Bundle.main.preferredLocalizations.first == "en"
    }

    static func displayName(for name: String) -> String {
        showsGlobalNames ? shared.globalName(for: name) : name
    }
}

extension Binding where Value == [String] {
    /// 按界面语言显示名称，写回时还原为国服名称。
    @MainActor var displayingGameNames: Binding<[String]> {
        Binding {
            wrappedValue.map(GameNameBridge.displayName)
        } set: { newValue in
            wrappedValue = newValue.map(GameNameBridge.shared.canonicalName)
        }
    }
}

// MARK: - Core

extension MAATask {
    /// Core 直接以这些名称匹配游戏画面，因此需与客户端的文字一致。
    func matchingGameText(of client: MAAClientChannel) -> MAATask {
        guard client == .YoStarEN else { return self }

        let globalName = GameNameBridge.shared.globalName
        switch self {
        case .mall(var config):
            config.buy_first = config.buy_first.map(globalName)
            config.blacklist = config.blacklist.map(globalName)
            return .mall(config)
        case .reclamation(var config):
            config.tools_to_craft = config.tools_to_craft.map(globalName)
            return .reclamation(config)
        default:
            return self
        }
    }
}
