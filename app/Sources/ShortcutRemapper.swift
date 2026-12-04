import AppKit
import Foundation

enum ShortcutLog {
    private static let lock = NSLock()
    private static let logPath = "/Users/needcuan/Desktop/MuMuClone-Mac/logs/shortcuts.log"

    static func reset() {
        lock.lock()
        defer { lock.unlock() }
        let url = URL(fileURLWithPath: logPath)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? "".write(to: url, atomically: true, encoding: .utf8)
    }

    static func write(_ message: String) {
        lock.lock()
        defer { lock.unlock() }
        let fmt = DateFormatter()
        fmt.dateFormat = "HH:mm:ss.SSS"
        let line = "[\(fmt.string(from: Date()))] \(message)\n"
        let url = URL(fileURLWithPath: logPath)
        if let fh = try? FileHandle(forWritingTo: url) {
            _ = try? fh.seekToEnd()
            if let data = line.data(using: .utf8) {
                try? fh.write(contentsOf: data)
            }
            try? fh.close()
        } else {
            try? line.write(to: url, atomically: true, encoding: .utf8)
        }
    }
}

private final class HelperSession {
    private let process: Process
    private let inHandle: FileHandle
    private let outHandle: FileHandle
    private var readBuffer = Data()
    private(set) var isAlive: Bool = false

    init?(adbPath: String, serial: String, clipHelperRemote: String) {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: adbPath)
        proc.arguments = ["-s", serial, "shell", "-T", "CLASSPATH=\(clipHelperRemote) app_process /system/bin ClipHelper serve"]
        let inPipe = Pipe()
        let outPipe = Pipe()
        proc.standardInput = inPipe
        proc.standardOutput = outPipe
        proc.standardError = FileHandle.nullDevice

        do {
            try proc.run()
        } catch {
            return nil
        }

        self.process = proc
        self.inHandle = inPipe.fileHandleForWriting
        self.outHandle = outPipe.fileHandleForReading
        self.isAlive = true

        guard let ready = readLine(), ready == "READY" else {
            close()
            return nil
        }
    }

    func sendCommand(_ line: String) -> String? {
        guard isAlive, process.isRunning, let data = (line + "\n").data(using: .utf8) else {
            close()
            return nil
        }
        do {
            try inHandle.write(contentsOf: data)
        } catch {
            close()
            return nil
        }
        guard let response = readLine() else {
            close()
            return nil
        }
        return response
    }

    func close() {
        guard isAlive else { return }
        isAlive = false
        if process.isRunning, let bye = "QUIT\n".data(using: .utf8) {
            try? inHandle.write(contentsOf: bye)
        }
        try? inHandle.close()
        try? outHandle.close()
        if process.isRunning {
            process.terminate()
        }
    }

    private func readLine() -> String? {
        while true {
            if let nlIndex = readBuffer.firstIndex(of: UInt8(ascii: "\n")) {
                let lineData = readBuffer.subdata(in: 0..<nlIndex)
                readBuffer.removeSubrange(0...nlIndex)
                let str = String(data: lineData, encoding: .utf8) ?? ""
                return str.trimmingCharacters(in: CharacterSet(charactersIn: "\r"))
            }
            let chunk = outHandle.availableData
            if chunk.isEmpty {
                return nil
            }
            readBuffer.append(chunk)
        }
    }
}

private final class ClipboardMirrorCoordinator: @unchecked Sendable {
    private let queue = DispatchQueue(label: "local.mumuclone.clipboard-mirror", qos: .userInitiated)
    private let adbPath = "/opt/homebrew/share/android-commandlinetools/platform-tools/adb"
    private let clipHelperLocal = "/Users/needcuan/Desktop/MuMuClone-Mac/tools/cliphelper.dex"
    private let clipHelperRemote = "/data/local/tmp/cliphelper.dex"

    private var pushedSerials: Set<String> = []
    private var lastSyncedText: [String: String] = [:]
    private var sessions: [String: HelperSession] = [:]

    func syncMacToEmulator(serial: String, instanceName: String, onDone: @escaping @Sendable (String) -> Void) {
        queue.async { [self] in
            if sessions[serial] == nil {
                _ = obtainSession(serial: serial)
            }
            guard let macText = readMacPasteboard(), !macText.isEmpty else {
                return
            }
            if lastSyncedText[serial] == macText {
                return
            }
            let b64 = Data(macText.utf8).base64EncodedString()
            if let resp = sendServe(serial: serial, command: "SET \(b64)"), resp == "OK" {
                lastSyncedText[serial] = macText
                ShortcutLog.write("focus-in sync Mac->Android target=\(serial) chars=\(macText.count)")
                onDone("Clipboard Mac → \(instanceName)")
            }
        }
    }

