//
//  MAAViewModel.swift
//  MAA
//
//  Created by hguandl on 13/4/2023.
//

import Combine
import IOKit.pwr_mgt
import SwiftUI

@MainActor class MAAViewModel: ObservableObject {
    // MARK: - Core Status

    enum Status: Equatable {
        case busy
        case idle
        case pending
    }

    var medicineUsedTimes = 0
    var expiringMedicineUsedTimes = 0

    @Published private(set) var status = Status.idle

    private var wakeupAssertionID: UInt32?
    private var awakeAssertionID: UInt32?
    private var handle: MAAHandle?
    private var cancellables = Set<AnyCancellable>()

    // MARK: - Core Callback

    private var messageTask: Task<Void, Never>?
    weak var logStore: (any LogStore)?

    // MARK: - Daily Tasks

    @AppStorage("DailyTaskProfile") var dailyTaskProfile = "Default"

    enum DailyTasksDetailMode: Hashable {
        case taskConfig
        case log
        case timerConfig
    }

    @Published var tasks = [DailyTask]()
    @Published var taskIDMap: [Int32: UUID] = [:]
    @Published var newTaskAdded = false
    @Published var calendarSchedule = CalendarSchedule()
    /// 在 `AsstLoadResource` 完成后通过 `refreshCapabilities()` 动态探测更新。
    @Published private(set) var isWorkshopSynthesisSupported = false
    private var taskCoreIDs: [UUID: [Int32]] = [:]
    private var coreTaskStatus: [Int32: TaskStatus] = [:]
    private var queuedInventoryTargetFightCoreIDs: [Int32] = []
    private var loggedInventoryTargetFightCoreIDs: Set<Int32> = []
    private var queuedWorkshopSynthesisCoreIDs: [Int32] = []

    enum ActiveRunSource: Equatable {
        case defaultTasks
        case calendarPlan(UUID)
        case calendarDateCustom(GameDateKey)
    }

    private var activeRunSource: ActiveRunSource = .defaultTasks

    var calendarScheduleURL: URL {
        Self.userDirectory.appendingPathComponent("CalendarSchedule.plist", isDirectory: false)
    }

    enum TaskStatus: Equatable {
        case cancel
        case failure
        case running
        case success
    }

    @Published var taskStatus: [UUID: TaskStatus] = [:]

    var tasksDirectory: URL {
        Self.userDirectory.appendingPathComponent("DailyTasks", isDirectory: true)
    }

    var tasksURL: URL {
        tasksDirectory.appendingPathComponent(dailyTaskProfile, isDirectory: false)
            .appendingPathExtension("plist")
    }

    @AppStorage("MAAScheduledDailyTaskTimer") var serializedScheduledDailyTaskTimers: String?

    struct DailyTaskTimer: Codable {
        let id: UUID
        var hour: Int
        var minute: Int
        var isEnabled: Bool
    }

    @Published var scheduledDailyTaskTimers: [DailyTaskTimer] = []

    // MARK: - OTA Resources

    @Published private var stageActivities = [String: MAAStageActivity]()

    var stageActivity: MAAStageActivity? {
        stageActivities[clientChannel.rawValue]
    }

    // MARK: - Recognition

    @Published var recruitConfig = RecruitConfiguration.recognition
    @Published var recruit: MAARecruit?

    // MARK: - Connection Settings

    @AppStorage("MAAConnectionAddress") var connectionAddress = "127.0.0.1:5555"

    @AppStorage("MAAUseGzip") var useGzip = false

    @AppStorage("MAAUseAdbLite") var useAdbLite = true

    @AppStorage("MAAToolsMode") var toolsMode = MaaToolsMode.MacSCK

    @AppStorage("MAATouchMode") var touchMode = MaaTouchMode.maatouch {
        didSet {
            guard touchMode != oldValue else { return }
            if touchMode == .MacPlayTools || oldValue == .MacPlayTools {
                Task { try await loadResource(channel: clientChannel) }
            }
        }
    }

    // MARK: - Game Settings

    @AppStorage("MAAClientChannel") var clientChannel = MAAClientChannel.Official {
        didSet {
            updateChannel(channel: clientChannel)
        }
    }

    // MARK: - Update Settings

    @AppStorage("AutoResourceUpdate") var autoResourceUpdate = false

    @AppStorage("ResourceUpdateChannel") var resourceChannel = MAAResourceChannel.github

    @Published var showResourceUpdate = false

    // MARK: - System Settings

    @AppStorage("MAAPreventSystemSleeping") var preventSystemSleeping = false {
        didSet {
            NotificationCenter.default.post(name: .MAAPreventSystemSleepingChanged, object: preventSystemSleeping)
        }
    }

    @AppStorage("MAAUseWebGPU") var useWebGPU = false

    @AppStorage("MAAKeepRunningAfterWindowClose") var keepRunningAfterWindowClose = false

    private var isInitialized = false

    // MARK: - Initializer

