//
//  WorkshopSynthesisSettingsView.swift
//  MAA
//
//  Created by MAA Contributors on 2026/12/27.
//

import SwiftUI

struct WorkshopSynthesisSettingsView: View {
    @Environment(NewViewModel.self) private var newModel
    @Binding var config: WorkshopSynthesisConfiguration

    @State private var materials: [WorkshopMaterial] = []

    private var materialsByID: [String: WorkshopMaterial] {
        Dictionary(uniqueKeysWithValues: materials.map { ($0.id, $0) })
    }

    private var purpleMaterials: [WorkshopMaterial] {
        materials.filter { $0.rarity == 3 }
    }

    private var goldMaterials: [WorkshopMaterial] {
        materials.filter { $0.rarity == 4 }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Form {
                Section {
                    TextField("加工干员", text: $config.operatorName)
                    Toggle("菲亚梅塔恢复疲劳", isOn: $config.useFiammetta)
                    Text("当干员加工至疲劳耗尽（超负荷加工）且仍有未完成目标时，自动前往宿舍由菲亚梅塔恢复满心情后再继续加工一轮。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Divider()

            HStack(spacing: 8) {
                Text("目标囤货材料（按优先级排序）")
                    .font(.headline)

                Spacer()

                Menu("添加紫材") {
                    ForEach(purpleMaterials) { mat in
                        Button(mat.name) {
                            addTarget(mat.id, defaultCount: WorkshopSynthesisConfiguration.defaultPurpleTargetCount)
                        }
                        .disabled(config.targets.contains { $0.id == mat.id })
                    }
                    Divider()
                    Button("一键添加全部紫材") {
                        for mat in purpleMaterials where !config.targets.contains(where: { $0.id == mat.id }) {
                            config.targets.append(
                                .init(id: mat.id, targetCount: WorkshopSynthesisConfiguration.defaultPurpleTargetCount))
                        }
                    }
                }
                .controlSize(.small)

                Menu("添加金材") {
                    ForEach(goldMaterials) { mat in
                        Button(mat.name) {
                            addTarget(mat.id, defaultCount: WorkshopSynthesisConfiguration.defaultGoldTargetCount)
                        }
                        .disabled(config.targets.contains { $0.id == mat.id })
                    }
                    Divider()
                    Button("一键添加全部金材") {
                        for mat in goldMaterials where !config.targets.contains(where: { $0.id == mat.id }) {
                            config.targets.append(
                                .init(id: mat.id, targetCount: WorkshopSynthesisConfiguration.defaultGoldTargetCount))
                        }
                    }
                }
                .controlSize(.small)

                Button("恢复默认") {
                    config.targets = WorkshopSynthesisConfiguration.defaultTargets()
                }
                .controlSize(.small)

                if !config.targets.isEmpty {
                    Button("清空", role: .destructive) {
                        config.targets.removeAll()
                    }
                    .controlSize(.small)
                }
            }

            if config.targets.isEmpty {
                ContentUnavailableView(
                    "尚未添加目标材料",
                    systemImage: "flask",
                    description: Text("点击右上角「添加紫材」或「添加金材」设置各材料的目标库存数量"))
                    .frame(minHeight: 160)
            } else {
                List {
                    ForEach($config.targets) { $target in
                        targetRow(target: $target)
                    }
                    .onMove { from, to in
                        config.targets.move(fromOffsets: from, toOffset: to)
                    }
                }
                .frame(minHeight: 180)
            }

            Text("提示：缺口与原料校验基于已保存的仓库库存数据，建议在队列中将「更新数据（仓库识别）」置于本任务之前。原料不足的材料会自动跳过，不浪费干员心情去合成低级材料。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding()
        .onAppear {
            if materials.isEmpty {
                materials = WorkshopSynthesisConfiguration.eliteMaterials()
            }
        }
    }

    @ViewBuilder
    private func targetRow(target: Binding<WorkshopSynthesisConfiguration.TargetItem>) -> some View {
        let item = target.wrappedValue
        let mat = materialsByID[item.id]
        let rarity = mat?.rarity ?? 3
        let name = mat?.name ?? FightConfiguration.cachedDropItemName(for: item.id)

        HStack(spacing: 10) {
            Text(mat?.rarityLabel ?? "紫")
                .font(.caption2.weight(.bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(rarity >= 4 ? Color.orange : Color.purple, in: Capsule())

            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                    .font(.body.weight(.medium))

                if let snapshot = newModel.depotSnapshot {
                    let have = snapshot[item.id] ?? 0
                    let need = max(item.targetCount - have, 0)
                    let craftable = mat?.maxCraftableCount(in: snapshot) ?? need
                    Text("库存 \(have) · 缺口 \(need) · 原料可合 \(craftable)")
                        .font(.caption)
                        .foregroundStyle(need == 0 ? .green : (craftable == 0 ? .orange : .secondary))
                } else {
                    Text("暂无库存缓存")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            Text("目标")
                .font(.caption)
                .foregroundStyle(.secondary)

            TextField(
                "",
                value: Binding(
                    get: { target.wrappedValue.targetCount },
                    set: { target.wrappedValue.targetCount = max($0, 1) }
                ),
                format: .number
            )
            .textFieldStyle(.roundedBorder)
            .frame(width: 64)
            .multilineTextAlignment(.trailing)

            Button {
                config.targets.removeAll { $0.id == item.id }
            } label: {
                Image(systemName: "minus.circle")
                    .foregroundStyle(.red)
            }
            .buttonStyle(.plain)
            .help("移除该材料")
        }
        .padding(.vertical, 2)
    }

    private func addTarget(_ id: String, defaultCount: Int) {
        guard !config.targets.contains(where: { $0.id == id }) else { return }
        config.targets.append(.init(id: id, targetCount: defaultCount))
    }
}

struct WorkshopSynthesisSettingsView_Previews: PreviewProvider {
    static var previews: some View {
        let viewModel = MAAViewModel()
        WorkshopSynthesisSettingsView(config: .constant(.init()))
            .environment(NewViewModel(parent: viewModel))
    }
}
