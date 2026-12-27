//
//  NewViewModel.swift
//  MAA
//
//  Created by hguandl on 2026/8/8.
//

import Combine
import Foundation
import Observation

// TODO: Mirgrate all bridges
@Observable final class NewViewModel {
    private(set) var copilot = CopilotContext()

    /// A unique token that changes whenever a copilot task starts.
    ///
    /// Observe changes to this value to detect the start of a copilot task.
    private(set) var copilotStartToken: UUID?

    /// The progress of the current copilot download.
    ///
    /// A `nil` value indicates that no download is in progress.
    /// Progress is updated only for copilot sets, based on the number of copilots downloaded.
    ///
    /// Cancellation is not currently supported.
    private(set) var copilotDownloadProgress: Progress?

    /// The URL of the most recently imported copilot.
    ///
    /// Observe this value to update and select the corresponding list entry after an import.
    var lastImportedCopilot: URL?

    // MARK: - Log

    struct SanityReport: Sendable {
        let current: Int
        let maximum: Int
        let reportedAt: Date?
    }

    struct FightReport: Sendable {
        let sanityCost: Int?
        let series: Int?
        let timesFinished: Int?
        let finished: Bool?
    }

    struct InventoryTargetRuntimeState: Equatable, Sendable {
        let dropId: String
        let startInventory: Int
        let effectiveQuantity: Int
    }

    private(set) var logs = [MAALog]()
    var trackTail = false
    @ObservationIgnored private var logStoreContinuation: AsyncStream<MAALog>.Continuation?
    @ObservationIgnored private var logStoreTask: Task<Void, Never>?

    var screencapCost: (min: Int, max: Int, avg: Int)?
    @ObservationIgnored var lastScreencapWarningLevel = 0
    @ObservationIgnored var hasPrintedFPSHighTip = false
    @ObservationIgnored var taskStartTime: Date?
    @ObservationIgnored var sanityReport: SanityReport?
    @ObservationIgnored var fightReport: FightReport?
    @ObservationIgnored var stoneUsedTimes = 0
    @ObservationIgnored var recruitConfirmTimes = 0

    // MARK: - Recognition

    private(set) var depot: MAADepot?
    private(set) var lastDepotSyncTime: Date?
    private(set) var operBox: MAAOperBox?
    private(set) var lastOperBoxSyncTime: Date?

    /// 运行中按日常任务 UUID 冻结的目标库存显示状态（开始时捕获，结束时清空）。
    private(set) var inventoryTargetRuntimeStates: [UUID: InventoryTargetRuntimeState] = [:]

    var depotSnapshot: [String: Int]? {
        depot?.validSnapshot
    }

    private static var userDataDirectory: URL {
        FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first!
            .appending(path: "data", directoryHint: .isDirectory)
    }

    private static var depotDataURL: URL {
        userDataDirectory.appending(path: "DepotData.json", directoryHint: .notDirectory)
    }

    private static var operBoxDataURL: URL {
        userDataDirectory.appending(path: "OperBoxData.json", directoryHint: .notDirectory)
    }

    // MARK: - Bridges to Old View Model

    private let parent: MAAViewModel

    @ObservationIgnored private var cancellables = Set<AnyCancellable>()

    @MainActor var status: MAAViewModel.Status {
        access(keyPath: \.status)
        return parent.status
    }

    var dailyTasksDetailMode = MAAViewModel.DailyTasksDetailMode.log

    @MainActor init(parent: MAAViewModel) {
        self.parent = parent
        parent.logStore = self

        do {
            let dir = FileManager.default
                .urls(for: .applicationSupportDirectory, in: .userDomainMask)
                .first!.appending(path: "debug/")
            try FileManager.default.createDirectory(
                at: dir, withIntermediateDirectories: true)
            let fileLogger = try FileLogger(url: dir.appending(path: "gui.log"))

            let (stream, continuation) = AsyncStream<MAALog>.makeStream()
            logStoreContinuation = continuation

            logStoreTask = Task.detached(name: "LogStore") {
                for await entry in stream {
                    fileLogger.write(entry)
                }
            }
        } catch {
            let content = String(localized: "日志文件出错: \(error.localizedDescription)")
            logs.append(.init(date: .now, content: content, color: .error))
        }

        parent.$status.sink { [weak self] _ in
            self?.withMutation(keyPath: \.status) {}
        }
        .store(in: &cancellables)

        loadPersistedUserData()
    }

    private func loadPersistedUserData() {
        if let savedDepot = MAADepot.load(from: Self.depotDataURL) {
            depot = savedDepot
            lastDepotSyncTime = savedDepot.syncTime
        }
        if let savedOperBox = MAAOperBox.load(from: Self.operBoxDataURL) {
            operBox = savedOperBox.operBox
            lastOperBoxSyncTime = savedOperBox.syncTime
        }
    }

    deinit {
        logStoreContinuation?.finish()
    }

    nonisolated(nonsending) func waitLogStoreToFinish() async {
        logStoreContinuation?.finish()
        logStoreContinuation = nil
        await logStoreTask?.value
    }
}

// MARK: - Copilot Bridges

extension NewViewModel {
    nonisolated(nonsending) func stop() async throws {
        try await parent.stop()
    }