    init() {
        do {
            let data = try Data(contentsOf: tasksURL)
            tasks = try PropertyListDecoder().decode([DailyTask].self, from: data)
        } catch {
            var isDirectory: ObjCBool = false
            let exists = FileManager.default.fileExists(atPath: tasksDirectory.path, isDirectory: &isDirectory)
            switch (exists, isDirectory.boolValue) {
            case (true, true):
                break
            case (true, false):
                try? FileManager.default.removeItem(at: tasksDirectory)
                try? FileManager.default.createDirectory(at: tasksDirectory, withIntermediateDirectories: true)
            case (false, _):
                try? FileManager.default.createDirectory(at: tasksDirectory, withIntermediateDirectories: true)
            }

            do {
                tasks = try migrateLegacyConfigurations()
            } catch {
                tasks = defaultTaskConfigurations.map { .init(config: $0) }
            }
        }

        if let scheduleData = try? Data(contentsOf: calendarScheduleURL),
            let savedSchedule = try? PropertyListDecoder().decode(CalendarSchedule.self, from: scheduleData)
        {
            calendarSchedule = savedSchedule
        }

        $tasks.sink(receiveValue: writeBack).store(in: &cancellables)
        $calendarSchedule
            .dropFirst()
            .sink(receiveValue: writeBackCalendarSchedule)
            .store(in: &cancellables)
        $status.sink(receiveValue: switchAwakeGuard).store(in: &cancellables)

        initScheduledDailyTaskTimer()
    }

    private func writeBackCalendarSchedule(_ newValue: CalendarSchedule) {
        let data = try? PropertyListEncoder().encode(newValue)
        try? data?.write(to: calendarScheduleURL, options: .atomic)
    }

    deinit {
        messageTask?.cancel()
        Self.releaseAssertion(awakeAssertionID)
        Self.releaseAssertion(wakeupAssertionID)
    }
}

// MARK: - MaaCore

extension MAAViewModel {
    func initialize() async throws {
        guard !isInitialized else { return }
        status = .pending
        try await MAAProvider.shared.setUserDirectory(path: Self.userDirectory.path)
        if useWebGPU {
            try await MAAProvider.shared.setStaticOption(key: 2, value: "webgpu:0")
        }
        try await loadResource(channel: clientChannel)
        isInitialized = true
        status = .idle
    }

    func ensureHandle(requireConnect: Bool = true) async throws {
        if handle == nil {
            let handle = try await MAAHandle(options: instanceOptions)
            self.handle = handle
            messageTask?.cancel()

            let messages = handle.messages
            messageTask = Task { [weak self, messages] in
                for await message in messages {
                    await self?.processMessage(message)
                }
            }
        } else {
            // 实例已存在时重新应用选项（如触控模式），使设置变更在下次连接即生效，无需重启应用。
            try await handle?.apply(options: instanceOptions)
        }

        guard await handle?.running == false else {
            throw MAAError.handleNotRunning
        }

        logStore?.clearLogs()
        taskIDMap.removeAll()
        taskCoreIDs.removeAll()
        coreTaskStatus.removeAll()
        taskStatus.removeAll()
        queuedInventoryTargetFightCoreIDs.removeAll()
        loggedInventoryTargetFightCoreIDs.removeAll()
        queuedWorkshopSynthesisCoreIDs.removeAll()
        logStore?.clearInventoryTargetRuntimeStates()

        guard requireConnect else { return }

        logTrace("ConnectingToEmulator")
        if touchMode == .MacPlayTools {
            logTrace("如果长时间连接不上或出错，请尝试下载使用“文件” > “PlayCover链接…”中的最新版本")
            if toolsMode == .MacSCK && !CGPreflightScreenCaptureAccess() {
                logError("未开启屏幕录制权限，请前往“系统设置” > “隐私与安全性” > “录屏与系统录音”允许MAA访问")
            }
            if toolsMode == .MacSCK {
                logInfo("运行过程中，请勿将游戏设置为全屏幕、最小化，或移动窗口至其他显示器")
            }
        }

        let connectionProfile: String
        switch (touchMode, toolsMode, useGzip) {
        case (.MacPlayTools, .MacSCK, _):
            connectionProfile = "MacSCK"
        case (.MacPlayTools, .BGR, _):
            connectionProfile = "MacBGR"
        case (_, _, true):
            connectionProfile = "Compatible"
        default:
            connectionProfile = "CompatMac"
        }

        try await handle?.connect(adbPath: adbPath, address: connectionAddress, profile: connectionProfile)
        logTrace("Running")
    }

    func stop() async throws {
        status = .pending
        defer { handleEarlyReturn(backTo: .busy) }

        try await handle?.stop()
        status = .idle
    }

    func resetStatus() {
        if touchMode == .MacPlayTools, toolsMode == .MacSCK {
            Task { [handle] in
                _ = await handle?.releaseScreencap()
            }
        }
        status = .idle
        medicineUsedTimes = 0
        expiringMedicineUsedTimes = 0
        queuedInventoryTargetFightCoreIDs.removeAll()
        loggedInventoryTargetFightCoreIDs.removeAll()
        queuedWorkshopSynthesisCoreIDs.removeAll()

        logStore?.clearInventoryTargetRuntimeStates()
        logStore?.screencapCost = nil
        logStore?.lastScreencapWarningLevel = 0
        logStore?.hasPrintedFPSHighTip = false
        logStore?.taskStartTime = nil
        logStore?.sanityReport = nil
        logStore?.fightReport = nil
        logStore?.stoneUsedTimes = 0
        logStore?.recruitConfirmTimes = 0
    }

