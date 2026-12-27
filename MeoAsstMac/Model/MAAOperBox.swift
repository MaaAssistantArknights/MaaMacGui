//
//  MAAOperBox.swift
//  MAA
//
//  Created by hguandl on 22/4/2023.
//

import JBird
import SwiftUI

@JSONRepresentable struct MAAOperBox: Hashable {
    let done: Bool
    let all_opers: [Oper]
    let own_opers: [OwnedOper]

    @JSONRepresentable struct Oper: Identifiable, Hashable {
        let id: String
        let own: Bool
        let name: String
        let rarity: Int
    }

    @JSONRepresentable struct OwnedOper: Identifiable, Hashable {
        let id: String
        let own: Bool
        let name: String
        let rarity: Int

        let elite: Int
        let level: Int
        let potential: Int
    }
}

extension MAAOperBox.OwnedOper: Comparable {
    static func < (lhs: MAAOperBox.OwnedOper, rhs: MAAOperBox.OwnedOper) -> Bool {
        for predicate in sortPredicates {
            switch (predicate(lhs, rhs), predicate(rhs, lhs)) {
            case (true, _):
                return true
            case (_, true):
                return false
            case (false, false):
                break
            }
        }
        return false
    }

    private static let sortPredicates: [@Sendable (Self, Self) -> Bool] = [
        { $0.elite > $1.elite },
        { $0.level > $1.level },
        { $0.rarity > $1.rarity },
        { $0.id < $1.id },
    ]
}

extension MAAOperBox.OwnedOper {
    @ViewBuilder var label: some View {
        HStack(spacing: 20) {
            Text(name)
            Text("精英\(elite) Lv\(level) 潜能\(potential)")
                .foregroundStyle(.secondary)
        }
    }
}

// MARK: - Persistence

extension MAAOperBox {
    static func load(from url: URL) -> (operBox: MAAOperBox, syncTime: Date?)? {
        guard let data = try? Data(contentsOf: url),
            let json = try? JSON(data),
            let operBox = try? MAAOperBox(json: json)
        else {
            return nil
        }
        let syncTime: Date?
        if let syncTimeStr: String = try? json["syncTime"] {
            syncTime = MAADepot.parseISO8601Date(syncTimeStr)
        } else {
            syncTime = nil
        }
        return (operBox, syncTime)
    }

    func save(to url: URL, syncTime: Date?) throws {
        let directory = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let json = JSON {
            "done" => done
            "all_opers" => all_opers
            "own_opers" => own_opers
            if let syncTime {
                "syncTime" => MAADepot.formatISO8601Date(syncTime)
            }
        }
        let data = try json.serialize()
        try data.write(to: url, options: .atomic)
    }
}