    nonisolated(nonsending) func startCopilot() async throws {
        copilotStartToken = UUID()

        var config = copilot.config
        let type: MAATaskType

        if copilot.category == .list {
            guard let kind = copilot.copilotSet?.kind else {
                return
            }

            config.filename = nil
            config.copilot_list = copilot.copilotList.filter(\.isOn).map {
                .init(
                    filename: $0.url.path(percentEncoded: false),
                    nav_name_override: nil,
                    is_raid: $0.isRaid ?? false)
            }

            switch kind {
            case .regular:
                type = .Copilot
            case .sss:
                type = .SSSCopilot
            case .paradox:
                type = .ParadoxCopilot
            }
        } else {
            switch copilot.content {
            case .copilot(let url, let kind, _):
                config.filename = url.path(percentEncoded: false)
                switch kind {
                case .regular:
                    type = .Copilot
                case .sss:
                    type = .SSSCopilot
                case .paradox:
                    type = .ParadoxCopilot
                }
            default:
                return
            }
        }

        guard let params = try? config.jsonString() else {
            return
        }

        try await parent.startCopilot(type: type, params: params)
    }

    nonisolated(nonsending) func recognizeVideo(url: URL) async throws {
        try await parent.recognizeVideo(video: url)
    }
}

// MARK: - PRTS Copilot Downloader

extension NewViewModel {
    nonisolated(nonsending) func downloadCopilot(code: PRTSCode) async {
        let progress = Progress()
        copilotDownloadProgress = progress
        defer { copilotDownloadProgress = nil }

        do {
            switch code {
            case .copilot(let id):
                lastImportedCopilot = try await MAACopilot.download(id: id, toDirectory: .externalCopilotDirectory)
            case .set(let setID):
                lastImportedCopilot = try await CopilotSetData.download(id: setID, progress: progress)
            }
        } catch {
            print(error)
        }
    }
}

// MARK: - Log Store

protocol LogStore: AnyObject {
    func appendLog(_ entry: MAALog)
    func clearLogs()
    func setLastImportedCopilot(_ url: URL)
    @discardableResult func updateDepot(_ depot: MAADepot, updateSyncTime: Bool) -> Bool
    @discardableResult func mergeDepotDrops(_ drops: [(itemId: String, addQuantity: Int)]) -> Bool
    @discardableResult func applyCraftedItem(itemId: String, count: Int, formula: [String: Int]?) -> Bool
    @discardableResult func updateOperBox(_ operBox: MAAOperBox, updateSyncTime: Bool) -> Bool
    func setDailyTasksDetailMode(_ mode: MAAViewModel.DailyTasksDetailMode)
    func setInventoryTargetRuntimeState(_ state: NewViewModel.InventoryTargetRuntimeState?, for taskID: UUID)
    func clearInventoryTargetRuntimeStates()

    var depotSnapshot: [String: Int]? { get }
    var lastDepotSyncTime: Date? { get }
    var lastOperBoxSyncTime: Date? { get }
    var screencapCost: (min: Int, max: Int, avg: Int)? { get set }
    var lastScreencapWarningLevel: Int { get set }
    var hasPrintedFPSHighTip: Bool { get set }
    var recruitConfirmTimes: Int { get set }
    var stoneUsedTimes: Int { get set }
    var taskStartTime: Date? { get set }
    var sanityReport: NewViewModel.SanityReport? { get set }
    var fightReport: NewViewModel.FightReport? { get set }
}

extension NewViewModel: LogStore {
    func appendLog(_ entry: MAALog) {
        logs.append(entry)
        logStoreContinuation?.yield(entry)
    }

    func clearLogs() {
        logs.removeAll()
    }

    func setLastImportedCopilot(_ url: URL) {
        lastImportedCopilot = url
    }

    @discardableResult
    func updateDepot(_ newDepot: MAADepot, updateSyncTime: Bool) -> Bool {
        // 识别回调结果为空说明识别异常（如误进其他界面），保留原有库存与同步时间
        if newDepot.items.isEmpty && updateSyncTime {
            return false
        }

        if newDepot.done {
            if updateSyncTime {
                lastDepotSyncTime = .now
            } else if let syncTime = newDepot.syncTime {
                lastDepotSyncTime = syncTime
            }
            let persisted = MAADepot(done: true, items: newDepot.items, syncTime: lastDepotSyncTime)
            self.depot = persisted
            try? persisted.save(to: Self.depotDataURL)
        } else {
            self.depot = MAADepot(done: false, items: newDepot.items, syncTime: lastDepotSyncTime)
        }

        return true
    }

    @discardableResult
    func mergeDepotDrops(_ drops: [(itemId: String, addQuantity: Int)]) -> Bool {
        guard let currentDepot = depot,
            let updated = currentDepot.mergingDrops(drops)
        else {
            return false
        }
        self.depot = updated
        try? updated.save(to: Self.depotDataURL)
        return true
    }

    @discardableResult
    func applyCraftedItem(itemId: String, count: Int, formula: [String: Int]?) -> Bool {
        guard let currentDepot = depot,
            let updated = currentDepot.applyingCraftedItem(itemId: itemId, count: count, formula: formula)
        else {
            return false
        }
        self.depot = updated
        try? updated.save(to: Self.depotDataURL)
        return true
    }

    @discardableResult
    func updateOperBox(_ newOperBox: MAAOperBox, updateSyncTime: Bool) -> Bool {
        if newOperBox.done && newOperBox.own_opers.isEmpty && newOperBox.all_opers.isEmpty && updateSyncTime {
            return false
        }

        self.operBox = newOperBox

        if newOperBox.done {
            if updateSyncTime {
                lastOperBoxSyncTime = .now
            }
            try? newOperBox.save(to: Self.operBoxDataURL, syncTime: lastOperBoxSyncTime)
        }

        return true
    }

    func setDailyTasksDetailMode(_ mode: MAAViewModel.DailyTasksDetailMode) {
        dailyTasksDetailMode = mode
    }

    func setInventoryTargetRuntimeState(_ state: InventoryTargetRuntimeState?, for taskID: UUID) {
        inventoryTargetRuntimeStates[taskID] = state
    }

    func clearInventoryTargetRuntimeStates() {
        inventoryTargetRuntimeStates.removeAll()
    }
}