    func screenshot() async throws -> NSImage {
        guard let image = try await handle?.getImage() else {
            throw MAAError.imageUnavailable
        }

        return NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
    }

    /// Reloads the resources from the documents directory after update.
    func reloadResources(channel: MAAClientChannel) async throws {
        let documentsDirectory = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        try await loadResource(url: documentsDirectory, channel: channel)
        refreshCapabilities()
    }

    func refreshCapabilities() {
        isWorkshopSynthesisSupported = MAAProvider.isWorkshopSynthesisSupported()
    }

    func isTaskSupported(_ task: MAATask) -> Bool {
        switch task {
        case .workshopSynthesis:
            return isWorkshopSynthesisSupported
        default:
            return true
        }
    }

    func isTaskTypeSupported(_ type: MAATaskType) -> Bool {
        switch type {
        case .WorkshopSynthesis:
            return isWorkshopSynthesisSupported
        default:
            return true
        }
    }

    var availableTaskConfigurations: [any MAATaskConfiguration] {
        defaultTaskConfigurations.filter { isTaskTypeSupported($0.type) }
    }

    /// Load base resources and channel-specific resources.
    ///
    /// Should be called by `loadResource(channel:)`.
    private func loadResource(url: URL, channel: MAAClientChannel) async throws {
        try await loadResource(url: url)

        if channel.isGlobal {
            let extraResource = url.appendingPathComponent("resource")
                .appendingPathComponent("global")
                .appendingPathComponent(channel.rawValue)
            if FileManager.default.fileExists(atPath: extraResource.path) {
                try await loadResource(url: extraResource)
            }
        }
    }

    /// Core process to load resources at url.
    ///
    /// Should be called by `loadResource(url:channel:)`.
    private func loadResource(url: URL) async throws {
        try await MAAProvider.shared.loadResource(path: url.path)

        if touchMode == .MacPlayTools {
            let platformResource = url.appendingPathComponent("resource")
                .appendingPathComponent("platform_diff")
                .appendingPathComponent("iOS")
            if FileManager.default.fileExists(atPath: platformResource.path) {
                try await MAAProvider.shared.loadResource(path: platformResource.path)
            }
        }
    }

    /// Fetches OTA resources for the specified channel.
    private func fetchOTAResource(channel: MAAClientChannel) async throws {
        let otaFetcher = OTAFetcher()
        var files = [
            (path: "resource/tasks.json", name: "resource/tasks/tasks.json"),
            (path: "gui/StageActivityV2.json", name: "gui/StageActivityV2.json"),
        ]
        if channel.isGlobal {
            files.append(
                (
                    path: "resource/global/\(channel.rawValue)/resource/tasks.json",
                    name: "resource/global/\(channel.rawValue)/resource/tasks/tasks.json"
                ))
        }
        try await withThrowingTaskGroup(of: Void.self) { group in
            for (path, name) in files {
                group.addTask {
                    try await otaFetcher.download(path: path, name: name)
                }
            }
            try await group.waitForAll()
        }
        let data = try otaFetcher.data(name: "gui/StageActivityV2.json")
        let decoder = JSONDecoder()
        stageActivities = try decoder.decode([String: MAAStageActivity].self, from: data)
    }

    /// Load resources from bundled, user, and remote resources.
    ///
    /// Should be the outermost call to load resources.
    private func loadResource(channel: MAAClientChannel) async throws {
        let (preferUser, currentResourceVersion) = try resourceChannel.version()
        try await loadResource(url: Bundle.main.resourceURL!, channel: channel)
        refreshCapabilities()

        let documentsDirectory = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        if preferUser {
            try await reloadResources(channel: channel)
            logTrace(
                """
                外部资源版本：\(currentResourceVersion.title)
                更新时间：\(currentResourceVersion.last_updated)
                """)
        } else {
            logTrace(
                """
                内置资源版本：\(currentResourceVersion.title)
                更新时间：\(currentResourceVersion.last_updated)
                """)
            let url = documentsDirectory.appendingPathComponent("resource", isDirectory: true)
            try? FileManager.default.removeItem(at: url)
        }

        do {
            try await fetchOTAResource(channel: channel)
            let cachedBaseURL = documentsDirectory.appendingPathComponent("cache")
            try await loadResource(url: cachedBaseURL, channel: channel)
        } catch {
            logError("关卡数据获取失败: \(error.localizedDescription)")
        }

        refreshCapabilities()

        #if DEBUG
        guard false else { return }
        #endif

        Task {
            do {
                let version = try await self.resourceChannel.latestVersion()
                if version > currentResourceVersion.last_updated {
                    logInfo("发现新资源版本：\(version)")
                    if autoResourceUpdate {
                        showResourceUpdate = true
                    }
                } else {
                    logInfo("资源已是最新版本")
                }
            } catch {
                logError("无法检查资源更新: \(error.localizedDescription)")
            }
        }
    }

