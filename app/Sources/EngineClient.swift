import AppKit
import Foundation
import UniformTypeIdentifiers

@MainActor
final class EngineClient: ObservableObject {
    @Published var instances: [EmulatorInstance] = []
    @Published var presets: [String: PresetInfo] = [:]
    @Published var profiles: [DeviceProfileEntry] = []
    @Published var androidImages: [AndroidImageInfo] = []
    @Published var host = HostInfo(chip: "Apple M4", arch: "arm64", cpuCores: 10, ramGb: 16, macosVersion: "26.5", freeDiskGb: 156)
    @Published var emulatorInstalled: Bool = false
    @Published var resetpropAvailable: Bool = false
    @Published var clipboardSharingEnabled: Bool = true
    @Published var selectedName: String?
    @Published var isBusy: Bool = false
    @Published var busyText: String = ""
    @Published var toastMessage: String?
    @Published var toastIsError: Bool = false

    private let pythonPath = "/opt/homebrew/bin/python3"
    private let enginePath = "/Users/needcuan/Desktop/MuMuClone-Mac/scripts/engine.py"
    private var pollTimer: Timer?
    private var isRefreshing: Bool = false

    var selectedInstance: EmulatorInstance? {
        instances.first { $0.name == selectedName } ?? instances.first
    }

    var activeCpuCores: Int {
        instances.filter(\.running).reduce(0) { acc, inst in
            acc + (presets[inst.preset]?.cpuCores ?? 2)
        }
    }

    var activeRamGb: Double {
        let mb = instances.filter(\.running).reduce(0) { acc, inst in
            acc + (presets[inst.preset]?.ramMb ?? 2048)
        }
        return Double(mb + 40) / 1024.0
    }

