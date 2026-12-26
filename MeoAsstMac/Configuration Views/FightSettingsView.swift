//
//  FightSettingsView.swift
//  MeoAsstMac
//
//  Created by hguandl on 9/10/2022.
//

import SwiftUI

struct FightSettingsView: View {
    @EnvironmentObject private var viewModel: MAAViewModel
    @Environment(NewViewModel.self) private var newModel

    @Binding var config: FightConfiguration
    var taskID: UUID? = nil

    @State private var useCustomStage = false
    @State private var dropItemList: [(name: String, id: String)] = []
    @State private var rememberedDrop: (id: String, count: Int)?
    @State private var rememberedCount = 5

    var body: some View {
        Form {
            Section {
                HStack(spacing: 20) {
                    if useCustomStage || stageNotListed {
                        TextField("关卡名", text: $config.stage)
                    } else {
                        Picker("关卡选择", selection: $config.stage) {
                            Text("当前/上次").tag("")
                            Text("1-7").tag("1-7")
                            Text("CE-6").tag("CE-6")
                            Text("AP-5").tag("AP-5")
                            Text("CA-5").tag("CA-5")
                            Text("LS-6").tag("LS-6")
                            Text("剿灭模式").tag("Annihilation")
                        }
                    }
                    Toggle("手动输入关卡名", isOn: isUsingCustomStage)
                }
                .animation(.default, value: config.stage)
            }

            if useCustomStage || stageNotListed {
                Text("<无忧梦呓>请使用特殊关卡名，如AveMujica-8").foregroundStyle(.secondary)
            }

            Divider()

            Section {
                TextField(value: $config.medicine, format: .number) {
                    Toggle("吃理智药", isOn: useMedicine)
                }

                TextField(value: $config.stone, format: .number) {
                    Toggle("吃源石", isOn: useStone)
                }

                TextField(value: $config.times, format: .number) {
                    Toggle("指定次数", isOn: limitBattles)
                }

                Picker(selection: $config.series) {
                    Text(verbatim: "AUTO").tag(0)
                    ForEach((1...10).reversed(), id: \.self) { i in
                        Text(verbatim: "\(i)").tag(i)
                    }
                    Text("不使用").tag(Int?.none)
                } label: {
                    Toggle("连战次数", isOn: seriesBattles)
                }
            }

            Divider()

            Section {
                Picker(selection: dropItemIdx) {
                    Text("").tag(nil as Int?)
                    ForEach(Array(zip(dropItemList.indices, dropItemList)), id: \.0) {
                        Text($1.0).tag($0 as Int?)
                    }
                } label: {
                    Toggle("指定材料", isOn: dropItemToggle)
                }
                .disabled(isSpecifiedInventoryLocked)

                if dropItemToggle.wrappedValue {
                    Picker("计算方式", selection: $config.is_inventory_target) {
                        Text("刷取数量").tag(false)
                        Text("目标库存").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .disabled(viewModel.status != .idle)

                    TextField(value: dropItemCount, format: .number) {
                        Text(config.is_inventory_target ? "目标库存" : "刷取数量")
                    }
                    .disabled(isSpecifiedInventoryLocked)

                    if config.is_inventory_target {
                        LabeledContent("库存") {
                            Text(currentDropsInventoryText)
                                .foregroundStyle(currentDropsInventoryCount == nil ? .secondary : .primary)
                        }
                        LabeledContent("刷取数量") {
                            Text(effectiveDropsQuantityText)
                                .foregroundStyle(effectiveDropsQuantity == nil ? .secondary : .primary)
                        }
                        Text("参考「实用工具-仓库材料」中保存的库存数据，只补到设定库存为止。可通过「更新数据」任务或「实用工具-仓库材料」同步库存。")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .onAppear {
                do {
                    try FightConfiguration.initDropItems("zh-cn")
                } catch let err {
                    print(String(localized: "Read item_index.json failed: \(err.localizedDescription)"))
                }
                dropItemList = FightConfiguration.dropItems.map {
                    (name: $0.item.name, id: $0.id)
                }
                syncRememberedDrop()
            }
            .onChange(of: taskID) {
                syncRememberedDrop()
            }

            Divider()

            Section {
                LabeledContent {
                    Text(config.localizedExpiry)
                } label: {
                    Stepper("吃临期理智药", value: $config.medicine_expire_days, in: 0...7, step: 1)
                }
                Toggle("博朗台碎石模式", isOn: $config.DrGrandet)
            }

            Divider()

            TextField(text: $config.penguin_id) {
                Toggle("企鹅物流汇报ID", isOn: $config.report_to_penguin)
            }

            Divider()

            DailyStageTipView()
        }
        .padding()
        .animation(.default, value: useCustomStage)
    }

    private var useMedicine: Binding<Bool> {
        Binding {
            config.medicine != nil
        } set: {
            config.medicine = $0 ? 999 : nil
        }
    }

    private var useStone: Binding<Bool> {
        Binding {
            config.stone != nil
        } set: {
            config.stone = $0 ? 0 : nil
        }
    }

    private var limitBattles: Binding<Bool> {
        Binding {
            config.times != nil
        } set: {
            config.times = $0 ? 5 : nil
        }
    }

    private var seriesBattles: Binding<Bool> {
        Binding {
            config.series != nil
        } set: {
            config.series = $0 ? 0 : nil
        }
    }

    private var isSpecifiedInventoryLocked: Bool {
        config.is_inventory_target && viewModel.status != .idle
    }

    private var activeRuntimeState: NewViewModel.InventoryTargetRuntimeState? {
        guard let taskID else { return nil }
        return newModel.inventoryTargetRuntimeStates[taskID]
    }

    private var currentDropsInventoryCount: Int? {
        guard let drop = config.specifiedDrop else { return nil }
        if let runtimeState = activeRuntimeState, runtimeState.dropId == drop.id {
            return runtimeState.startInventory
        }
        guard let snapshot = newModel.depotSnapshot else { return nil }
        return snapshot[drop.id] ?? 0
    }

    private var effectiveDropsQuantity: Int? {
        guard let drop = config.specifiedDrop else { return nil }
        if let runtimeState = activeRuntimeState, runtimeState.dropId == drop.id {
            return runtimeState.effectiveQuantity
        }
        guard let currentInventory = currentDropsInventoryCount else { return nil }
        return max(drop.count - currentInventory, 0)
    }

    private var currentDropsInventoryText: String {
        currentDropsInventoryCount?.formatted(.number) ?? "--"
    }

    private var effectiveDropsQuantityText: String {
        effectiveDropsQuantity?.formatted(.number) ?? "--"
    }

    private func syncRememberedDrop() {
        if let entry = config.drops?.first {
            rememberedDrop = (id: entry.key, count: max(entry.value, 1))
            rememberedCount = max(entry.value, 1)
        } else {
            rememberedDrop = nil
            rememberedCount = 5
        }
    }

    private var currentDrop: (id: String, count: Int)? {
        if let entry = config.drops?.first {
            return (id: entry.key, count: entry.value)
        }
        return rememberedDrop
    }

    private var dropItemIdx: Binding<Int?> {
        Binding {
            guard let id = currentDrop?.id else { return nil }
            return FightConfiguration.id2index[id]
        } set: {
            if let idx = $0 {
                let id = dropItemList[idx].id
                let count = max(currentDrop?.count ?? rememberedCount, 1)
                rememberedDrop = (id: id, count: count)
                rememberedCount = count
                if config.drops != nil {
                    config.drops = [id: count]
                }
            } else {
                rememberedDrop = nil
                if config.drops != nil {
                    config.drops = [:]
                }
            }
        }
    }

    private var dropItemCount: Binding<Int> {
        Binding {
            currentDrop?.count ?? rememberedCount
        } set: {
            let clamped = max($0, 1)
            rememberedCount = clamped
            if let id = currentDrop?.id {
                rememberedDrop = (id: id, count: clamped)
                if config.drops != nil {
                    config.drops = [id: clamped]
                }
            }
        }
    }

    private var dropItemToggle: Binding<Bool> {
        Binding {
            config.drops != nil
        } set: {
            if $0 {
                if let rememberedDrop {
                    config.drops = [rememberedDrop.id: max(rememberedDrop.count, 1)]
                } else {
                    config.drops = [:]
                }
            } else {
                if let entry = config.drops?.first {
                    rememberedDrop = (id: entry.key, count: max(entry.value, 1))
                    rememberedCount = max(entry.value, 1)
                }
                config.drops = nil
            }
        }
    }

    private var isUsingCustomStage: Binding<Bool> {
        Binding {
            useCustomStage || stageNotListed
        } set: { newValue in
            if !newValue {
                config.stage = ""
            }
            useCustomStage = newValue
        }
    }

    private var stageNotListed: Bool { !listedStages.contains(config.stage) }
    private let listedStages = ["", "1-7", "CE-6", "AP-5", "CA-5", "LS-6", "Annihilation"]
}

struct FightSettingsView_Previews: PreviewProvider {
    static var previews: some View {
        let viewModel = MAAViewModel()
        FightSettingsView(config: .constant(.init()))
            .environmentObject(viewModel)
            .environment(NewViewModel(parent: viewModel))
    }
}