    private func updateChannel(channel: MAAClientChannel) {
        for (index, task) in tasks.enumerated() {
            guard case .startup(var config) = task.task else {
                continue
            }

            config.client_type = channel

            tasks[index] = .init(id: task.id, task: .startup(config), enabled: task.enabled)
        }

        Task {
            try await loadResource(channel: channel)
        }
    }

    private func handleEarlyReturn(backTo: Status) {
        if status == .pending {
            status = backTo
        }
    }

    private static var userDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
    }

    private var instanceOptions: MAAInstanceOptions {
        [
            .TouchMode: touchMode.rawValue,
            .AdbLiteEnabled: (touchMode != .MacPlayTools && useAdbLite) ? "1" : "0",
        ]
    }

    private var adbPath: String {
        Bundle.main.url(forAuxiliaryExecutable: "adb")!.path
    }
}

// MARK: Daily Tasks

extension MAAViewModel {
    func tryStartTasks(ignoreCalendarSchedule: Bool = false) async {
        do {
            logStore?.setDailyTasksDetailMode(.log)
            try await startTasks(ignoreCalendarSchedule: ignoreCalendarSchedule)
        } catch {
            logError("StartTasksFailed: \(String(describing: error))")
            logInfo("CheckSettings")
        }
    }

    private func startTasks(ignoreCalendarSchedule: Bool = false) async throws {
        status = .pending
        defer { handleEarlyReturn(backTo: .idle) }

        let resolvedSchedule: ResolvedDaySchedule?
        if calendarSchedule.isEnabled && !ignoreCalendarSchedule {
            let resolved = calendarSchedule.resolve(
                for: .now,
                calendar: clientChannel.calendar,
                defaultTasks: tasks)
            resolvedSchedule = resolved
            switch resolved.source {
            case .dateCustom(let key):
                activeRunSource = .calendarDateCustom(key)
            case .datePlan(_, let plan), .weekdayPlan(_, let plan):
                activeRunSource = .calendarPlan(plan.id)
            case .defaultTasks:
                activeRunSource = .defaultTasks
            }
        } else {
            resolvedSchedule = nil
            activeRunSource = .defaultTasks
        }

        var runTasks = activeTasksList()
        var firstStart = true
        for (index, task) in runTasks.enumerated() {
            guard case .startup(var config) = task.task else {
                continue
            }

            config.client_type = clientChannel
            let updatedTask = MAATask.startup(config)
            runTasks[index] = .init(id: task.id, task: updatedTask, enabled: task.enabled)
            updateActiveDailyTask(updatedTask, for: task.id)

            if touchMode == .MacPlayTools, task.enabled, config.start_game_enabled, firstStart {
                guard await startGame(client: config.client_type) else {
                    throw MAAError.gameStartFailed
                }
                firstStart = false
            }
        }

        for (index, task) in runTasks.enumerated() {
            guard case .closedown(var config) = task.task else {
                continue
            }

            config.client_type = clientChannel
            let updatedTask = MAATask.closedown(config)
            runTasks[index] = .init(id: task.id, task: updatedTask, enabled: task.enabled)
            updateActiveDailyTask(updatedTask, for: task.id)
        }

        try await ensureHandle()

        if let resolvedSchedule {
            let weekdayName = clientChannel.calendar.weekdaySymbol(for: resolvedSchedule.dateKey)
            logInfo(
                "日历排班生效：游戏日 \(resolvedSchedule.dateKey.rawValue)（\(weekdayName)）→「\(resolvedSchedule.displayName)」（\(resolvedSchedule.sourceLabel)）"
            )
        } else if ignoreCalendarSchedule && calendarSchedule.isEnabled {
            logInfo("已忽略日历排班，单独执行「一键长草」列表")
        }

        var pendingDepotUpdateAhead = false
        for task in runTasks {
            guard task.enabled else { continue }

            switch task.task {
            case .userDataUpdate(let config):
                if !config.isTriggered {
                    logInfo("「干员识别」和「仓库识别」均未勾选")
                    continue
                }

                let calendar = clientChannel.calendar
                let now = Date.now
                let operBoxDue =
                    config.update_oper_box
                    && config.isTriggerDue(lastSyncTime: logStore?.lastOperBoxSyncTime, calendar: calendar, now: now)
                let depotDue =
                    config.update_depot
                    && config.isTriggerDue(lastSyncTime: logStore?.lastDepotSyncTime, calendar: calendar, now: now)

                if !operBoxDue && !depotDue {
                    logInfo("距上次同步未达到「\(config.trigger_interval.description)」触发间隔")
                    continue
                }

                if operBoxDue, let coreID = try await handle?.appendTask(type: .OperBox, params: "") {
                    registerCoreTask(coreID: coreID, taskID: task.id)
                }
                if depotDue, let coreID = try await handle?.appendTask(type: .Depot, params: "") {
                    registerCoreTask(coreID: coreID, taskID: task.id)
                    pendingDepotUpdateAhead = true
                }

            case .fight(let config) where config.isInventoryTargetEnabled:
                guard let drop = config.specifiedDrop else { continue }
                let initialDrops: [String: Int]

                if pendingDepotUpdateAhead {
                    // 前序任务包含仓库识别：此处先入队占位，待仓库识别完成后再按最新库存重算缺口（或置 times=0 跳过）
                    if let snapshot = logStore?.depotSnapshot {
                        let currentCount = snapshot[drop.id] ?? 0
                        let need = drop.count - currentCount
                        initialDrops = [drop.id: max(need, 1)]
                    } else {
                        initialDrops = [drop.id: max(drop.count, 1)]
                    }
                } else {
                    guard let snapshot = logStore?.depotSnapshot else {
                        logWarn(
                            "任务「\(config.title)」启用了目标库存，但当前没有可用的库存数据，已跳过。可通过「更新数据」任务或「实用工具-仓库材料」更新库存。"
                        )
                        continue
                    }

                    let currentCount = snapshot[drop.id] ?? 0
                    let need = max(drop.count - currentCount, 0)
                    if need <= 0 {
                        let dropName = await resolvedItemName(for: drop.id)
                        logInfo(
                            "\(dropName) 已充足 \(currentCount.formatted(.number))/\(drop.count.formatted(.number))"
                        )
                        continue
                    }
                    initialDrops = [drop.id: need]
                }

                let params = try config.makeParams(dropsOverride: .some(initialDrops)).jsonString()
                if let coreID = try await handle?.appendTask(type: .Fight, params: params) {
                    registerCoreTask(coreID: coreID, taskID: task.id)
                    queuedInventoryTargetFightCoreIDs.append(coreID)
                }

            case .workshopSynthesis(let config):
                guard isWorkshopSynthesisSupported else {
                    logWarn("当前 MaaCore 或资源不支持「加工站囤货」，已自动跳过")
                    continue
                }

                if config.targets.isEmpty {
                    logInfo("加工站囤货未配置目标材料，已跳过")
                    continue
                }

                let initialItems: [WorkshopSynthesisConfiguration.CoreItem]
                if pendingDepotUpdateAhead {
                    if let snapshot = logStore?.depotSnapshot {
                        let computed = config.computeCraftableItems(depotSnapshot: snapshot)
                        initialItems =
                            computed.isEmpty
                            ? config.targets.map { .init(id: $0.id, count: max($0.targetCount, 1)) }
                            : computed
                    } else {
                        initialItems = config.targets.map { .init(id: $0.id, count: max($0.targetCount, 1)) }
                    }
                } else {
                    guard let snapshot = logStore?.depotSnapshot else {
                        logWarn(
                            "任务「\(config.title)」没有可用的库存数据，已跳过。可通过「更新数据」任务或「实用工具-仓库材料」更新库存。"
                        )
                        continue
                    }
                    let computed = config.computeCraftableItems(depotSnapshot: snapshot)
                    if computed.isEmpty {
                        logInfo("加工站囤货目标已全部达标或原料不足，已跳过")
                        continue
                    }
                    initialItems = computed
                }

                let params = try config.makeCoreParams(items: initialItems, enable: true).jsonString()
                do {
                    if let coreID = try await handle?.appendTask(type: .WorkshopSynthesis, params: params) {
                        registerCoreTask(coreID: coreID, taskID: task.id)
                        queuedWorkshopSynthesisCoreIDs.append(coreID)
                    }
                } catch {
                    logWarn("当前 MaaCore 不支持「加工站囤货」（\(error.localizedDescription)），已自动跳过")
                    continue
                }

            default:
                if let coreID = try await handle?.appendTask(task.task) {
                    registerCoreTask(coreID: coreID, taskID: task.id)
                }
            }
        }

        guard !taskIDMap.isEmpty else {
            resetStatus()
            return
        }

        try await handle?.start()
        logStore?.taskStartTime = .now

        status = .busy
    }

