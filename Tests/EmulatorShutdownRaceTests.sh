#!/bin/bash
# Compile the actual queue methods against a fake handle and a gated adb, without devices.
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cat > "$tmp/adb" <<'ADB'
#!/bin/bash
set -eu
[[ "$1" == -s && "$2" == emulator-5558 && "$3" == shell ]] || exit 1
case "$4" in
 *"reboot -p"*) : > powering; while [[ ! -f releasePower ]]; do sleep 0.02; done; echo requesting ;;
 *"getprop"*) : > probing; while [[ ! -f releaseProbe ]]; do sleep 0.02; done; echo 00000000-0000-0000-0000-000000000001 ;;
 *) exit 1;;
esac
ADB
chmod +x "$tmp/adb"
cat > "$tmp/Model.swift" <<'SWIFT'
import Foundation

enum Status { case idle, busy, pending }
enum Mode { case adb, MacPlayTools }
enum MAAError: Error { case gameStartFailed }
struct Config { var client_type = 0, closeEmulator = true, start_game_enabled = false }
enum Job {
    case startup(Config)
    case closedown(Config)
}
struct Item {
    var id: Int
    var task: Job
    var enabled: Bool
}
class Store { var taskStartTime: Date? }
@MainActor final class Fake {
    var calls = [String]()
    func appendTask(_ task: Job) async throws -> Int32 {
        calls.append("append")
        return Int32(calls.count)
    }
    func stop() async throws { calls.append("stop") }
    func start() async throws { calls.append("start") }
}
@MainActor final class Model {
    var handle: Fake? = Fake(), tasks = [Item(id: 1, task: .closedown(Config()), enabled: true)],
        taskIDMap = [Int32: Int]()
    var logStore: Store? = nil, clientChannel = 0, connectionAddress = "emulator-5558", touchMode = Mode.adb,
        status = Status.idle

    func startGame(client: Int) async -> Bool { false }
    func ensureHandle() async throws { emulatorShutdown = nil }
    func logWarn(_ s: String) {}
    func logInfo(_ s: String) {}
    func resetStatus() {
        runID = UUID()
        emulatorShutdown = nil
        status = .idle
    }
    func begin() async throws { try await startTasks() }
SWIFT
# Extract by declaration, not by line number. A missing dependency fails compilation.
sed -n '/^    var emulatorShutdown:/,/^    private var canStart:/p
/^    func stop() async throws {/,/^    }$/p
/^    func finishDailyTasks(/,/^    }$/p
/^    private func handleEarlyReturn(/,/^    }$/p
/^    private func startTasks()/,/^    }$/p' MeoAsstMac/Model/MAAViewModel.swift >> "$tmp/Model.swift"
cat >> "$tmp/Model.swift" <<'SWIFT'
    var powering: Bool { shutdownInFlight }
}
@MainActor @main struct Tests {
    static func wait(_ condition: () -> Bool) async throws {
        for _ in 0..<300 {
            if condition() { return }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        fatalError("Timed out waiting for test gate")
    }

    static func signal(_ file: String) throws {
        try Data().write(to: URL(fileURLWithPath: file))
    }

    static func main() async throws {
        let a = Model()
        let probe = Task { try await a.begin() }
        try await wait { FileManager.default.fileExists(atPath: "probing") }
        try await a.stop()
        try signal("releaseProbe")
        try await probe.value
        precondition(a.handle!.calls == ["append", "stop"])
        precondition(a.status == .idle && a.emulatorShutdown == nil)

        let cancelled = Model()
        try await cancelled.begin()
        cancelled.emulatorShutdown?.completed = true
        cancelled.finishDailyTasks(lastTaskID: 1)
        cancelled.resetStatus()
        try await wait { !cancelled.powering }
        precondition(!FileManager.default.fileExists(atPath: "powering"))

        let b = Model()
        try await b.begin()
        b.emulatorShutdown?.completed = true
        b.finishDailyTasks(lastTaskID: 1)
        try await wait { FileManager.default.fileExists(atPath: "powering") }
        try await b.begin()
        precondition(b.handle!.calls == ["append", "start"])
        try await b.stop()
        try await b.begin()
        precondition(b.handle!.calls == ["append", "start", "stop"])
        // Simulate a newer owner of the view state while the old request drains.
        b.status = .busy
        try signal("releasePower")
        try await wait { !b.powering }
        precondition(b.status == .busy)
        b.resetStatus()
        try await b.begin()
        precondition(b.status == .busy && b.emulatorShutdown != nil)
        precondition(b.handle!.calls.suffix(2) == ["append", "start"])
        print("PASS stopped probe, reentry gate, stale completion and restart")
    }
}
SWIFT
swiftc -Onone MeoAsstMac/Core/EmulatorShutdown.swift "$tmp/Model.swift" -o "$tmp/check"
(cd "$tmp" && ./check)