    func syncEmulatorToMac(serial: String, instanceName: String, onDone: @escaping @Sendable (String) -> Void) {
        queue.async { [self] in
            guard let resp = sendServe(serial: serial, command: "GET"),
                  let androidText = parseClipB64(from: resp),
                  !androidText.isEmpty else {
                return
            }
            if lastSyncedText[serial] == androidText {
                return
            }
            let currentMac = readMacPasteboard()
            if currentMac == androidText {
                lastSyncedText[serial] = androidText
                return
            }
            writeMacPasteboard(androidText)
            lastSyncedText[serial] = androidText
            ShortcutLog.write("focus-out sync Android->Mac target=\(serial) chars=\(androidText.count)")
            onDone("Clipboard \(instanceName) → Mac")
        }
    }

    func warmUp(serial: String) {
        queue.async { [self] in
            _ = obtainSession(serial: serial)
        }
    }

    func shutdownAll() {
        queue.async { [self] in
            for (_, session) in sessions {
                session.close()
            }
            sessions.removeAll()
        }
    }

    private func obtainSession(serial: String) -> HelperSession? {
        if let existing = sessions[serial], existing.isAlive {
            return existing
        }
        sessions[serial]?.close()
        sessions.removeValue(forKey: serial)

        ensureClipHelper(serial: serial)
        guard let created = HelperSession(adbPath: adbPath, serial: serial, clipHelperRemote: clipHelperRemote) else {
            return nil
        }
        ShortcutLog.write("ClipHelper serve ready for \(serial)")
        sessions[serial] = created
        return created
    }

    private func sendServe(serial: String, command: String) -> String? {
        if let session = obtainSession(serial: serial), let resp = session.sendCommand(command) {
            return resp
        }
        sessions[serial]?.close()
        sessions.removeValue(forKey: serial)
        pushedSerials.remove(serial)
        if let fresh = obtainSession(serial: serial) {
            return fresh.sendCommand(command)
        }
        return nil
    }

    private func ensureClipHelper(serial: String) {
        if pushedSerials.contains(serial) {
            return
        }
        guard FileManager.default.fileExists(atPath: clipHelperLocal),
              let attrs = try? FileManager.default.attributesOfItem(atPath: clipHelperLocal),
              let localSize = (attrs[.size] as? NSNumber)?.intValue else {
            return
        }
        let chk = runAdbShell(serial: serial, command: "[ -r \(clipHelperRemote) ] && wc -c < \(clipHelperRemote) || echo 0")
        let remoteSize = Int(chk.stdout.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
        if remoteSize == localSize {
            pushedSerials.insert(serial)
            return
        }
        let push = runProcess(args: ["-s", serial, "push", clipHelperLocal, clipHelperRemote])
        if push.status == 0 {
            _ = runAdbShell(serial: serial, command: "chmod 644 \(clipHelperRemote)")
            pushedSerials.insert(serial)
        }
    }

    private func parseClipB64(from stdout: String) -> String? {
        for rawLine in stdout.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.hasPrefix("CLIP_B64:") {
                let b64 = String(line.dropFirst("CLIP_B64:".count))
                guard !b64.isEmpty, let data = Data(base64Encoded: b64) else {
                    return nil
                }
                return String(data: data, encoding: .utf8)
            }
        }
        return nil
    }

    private func readMacPasteboard() -> String? {
        DispatchQueue.main.sync {
            NSPasteboard.general.string(forType: .string)
        }
    }

    private func writeMacPasteboard(_ text: String) {
        DispatchQueue.main.sync {
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.setString(text, forType: .string)
        }
    }

    private func runAdbShell(serial: String, command: String) -> (status: Int32, stdout: String) {
        runProcess(args: ["-s", serial, "shell", command])
    }

    private func runProcess(args: [String]) -> (status: Int32, stdout: String) {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: adbPath)
        proc.arguments = args
        let outPipe = Pipe()
        proc.standardOutput = outPipe
        proc.standardError = FileHandle.nullDevice
        proc.standardInput = FileHandle.nullDevice

        do {
            try proc.run()
        } catch {
            return (-1, "")
        }

        let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()
        return (proc.terminationStatus, String(data: outData, encoding: .utf8) ?? "")
    }
}

private final class WeakCoordinatorBox: @unchecked Sendable {
    weak var target: ShortcutRemapper?
}

