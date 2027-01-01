import Foundation

/// Bound to the last enabled CloseDown task and the Android boot seen before the queue started.
struct EmulatorShutdown: Sendable {
    let taskID: Int32
    let serial: String
    private let bootID: UUID
    var completed = false

    static func supports(_ serial: String) -> Bool {
        for prefix in ["emulator-", "127.0.0.1:", "localhost:"] where serial.hasPrefix(prefix) {
            let suffix = serial.dropFirst(prefix.count)
            guard let port = UInt16(suffix), port > 0, String(port) == suffix else { return false }
            return prefix != "emulator-" || (5554...5682).contains(port) && port.isMultiple(of: 2)
        }
        return false
    }

    // A loopback port alone is insufficient: it can also forward to a physical device.
    private static let identify = """
        if { [ -x /system/bin/bstshutdown ] && [ -n "$(getprop ro.bst.ime_listener_port)" ]; } ||
           { [ "$(getprop ro.boot.qemu)" = 1 ] && [ "$(getprop ro.hardware)" = ranchu ] &&
             [ -n "$(getprop ro.boot.qemu.avd_name)" ]; }; then
            cat /proc/sys/kernel/random/boot_id
        fi
        """

    static func prepare(taskID: Int32, serial: String) async -> Self? {
        guard supports(serial),
            let output = await shell(serial, identify),
            let bootID = UUID(uuidString: output)
        else { return nil }
        return Self(taskID: taskID, serial: serial, bootID: bootID)
    }

    func shouldRun(lastTaskID: Int32?, address: String) -> Bool {
        completed && taskID == lastTaskID && serial == address
    }

    func requestPowerOff() async -> Bool {
        // Compare and act inside one transport. Never retry against a replacement instance.
        let command = """
            [ "$(cat /proc/sys/kernel/random/boot_id)" = "\(bootID.uuidString.lowercased())" ] || exit 1
            echo requesting
            reboot -p || echo failed
            """
        return await Self.shell(serial, command) == "requesting"
    }

    private static func shell(_ serial: String, _ command: String) async -> String? {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                continuation.resume(returning: runADB(serial, command))
            }
        }
    }

    private static func runADB(_ serial: String, _ command: String) -> String? {
        guard let adb = Bundle.main.url(forAuxiliaryExecutable: "adb") else { return nil }
        let process = Process()
        process.executableURL = adb
        process.arguments = ["-s", serial, "shell", command]
        process.standardInput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let output = Pipe()
        process.standardOutput = output
        let done = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in done.signal() }
        do {
            try process.run()
        } catch {
            return nil
        }
        guard done.wait(timeout: .now() + 5) == .success else {
            if process.isRunning { process.terminate() }
            return nil
        }
        guard let data = try? output.fileHandleForReading.readToEnd()
        else { return nil }
        let result = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        // Power-off can disconnect adb before it receives the remote exit status.
        return process.terminationStatus == 0 || result == "requesting" ? result : nil
    }
}
