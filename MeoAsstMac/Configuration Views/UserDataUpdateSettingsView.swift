//
//  UserDataUpdateSettingsView.swift
//  MAA
//
//  Created by MAA Contributors on 2026/12/26.
//

import SwiftUI

struct UserDataUpdateSettingsView: View {
    @Environment(NewViewModel.self) private var newModel
    @Binding var config: UserDataUpdateConfiguration

    var body: some View {
        Form {
            Section {
                Toggle("干员识别", isOn: $config.update_oper_box)
                if let syncTime = newModel.lastOperBoxSyncTime {
                    Text("上次同步时间：\(syncTime.formatted(date: .numeric, time: .shortened))")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }

            Divider()

            Section {
                Toggle("仓库识别", isOn: $config.update_depot)
                if let syncTime = newModel.lastDepotSyncTime {
                    Text("上次同步时间：\(syncTime.formatted(date: .numeric, time: .shortened))")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }

            Divider()

            Section {
                Picker("触发间隔", selection: $config.trigger_interval) {
                    ForEach(UserDataUpdateConfiguration.TriggerInterval.allCases, id: \.self) { interval in
                        Text(interval.description).tag(interval)
                    }
                }
            }
        }
        .padding()
    }
}

struct UserDataUpdateSettingsView_Previews: PreviewProvider {
    static var previews: some View {
        let viewModel = MAAViewModel()
        UserDataUpdateSettingsView(config: .constant(.init()))
            .environment(NewViewModel(parent: viewModel))
    }
}