/// Zero-permission focus-triggered 2-way clipboard guardian complementing QEMU KeycodeForwarding.
@MainActor
final class ShortcutRemapper: ObservableObject {
    @Published var isEnabled: Bool = true
    @Published var lastSyncedSummary: String?

    private let mirror = ClipboardMirrorCoordinator()
    private var knownTargets: [pid_t: (name: String, serial: String)] = [:]
    private var resolvingPids: Set<pid_t> = []
    private var activeQemuTarget: (name: String, serial: String)?
    private var workspaceObserver: NSObjectProtocol?
    private var started = false

    func start() {
        guard !started else { return }
        started = true
        ShortcutLog.reset()
        ShortcutLog.write("start mode=native-qemu-keycodeforwarding (zero Mac permissions required)")

        workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            Task { @MainActor in
                self?.handleActivatedApplication(app)
            }
        }

        handleActivatedApplication(NSWorkspace.shared.frontmostApplication)
    }

    func stop() {
        if let observer = workspaceObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
            workspaceObserver = nil
        }
        mirror.shutdownAll()
        started = false
    }

    func updateInstances(_ instances: [EmulatorInstance]) {
        var nextTargets: [pid_t: (name: String, serial: String)] = [:]
        for inst in instances where inst.running {
            if let pid = inst.pid, pid > 0 {
                nextTargets[pid_t(pid)] = (inst.name, inst.adbSerial)
                mirror.warmUp(serial: inst.adbSerial)
            }
        }
        knownTargets = nextTargets
        handleActivatedApplication(NSWorkspace.shared.frontmostApplication)
    }

    private func handleActivatedApplication(_ app: NSRunningApplication?) {
        guard isEnabled else {
            activeQemuTarget = nil
            return
        }
        guard let app else { return }
        let exePath = app.executableURL?.path ?? ""
        let localized = app.localizedName ?? ""
        let isQemu = exePath.contains("qemu-system") || localized.contains("qemu-system")

        if !isQemu {
            if let previous = activeQemuTarget {
                activeQemuTarget = nil
                let box = WeakCoordinatorBox()
                box.target = self
                mirror.syncEmulatorToMac(serial: previous.serial, instanceName: previous.name) { summary in
                    Task { @MainActor in
                        box.target?.lastSyncedSummary = summary
                    }
                }
            }
            return
        }

        let pid = app.processIdentifier
        if let target = knownTargets[pid] ?? (knownTargets.count == 1 ? knownTargets.values.first : nil) {
            activeQemuTarget = target
            let box = WeakCoordinatorBox()
            box.target = self
            mirror.syncMacToEmulator(serial: target.serial, instanceName: target.name) { summary in
                Task { @MainActor in
                    box.target?.lastSyncedSummary = summary
                }
            }
        } else {
            resolveQemuTargetFallback(pid: pid)
        }
    }

    private func resolveQemuTargetFallback(pid: pid_t) {
        guard !resolvingPids.contains(pid) else { return }
        resolvingPids.insert(pid)
        let box = WeakCoordinatorBox()
        box.target = self
        Task.detached(priority: .utility) {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/bin/ps")
            proc.arguments = ["-p", "\(pid)", "-o", "command="]
            let pipe = Pipe()
            proc.standardOutput = pipe
            proc.standardError = FileHandle.nullDevice
            guard (try? proc.run()) != nil else {
                await MainActor.run { _ = box.target?.resolvingPids.remove(pid) }
                return
            }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            proc.waitUntilExit()
            guard let cmdline = String(data: data, encoding: .utf8), !cmdline.isEmpty else {
                await MainActor.run { _ = box.target?.resolvingPids.remove(pid) }
                return
            }

            let avdName = Self.extractFlag("-avd", from: cmdline) ?? "Emulator"
            let portStr = Self.extractFlag("-port", from: cmdline) ?? "5554"
            let serial = "emulator-\(portStr)"
            await MainActor.run {
                guard let target = box.target else { return }
                target.resolvingPids.remove(pid)
                target.knownTargets[pid] = (avdName, serial)
                target.activeQemuTarget = (avdName, serial)
                target.mirror.syncMacToEmulator(serial: serial, instanceName: avdName) { summary in
                    Task { @MainActor in
                        box.target?.lastSyncedSummary = summary
                    }
                }
            }
        }
    }

    nonisolated private static func extractFlag(_ flag: String, from command: String) -> String? {
        let parts = command.split(whereSeparator: \.isWhitespace).map(String.init)
        guard let idx = parts.firstIndex(of: flag), idx + 1 < parts.count else {
            return nil
        }
        return parts[idx + 1]
    }
}
