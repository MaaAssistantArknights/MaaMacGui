#!/bin/bash
# Standalone smoke test using a private fake adb. No running emulator required.
set -eu
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

cat > "$tmp/adb" <<'ADB'
#!/bin/bash
set -eu
[[ $1 == -s && $2 == emulator-5580 && $3 == shell && $# == 4 ]]
cd "$(dirname "$0")"
# Run the Android-side guards with fixtures and no access to system executables.
script=${4//\/proc\/sys\/kernel\/random\/boot_id/boot_id}
script=${script//\/system\/bin\/bstshutdown/bstshutdown}
PATH=/nonexistent
cat() { /bin/cat "$1"; }
getprop() {
    case "$1" in
        ro.boot.qemu) echo 1 ;;
        ro.hardware) echo ranchu ;;
        ro.boot.qemu.avd_name) [[ -f avd ]] && echo medium_phone ;;
        ro.bst.ime_listener_port) echo 9990 ;;
    esac
}
reboot() { [[ $1 == -p ]] && echo 1 > requested; }
eval "$script"
ADB
chmod +x "$tmp/adb"
cat > "$tmp/Checks.swift" <<'SWIFT'
import Foundation

@main struct Checks {
    static func main() async throws {
        let serial = "emulator-5580"
        for invalid in ["", "USB123", "192.168.0.1:5555", "localhost:0", "emulator-5555", "127.0.0.1:5555;id"] {
            precondition(!EmulatorShutdown.supports(invalid))
        }
        precondition(EmulatorShutdown.supports("127.0.0.1:5555"))
        let fm = FileManager.default
        func boot() throws {
            try UUID().uuidString.lowercased().write(toFile: "boot_id", atomically: true, encoding: .utf8)
        }
        try boot()
        let unknown = await EmulatorShutdown.prepare(taskID: 7, serial: serial)
        precondition(unknown == nil)
        fm.createFile(atPath: "avd", contents: nil)
        var target = await EmulatorShutdown.prepare(taskID: 7, serial: serial)!
        precondition(!target.shouldRun(lastTaskID: 7, address: serial))
        target.completed = true
        precondition(!target.shouldRun(lastTaskID: 8, address: serial))
        precondition(!target.shouldRun(lastTaskID: 7, address: "emulator-5554"))
        precondition(target.shouldRun(lastTaskID: 7, address: serial))
        try boot()
        let stale = await target.requestPowerOff()
        precondition(!stale && !fm.fileExists(atPath: "requested"))
        try fm.removeItem(atPath: "avd")
        try fm.copyItem(atPath: "adb", toPath: "bstshutdown")
        let blueStacks = await EmulatorShutdown.prepare(taskID: 9, serial: serial)!
        let sent = await blueStacks.requestPowerOff()
        precondition(sent && fm.fileExists(atPath: "requested"))
        print("PASS emulator identity, completion, address, boot change and targeted shutdown")
    }
}
SWIFT
swiftc -Onone MeoAsstMac/Core/EmulatorShutdown.swift "$tmp/Checks.swift" -o "$tmp/check"
(cd "$tmp" && ./check)