    func startPolling() {
        refreshStatus()
        pollTimer?.invalidate()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refreshStatus(silent: true)
            }
        }
    }

    func stopPolling() {
        pollTimer?.invalidate()
        pollTimer = nil
    }

    func showToast(_ message: String, isError: Bool = false) {
        toastMessage = message
        toastIsError = isError
    }

    func refreshStatus(silent: Bool = false) {
        guard !isRefreshing else { return }
        isRefreshing = true
        let py = pythonPath
        let script = enginePath

        Task.detached(priority: .userInitiated) {
            let result = Self.execEngine(python: py, script: script, args: ["status"])
            await MainActor.run {
                self.isRefreshing = false
                switch result {
                case .success(let data):
                    do {
                        let resp = try JSONDecoder().decode(StatusResponse.self, from: data)
                        if resp.ok {
                            self.instances = resp.instances ?? []
                            self.presets = resp.presets ?? [:]
                            self.profiles = resp.profiles ?? []
                            self.androidImages = resp.androidImages ?? []
                            if let h = resp.host { self.host = h }
                            self.emulatorInstalled = resp.emulatorInstalled ?? false
                            self.resetpropAvailable = resp.resetpropAvailable ?? false
                            self.clipboardSharingEnabled = resp.clipboardSharingEnabled ?? true
                            if self.selectedName == nil || !self.instances.contains(where: { $0.name == self.selectedName }) {
                                self.selectedName = self.instances.first?.name
                            }
                        } else if !silent, let err = resp.error {
                            self.showToast(err, isError: true)
                        }
                    } catch {
                        if !silent {
                            self.showToast("Gagal membaca status: \(error.localizedDescription)", isError: true)
                        }
                    }
                case .failure(let err):
                    if !silent {
                        self.showToast(err.localizedDescription, isError: true)
                    }
                }
            }
        }
    }

    func runAction(busyLabel: String, args: [String], selectAfter: String? = nil) {
        isBusy = true
        busyText = busyLabel
        let py = pythonPath
        let script = enginePath

        Task.detached(priority: .userInitiated) {
            let result = Self.execEngine(python: py, script: script, args: args)
            await MainActor.run {
                self.isBusy = false
                self.busyText = ""
                switch result {
                case .success(let data):
                    do {
                        let resp = try JSONDecoder().decode(ActionResponse.self, from: data)
                        if resp.ok {
                            if let sel = selectAfter { self.selectedName = sel }
                            if let msg = resp.message { self.showToast(msg, isError: false) }
                        } else {
                            self.showToast(resp.error ?? "Perintah gagal.", isError: true)
                        }
                    } catch {
                        self.showToast("Respon tidak valid dari engine.py", isError: true)
                    }
                case .failure(let err):
                    self.showToast(err.localizedDescription, isError: true)
                }
                self.refreshStatus(silent: true)
            }
        }
    }

    func createInstance(name: String, androidKey: String, preset: String, profileId: String, audioOn: Bool) {
        let args = [
            "create",
            "--name", name,
            "--android", androidKey,
            "--preset", preset,
            "--profile", profileId,
            "--audio", audioOn ? "on" : "off"
        ]
        runAction(busyLabel: "Membuat instance \(name)...", args: args, selectAfter: name)
    }

    func cloneInstance(source: EmulatorInstance, targetName: String, profileId: String) {
        runAction(
            busyLabel: "Meng-clone \(source.name) (APFS CoW)...",
            args: ["clone", "--source", source.name, "--name", targetName, "--profile", profileId],
            selectAfter: targetName
        )
    }

    func suggestedCloneName(for source: EmulatorInstance) -> String {
        let base = source.name.replacingOccurrences(of: "_clone.*", with: "", options: .regularExpression)
        var idx = instances.count + 1
        var candidate = "\(base)_clone_\(idx)"
        while instances.contains(where: { $0.name == candidate }) {
            idx += 1
            candidate = "\(base)_clone_\(idx)"
        }
        return candidate
    }

    func startInstance(_ inst: EmulatorInstance) {
        runAction(busyLabel: "Menjalankan \(inst.name)...", args: ["start", "--name", inst.name])
    }

    func stopInstance(_ inst: EmulatorInstance) {
        runAction(busyLabel: "Menghentikan \(inst.name) (emu kill)...", args: ["stop", "--name", inst.name])
    }

    func restartInstance(_ inst: EmulatorInstance) {
        runAction(busyLabel: "Merestart \(inst.name)...", args: ["restart", "--name", inst.name])
    }

    func startAll() {
        let stopped = instances.filter { !$0.running }
        guard !stopped.isEmpty else {
            showToast("Semua instance sudah berjalan.")
            return
        }
        for inst in stopped {
            startInstance(inst)
        }
    }

    func stopAll() {
        runAction(busyLabel: "Menghentikan semua instance (emu kill)...", args: ["stop-all"])
    }

    nonisolated static func stopAllSync() {
        _ = execEngine(
            python: "/opt/homebrew/bin/python3",
            script: "/Users/needcuan/Desktop/MuMuClone-Mac/scripts/engine.py",
            args: ["stop-all"]
        )
    }

    func setProfile(_ inst: EmulatorInstance, profileId: String) {
        let label = profileId == "random" ? "acak otomatis" : profileId
        runAction(busyLabel: "Mengubah profil \(inst.name) (\(label))...", args: ["reroll", "--name", inst.name, "--profile", profileId])
    }

    func applySpoof(_ inst: EmulatorInstance) {
        runAction(busyLabel: "Menyuntikkan resetprop di \(inst.name)...", args: ["apply-spoof", "--name", inst.name])
    }

    func configureInstance(_ inst: EmulatorInstance, preset: String? = nil, audioOn: Bool? = nil, gpuMode: String? = nil, hideIme: Bool? = nil) {
        var args = ["configure", "--name", inst.name]
        if let p = preset { args += ["--preset", p] }
        if let a = audioOn { args += ["--audio", a ? "on" : "off"] }
        if let g = gpuMode { args += ["--gpu", g] }
        if let h = hideIme { args += ["--hide-ime", h ? "on" : "off"] }
        runAction(busyLabel: "Menyimpan konfigurasi \(inst.name)...", args: args)
    }

    func pasteFromMac(_ inst: EmulatorInstance) {
        runAction(
            busyLabel: "Menempel clipboard Mac ke \(inst.name)...",
            args: ["clipboard-push", "--name", inst.name, "--from-mac", "--paste"]
        )
    }

    func pushClipboardToAndroid(_ inst: EmulatorInstance) {
        runAction(
            busyLabel: "Mengirim clipboard Mac ke \(inst.name)...",
            args: ["clipboard-push", "--name", inst.name, "--from-mac"]
        )
    }

    func pullClipboardFromAndroid(_ inst: EmulatorInstance) {
        runAction(
            busyLabel: "Menyalin clipboard dari \(inst.name) ke Mac...",
            args: ["clipboard-pull", "--name", inst.name, "--to-mac"]
        )
    }

    func deleteInstance(_ inst: EmulatorInstance) {
        runAction(busyLabel: "Menghapus \(inst.name)...", args: ["delete", "--name", inst.name])
    }

    func installAndroidImage(_ androidKey: String) {
        runAction(busyLabel: "Mengunduh \(androidKey) ARM64...", args: ["install-image", "--android", androidKey])
    }

    func installAPK(instanceName: String, apkURL: URL) {
        guard apkURL.pathExtension.lowercased() == "apk" else {
            showToast("Hanya file .apk yang didukung untuk instalasi.", isError: true)
            return
        }
        runAction(
            busyLabel: "Memasang \(apkURL.lastPathComponent) ke \(instanceName)...",
            args: ["install-apk", "--name", instanceName, "--apk", apkURL.path]
        )
    }

    func pickAndInstallAPK(for inst: EmulatorInstance) {
        let panel = NSOpenPanel()
        panel.title = "Pilih File APK untuk \(inst.name)"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        if let apkType = UTType(filenameExtension: "apk") {
            panel.allowedContentTypes = [apkType]
        }
        if panel.runModal() == .OK, let url = panel.url {
            installAPK(instanceName: inst.name, apkURL: url)
        }
    }

    func openADBShell(for inst: EmulatorInstance) {
        guard inst.running else {
            showToast("Jalankan \(inst.name) terlebih dahulu sebelum membuka ADB Shell.", isError: true)
            return
        }
        let cmd = "source /Users/needcuan/Desktop/MuMuClone-Mac/scripts/env.sh && adb -s \(inst.adbSerial) shell"
        let escaped = cmd.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let script = """
        tell application "Terminal"
            activate
            do script "\(escaped)"
        end tell
        """
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        proc.arguments = ["-e", script]
        do {
            try proc.run()
            showToast("Terminal ADB Shell dibuka untuk \(inst.name) (\(inst.adbSerial)).")
        } catch {
            showToast("Gagal membuka Terminal: \(error.localizedDescription)", isError: true)
        }
    }

    nonisolated private static func execEngine(python: String, script: String, args: [String]) -> Result<Data, Error> {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: python)
        proc.arguments = [script] + args
        let outPipe = Pipe()
        let errPipe = Pipe()
        proc.standardOutput = outPipe
        proc.standardError = errPipe

        do {
            try proc.run()
            let data = outPipe.fileHandleForReading.readDataToEndOfFile()
            let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
            proc.waitUntilExit()
            if data.isEmpty && !errData.isEmpty {
                let errStr = String(data: errData, encoding: .utf8) ?? "Unknown error"
                return .failure(NSError(domain: "MuMuClone", code: Int(proc.terminationStatus), userInfo: [NSLocalizedDescriptionKey: errStr]))
            }
            return .success(data)
        } catch {
            return .failure(error)
        }
    }
}
