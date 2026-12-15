//
//  StrongholdProtocolSettingsView.swift
//  MAA
//
//  Created by hguandl on 2026/11/22.
//

import SwiftUI

struct StrongholdProtocolSettingsView: View {
    @Binding var params: Any?

    @AppStorage(Configuration.storageKey) private var rawConfig = Data()

    private var config: Configuration {
        Configuration.decode(rawConfig)
    }

    private func field<Value>(_ key: WritableKeyPath<Configuration, Value>) -> Binding<Value> {
        Binding {
            config[keyPath: key]
        } set: { value in
            Configuration.update(key, to: value)
        }
    }

    private func limit(_ key: WritableKeyPath<Configuration, Int?>, fallback: Int, minimum: Int = 0) -> Binding<Int> {
        Binding {
            config[keyPath: key] ?? fallback
        } set: { value in
            Configuration.update(key, to: min(max(minimum, value), 9999))
        }
    }

    var body: some View {
        Form {
            if config.mode != "score" {
                Picker("卫戍协议主题", selection: field(\.theme)) {
                    Text("盟约").tag("Alliance").selectionDisabled()
                    Text("规程").tag("Regulation")
                }
            }
            Picker("模式", selection: field(\.mode)) {
                Text("刷角标（完整通关）").tag("badge")
                Text("刷分（放生速通）").tag("score")
                Text("刷三连（蚀刻章任务）").tag("triple")
            }
            if config.mode == "badge" {
                Picker("角标目标", selection: field(\.target)) {
                    Text("金色角标（通关3次）").tag(3)
                    Text("彩色角标（通关6次）").tag(6)
                }
                TextField("通关局数", value: field(\.runs), format: .number)
            } else if config.mode == "triple" {
                TextField("三连目标", value: limit(\.tripleTarget, fallback: 100), format: .number)
                TextField("升本费用上限", value: limit(\.maxUpgradeCost, fallback: 3, minimum: -1), format: .number)
                Text(
                    "优先购买同名干员，升本费用不超过上限时才升本。\n升本费用上限设为 -1 时不升本，设为 0 时只免费升本。\n失败局的三连也计入进度，达到目标后在本局结算时停止。\n三连目标设为 0 时不限次数。"
                )
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .animation(.default, value: config)
        .onChange(of: config, initial: true) {
            params = config.taskParams
        }
    }
}

private struct Configuration: Codable, Equatable {
    var mode: String
    var theme: String
    var target: Int
    var runs: Int
    var tripleTarget: Int?
    var maxUpgradeCost: Int?

    static let storageKey = "StrongholdProtocolConfiguration"

    static func decode(_ data: Data) -> Configuration {
        (try? JSONDecoder().decode(Configuration.self, from: data))
            ?? Configuration(mode: "badge", theme: "Regulation", target: 3, runs: 60)
    }

    // 各窗口只提交修改的字段，在主线程上合并到最新配置。
    @MainActor
    static func update<Value>(
        _ key: WritableKeyPath<Configuration, Value>, to value: Value, defaults: UserDefaults = .standard
    ) {
        var latest = decode(defaults.data(forKey: storageKey) ?? Data())
        latest[keyPath: key] = value
        if let data = try? JSONEncoder().encode(latest) {
            defaults.set(data, forKey: storageKey)
        }
    }

    var taskParams: [String: Any] {
        switch mode {
        case "triple":
            return [
                "mode": mode,
                "theme": theme,
                "triple_target": tripleTarget ?? 100,
                "max_upgrade_cost": maxUpgradeCost ?? 3,
            ]
        case "score":
            return ["mode": mode]
        default:
            return ["mode": mode, "theme": theme, "target": target, "runs": runs]
        }
    }
}

#Preview {
    StrongholdProtocolSettingsView(params: .constant(nil))
}
