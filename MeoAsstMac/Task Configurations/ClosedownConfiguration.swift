//
//  ClosedownConfiguration.swift
//  MAA
//
//  Created by hguandl on 2024/7/22.
//

import Foundation

struct ClosedownConfiguration: MAATaskConfiguration {
    var type: MAATaskType { .CloseDown }

    var client_type: MAAClientChannel
    var closeEmulator = false

    var title: String {
        type.description
    }

    var subtitle: String {
        String(localized: "请确保这是最后一个任务")
    }

    var summary: String {
        ""
    }

    var projectedTask: MAATask {
        .closedown(self)
    }

    var params: [String: MAAClientChannel] {
        ["client_type": client_type]
    }
}

extension ClosedownConfiguration {
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.client_type = try container.decodeIfPresent(MAAClientChannel.self, forKey: .client_type) ?? .Official
        self.closeEmulator = try container.decodeIfPresent(Bool.self, forKey: .closeEmulator) ?? false
    }
}