    private func registerCoreTask(coreID: Int32, taskID: UUID) {
        taskIDMap[coreID] = taskID
        taskCoreIDs[taskID, default: []].append(coreID)
    }

    func updateTaskStatus(coreID: Int32, status: TaskStatus) {
        coreTaskStatus[coreID] = status
        guard let taskID = taskIDMap[coreID] else { return }

        let coreIDs = taskCoreIDs[taskID] ?? [coreID]
        let statuses = coreIDs.map { coreTaskStatus[$0] }

        if statuses.contains(.running) {
            taskStatus[taskID] = .running
        } else if statuses.contains(.failure) {
            taskStatus[taskID] = .failure
        } else if statuses.contains(.cancel) {
            taskStatus[taskID] = .cancel
        } else if statuses.allSatisfy({ $0 == .success }) {
            taskStatus[taskID] = .success
        } else if statuses.contains(.success) {
            taskStatus[taskID] = .running
        } else {
            taskStatus[taskID] = nil
        }
    }

    func onFightTaskStart(coreID: Int32) async {
        queuedInventoryTargetFightCoreIDs.removeAll { $0 == coreID }
        await refreshFightTaskDrops(coreID: coreID, isStarting: true)
    }

    func refreshUpcomingInventoryTargetFightTasks() async {
        let upcoming = queuedInventoryTargetFightCoreIDs
        for coreID in upcoming {
            await refreshFightTaskDrops(coreID: coreID, isStarting: false)
        }
        await refreshUpcomingWorkshopSynthesisTasks()
    }

