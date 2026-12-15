//
//  StrongholdProtocolSettingsView.swift
//  MAA
//
//  Created by hguandl on 2026/11/22.
//

import SwiftUI

struct StrongholdProtocolSettingsView: View {
    @Binding var params: Any?

    @AppStorage("StrongholdProtocolConfiguration") private var rawConfig = Data()

    private var config: Binding<Configuration> {
        Binding {
            do {
                return try JSONDecoder().decode(Configuration.self, from: rawConfig)
            } catch {
                return Configuration(mode: "badge", theme: "Regulation", target: 3, runs: 60)
            }
        } set: { newValue in
            do {
                rawConfig = try JSONEncoder().encode(newValue)
            } catch {
                //
            }
        }
    }

    private func limit(_ key: WritableKeyPath<Configuration, Int?>, fallback: Int, minimum: Int = 0) -> Binding<Int> {
        Binding {
            config.wrappedValue[keyPath: key] ?? fallback
        } set: { value in
            config.wrappedValue[keyPath: key] = min(max(minimum, value), 9999)
        }
    }

    var body: some View {
        Form {
            Picker("卫戍协议主题", selection: config.theme) {
                Text("盟约").tag("Alliance").selectionDisabled()
                Text("规程").tag("Regulation")
            }
            Picker("模式", selection: config.mode) {
                Text("刷角标（完整通关）").tag("badge")
                Text("刷分（放生速通）").tag("score")
                Text("刷三连（蚀刻章任务）").tag("triple")
            }
            if config.wrappedValue.mode == "badge" {
                Picker("角标目标", selection: config.target) {
                    Text("金色角标（通关3次）").tag(3)
                    Text("彩色角标（通关6次）").tag(6)
                }
                TextField("通关局数", value: config.runs, format: .number)
            } else if config.wrappedValue.mode == "triple" {
                TextField("三连目标", value: limit(\.tripleTarget, fallback: 100), format: .number)
                TextField("升本费用上限", value: limit(\.maxUpgradeCost, fallback: 3, minimum: -1), format: .number)
                Text("优先购买同名干员，升本费用不超过上限时才升本。\n升本费用上限设为 -1 时不升本，设为 0 时只免费升本。\n失败局的三连也计入进度，达到目标后在本局结算时停止。\n三连目标设为 0 时不限次数。")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .animation(.default, value: config.wrappedValue)
        .onChange(of: config.wrappedValue, initial: true) {
            params = config.wrappedValue.taskParams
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