    func onWorkshopSynthesisStart(coreID: Int32) async {
        queuedWorkshopSynthesisCoreIDs.removeAll { $0 == coreID }
        await refreshWorkshopSynthesisParams(coreID: coreID, isStarting: true)
    }

    func refreshUpcomingWorkshopSynthesisTasks() async {
        let upcoming = queuedWorkshopSynthesisCoreIDs
        for coreID in upcoming {
            await refreshWorkshopSynthesisParams(coreID: coreID, isStarting: false)
        }
    }

    private func refreshWorkshopSynthesisParams(coreID: Int32, isStarting: Bool) async {
        guard let taskUUID = taskIDMap[coreID],
            case .workshopSynthesis(let config) = activeDailyTask(for: taskUUID)
        else {
            return
        }

        guard let snapshot = logStore?.depotSnapshot else {
            let skipParams = try? config.makeCoreParams(items: [], enable: false).jsonString()
            if let skipParams {
                try? await handle?.setTaskParams(id: coreID, params: skipParams)
            }
            if isStarting {
                logWarn(
                    "任务「\(config.title)」没有可用的库存数据，已跳过。可通过「更新数据」任务或「实用工具-仓库材料」更新库存。"
                )
            }
            return
        }

        let items = config.computeCraftableItems(depotSnapshot: snapshot)
        let updatedParams = try? config.makeCoreParams(items: items, enable: !items.isEmpty).jsonString()
        if let updatedParams {
            try? await handle?.setTaskParams(id: coreID, params: updatedParams)
        }
        if isStarting && items.isEmpty {
            logInfo("加工站囤货目标已全部达标或原料不足，已跳过")
        }
    }

    private func refreshFightTaskDrops(coreID: Int32, isStarting: Bool) async {
        guard let taskUUID = taskIDMap[coreID],
            case .fight(let config) = activeDailyTask(for: taskUUID),
            config.isInventoryTargetEnabled,
            let drop = config.specifiedDrop
        else {
            return
        }

        guard let snapshot = logStore?.depotSnapshot else {
            let skipParams = try? config.makeParams(dropsOverride: .some(nil), timesOverride: .some(0)).jsonString()
            if let skipParams {
                try? await handle?.setTaskParams(id: coreID, params: skipParams)
            }
            if isStarting {
                logStore?.setInventoryTargetRuntimeState(nil, for: taskUUID)
                if loggedInventoryTargetFightCoreIDs.insert(coreID).inserted {
                    logWarn(
                        "任务「\(config.title)」启用了目标库存，但当前没有可用的库存数据，已跳过。可通过「更新数据」任务或「实用工具-仓库材料」更新库存。"
                    )
                }
            }
            return
        }

        let currentCount = snapshot[drop.id] ?? 0
        let need = max(drop.count - currentCount, 0)

        if need <= 0 {
            let skipParams = try? config.makeParams(dropsOverride: .some(nil), timesOverride: .some(0)).jsonString()
            if let skipParams {
                try? await handle?.setTaskParams(id: coreID, params: skipParams)
            }
            if isStarting {
                logStore?.setInventoryTargetRuntimeState(
                    .init(dropId: drop.id, startInventory: currentCount, effectiveQuantity: 0),
                    for: taskUUID)
                if loggedInventoryTargetFightCoreIDs.insert(coreID).inserted {
                    let dropName = await resolvedItemName(for: drop.id)
                    logInfo(
                        "\(dropName) 已充足 \(currentCount.formatted(.number))/\(drop.count.formatted(.number))"
                    )
                }
            }
        } else {
            let updatedParams = try? config.makeParams(dropsOverride: .some([drop.id: need])).jsonString()
            if let updatedParams {
                try? await handle?.setTaskParams(id: coreID, params: updatedParams)
            }
            if isStarting {
                logStore?.setInventoryTargetRuntimeState(
                    .init(dropId: drop.id, startInventory: currentCount, effectiveQuantity: need),
                    for: taskUUID)
                if loggedInventoryTargetFightCoreIDs.insert(coreID).inserted {
                    let dropName = await resolvedItemName(for: drop.id)
                    logTrace(
                        "\(dropName) 库存 \(currentCount.formatted(.number))/\(drop.count.formatted(.number))，还需刷取 \(need.formatted(.number))"
                    )
                }
            }
        }
    }

    private func resolvedItemName(for itemID: String) async -> String {
        let coreName = await MAAProvider.shared.itemName(for: itemID)
        if !coreName.isEmpty {
            return coreName
        }
        if let idx = FightConfiguration.id2index[itemID], FightConfiguration.dropItems.indices.contains(idx) {
            return FightConfiguration.dropItems[idx].item.name
        }
        return itemID
    }

    // MARK: - Calendar Schedule Helpers

    func resolvedSchedule(for date: Date = .now) -> ResolvedDaySchedule {
        calendarSchedule.resolve(for: date, calendar: clientChannel.calendar, defaultTasks: tasks)
    }

    func resolvedSchedule(for key: GameDateKey) -> ResolvedDaySchedule {
        calendarSchedule.resolve(for: key, calendar: clientChannel.calendar, defaultTasks: tasks)
    }

    private func activeTasksList() -> [DailyTask] {
        switch activeRunSource {
        case .defaultTasks:
            return tasks
        case .calendarPlan(let planID):
            return calendarSchedule.plan(id: planID)?.tasks ?? tasks
        case .calendarDateCustom(let key):
            if case .customTasks(let customTasks) = calendarSchedule.dateOverrides[key.rawValue] {
                return customTasks
            }
            return tasks
        }
    }

    func activeDailyTask(for id: UUID) -> MAATask? {
        switch activeRunSource {
        case .defaultTasks:
            return tasks[id]
        case .calendarPlan(let planID):
            return calendarSchedule.plan(id: planID)?.tasks[id]
        case .calendarDateCustom(let key):
            if case .customTasks(let customTasks) = calendarSchedule.dateOverrides[key.rawValue] {
                return customTasks[id]
            }
            return nil
        }
    }

    func updateActiveDailyTask(_ newTask: MAATask, for id: UUID) {
        switch activeRunSource {
        case .defaultTasks:
            tasks[id] = newTask
        case .calendarPlan(let planID):
            if let planIdx = calendarSchedule.plans.firstIndex(where: { $0.id == planID }) {
                calendarSchedule.plans[planIdx].tasks[id] = newTask
            }
        case .calendarDateCustom(let key):
            if case .customTasks(var customTasks) = calendarSchedule.dateOverrides[key.rawValue] {
                customTasks[id] = newTask
                calendarSchedule.dateOverrides[key.rawValue] = .customTasks(customTasks)
            }
        }
    }

    @discardableResult
    func createTaskPlan(
        name: String,
        colorTag: TaskPlan.PlanColor? = nil,
        cloning sourceTasks: [DailyTask]? = nil
    ) -> TaskPlan {
        let palette = TaskPlan.PlanColor.allCases
        let pickedColor = colorTag ?? palette[calendarSchedule.plans.count % palette.count]
        let baseTasks = (sourceTasks ?? tasks).clonedWithFreshIDs()
        let plan = TaskPlan(name: name, colorTag: pickedColor, tasks: baseTasks)
        calendarSchedule.plans.append(plan)
        return plan
    }

    @discardableResult
    func duplicateTaskPlan(id: UUID) -> TaskPlan? {
        guard let original = calendarSchedule.plan(id: id) else { return nil }
        let copyName = original.name + String(localized: " 副本")
        return createTaskPlan(name: copyName, colorTag: original.colorTag, cloning: original.tasks)
    }

    func deleteTaskPlan(id: UUID) {
        calendarSchedule.plans.removeAll { $0.id == id }
        calendarSchedule.removePlanReferences(planID: id)
    }

    func setWeekdayPlan(weekday: Int, planID: UUID?) {
        if let planID {
            calendarSchedule.weekdayPlans[weekday] = planID
        } else {
            calendarSchedule.weekdayPlans.removeValue(forKey: weekday)
        }
    }

    func setDateAssignment(_ assignment: DayScheduleAssignment?, for key: GameDateKey) {
        if let assignment {
            calendarSchedule.dateOverrides[key.rawValue] = assignment
        } else {
            calendarSchedule.dateOverrides.removeValue(forKey: key.rawValue)
        }
    }

    func ensureCustomDateTasks(for key: GameDateKey) {
        if case .customTasks = calendarSchedule.dateOverrides[key.rawValue] {
            return
        }
        let inherited = resolvedSchedule(for: key).tasks
        calendarSchedule.dateOverrides[key.rawValue] = .customTasks(inherited.clonedWithFreshIDs())
    }

    private func initScheduledDailyTaskTimer() {
        scheduledDailyTaskTimers = {
            guard let serializedString = serializedScheduledDailyTaskTimers else {
                return []
            }

            return JSONHelper.json(from: serializedString, of: [DailyTaskTimer].self) ?? []
        }()
        $scheduledDailyTaskTimers
            .sink { [weak self] value in
                guard let self else {
                    return
                }

                guard let jsonString = try? value.jsonString() else {
                    print("Skip saving $scheduledDailyTaskTimers. Failed to serialize daily task timer.")
                    return
                }

                guard jsonString != self.serializedScheduledDailyTaskTimers else {
                    return
                }

                self.serializedScheduledDailyTaskTimers = jsonString
            }
            .store(in: &cancellables)
    }

    func appendNewTaskTimer() {
        scheduledDailyTaskTimers.append(DailyTaskTimer(id: UUID(), hour: 9, minute: 0, isEnabled: false))
    }
}

// MARK: Copilot

extension MAAViewModel {
    func startCopilot(type: MAATaskType, params: String) async throws {
        status = .pending
        defer { handleEarlyReturn(backTo: .idle) }

        try await ensureHandle()
        try await _ = handle?.appendTask(type: type, params: params)
        try await handle?.start()

        status = .busy
    }
}

// MARK: Utility

extension MAAViewModel {
    func recognizeRecruit() async throws {
        status = .pending
        defer { handleEarlyReturn(backTo: .idle) }

        guard let params = try? recruitConfig.params.jsonString() else {
            return
        }

        try await ensureHandle()
        try await _ = handle?.appendTask(type: .Recruit, params: params)
        try await handle?.start()

        status = .busy
    }

    func recognizeDepot() async throws {
        status = .pending
        defer { handleEarlyReturn(backTo: .idle) }

        try await ensureHandle()
        try await _ = handle?.appendTask(type: .Depot, params: "")
        try await handle?.start()

        status = .busy
    }

    func recognizeVideo(video url: URL) async throws {
        status = .pending
        defer { handleEarlyReturn(backTo: .idle) }

        let config = VideoRecognitionConfiguration(filename: url.path)
        guard let params = config.params else {
            return
        }

        try await ensureHandle(requireConnect: false)
        try await _ = handle?.appendTask(type: .VideoRecognition, params: params)
        try await handle?.start()

        status = .busy
    }

    func recognizeOperBox() async throws {
        status = .pending
        defer { handleEarlyReturn(backTo: .idle) }

        try await ensureHandle()
        try await _ = handle?.appendTask(type: .OperBox, params: "")
        try await handle?.start()

        status = .busy
    }

    func gachaPoll(once: Bool) async throws {
        status = .pending
        defer { handleEarlyReturn(backTo: .idle) }

        try await ensureHandle()

        let name = once ? "GachaOnce" : "GachaTenTimes"
        let params = ["task_names": [name]]
        let data = try JSONSerialization.data(withJSONObject: params)
        let string = String(data: data, encoding: .utf8)

        try await _ = handle?.appendTask(type: .Custom, params: string ?? "")
        try await handle?.start()

        status = .busy
    }

    func miniGame(name: String, params: Any? = nil) async throws {
        status = .pending
        defer { handleEarlyReturn(backTo: .idle) }

        try await ensureHandle()

        let taskParams: [String: Any?]
        if name == "StrongholdProtocol" {
            taskParams = (params as? [String: Any]) ?? [:]
        } else {
            taskParams = ["task_names": [name], "params": params]
        }

        let data = try JSONSerialization.data(withJSONObject: taskParams)
        let string = String(data: data, encoding: .utf8)

        if name == "StrongholdProtocol" {
            try await _ = handle?.appendTask(type: .StrongholdProtocol, params: string ?? "")
        } else {
            try await _ = handle?.appendTask(type: .Custom, params: string ?? "")
        }

        try await handle?.start()

        status = .busy
    }
}

// MARK: - Prevent Sleep

extension MAAViewModel {
    func switchAwakeGuard(_ newValue: Status) {
        switch newValue {
        case .busy, .pending:
            wakeupSystem()
            enableAwake()
        case .idle:
            disableAwake()
        }
    }

    // wakes the system from asleep
    private func wakeupSystem() {
        guard wakeupAssertionID == nil else { return }
        var assertionID: IOPMAssertionID = 0
        let name = "MAA is starting up, waking up the system"
        let result = IOPMAssertionDeclareUserActivity(name as CFString, kIOPMUserActiveLocal, &assertionID)
        if result == kIOReturnSuccess {
            wakeupAssertionID = assertionID
        }
    }

    // keeps the system from sleeping during tasks
    private func enableAwake() {
        guard awakeAssertionID == nil else { return }
        var assertionID: IOPMAssertionID = 0
        let name = "MAA is running; sleep is diabled."
        let properties =
            [
                kIOPMAssertionTypeKey: kIOPMAssertionTypeNoDisplaySleep as CFString,
                kIOPMAssertionNameKey: name as CFString,
                kIOPMAssertionLevelKey: UInt32(kIOPMAssertionLevelOn),
            ] as [String: Any]
        let result = IOPMAssertionCreateWithProperties(properties as CFDictionary, &assertionID)
        if result == kIOReturnSuccess {
            awakeAssertionID = assertionID
        }
    }

    private nonisolated static func releaseAssertion(_ assertionID: IOPMAssertionID?) {
        if let assertionID {
            let result = IOPMAssertionRelease(assertionID)
            if result != kIOReturnSuccess {
                // TODO: Replace with OSLog
                print("Failed to release PM assertion (\(result))")
            }
        }
    }

    private func disableAwake() {
        Self.releaseAssertion(awakeAssertionID)
        Self.releaseAssertion(wakeupAssertionID)
        self.awakeAssertionID = nil
        self.wakeupAssertionID = nil
    }
}

// MARK: - MaaTools Client

extension MAAViewModel {
    nonisolated func startGame(client: MAAClientChannel) async -> Bool {
        let appBundle = URL(fileURLWithPath: "/Users")
            .appendingPathComponent(NSUserName())
            .appendingPathComponent("Library")
            .appendingPathComponent("Containers")
            .appendingPathComponent("io.playcover.PlayCover")
            .appendingPathComponent("Applications")
            .appendingPathComponent(client.appBundleID)
            .appendingPathExtension("app")

        do {
            try await NSWorkspace.shared.openApplication(at: appBundle, configuration: .init())
            let client = await MaaToolClient(address: connectionAddress)
            return client != nil
        } catch {
            let nsError = error as NSError
            if nsError.domain == NSCocoaErrorDomain, nsError.code == 260 {
                await logError("无法找到游戏文件: \(client.appBundleID)")
            }
            return false
        }
    }

    func stopGame() async throws {
        guard let client = await MaaToolClient(address: connectionAddress) else { return }
        try await client.terminate()
    }
}
