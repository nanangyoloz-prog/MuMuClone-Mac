import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @ObservedObject var client: EngineClient
    @ObservedObject var remapper: ShortcutRemapper
    @State private var showCreateSheet = false
    @State private var cloneSource: EmulatorInstance?
    @State private var filterMode: FilterMode = .all
    @State private var instancePendingDelete: EmulatorInstance?

    enum FilterMode: String, CaseIterable, Identifiable {
        case all = "Semua"
        case running = "Running"
        case stopped = "Stopped"
        var id: String { rawValue }
    }

    private var filteredInstances: [EmulatorInstance] {
        switch filterMode {
        case .all: return client.instances
        case .running: return client.instances.filter(\.running)
        case .stopped: return client.instances.filter { !$0.running }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider()
            toolbarBar
            Divider()

            if let toast = client.toastMessage {
                HStack(spacing: 8) {
                    Image(systemName: client.toastIsError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .foregroundColor(client.toastIsError ? .red : .green)
                    Text(toast)
                        .font(.system(size: 12))
                        .lineLimit(2)
                    Spacer()
                    Button("Tutup") { client.toastMessage = nil }
                        .buttonStyle(.plain)
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Color(nsColor: .controlBackgroundColor))
                Divider()
            }

            HSplitView {
                instanceListPane
                    .frame(minWidth: 520)
                inspectorPane
                    .frame(minWidth: 350, maxWidth: 420)
            }
        }
        .frame(minWidth: 1020, minHeight: 640)
        .sheet(isPresented: $showCreateSheet) {
            CreateInstanceSheet(client: client, isPresented: $showCreateSheet)
        }
        .sheet(item: $cloneSource) { src in
            CloneInstanceSheet(client: client, source: src, onClose: { cloneSource = nil })
        }
        .alert(item: $instancePendingDelete) { inst in
            Alert(
                title: Text("Hapus \(inst.name)?"),
                message: Text("Semua data AVD dan aplikasi di dalam instance ini akan dihapus permanen."),
                primaryButton: .destructive(Text("Hapus")) { client.deleteInstance(inst) },
                secondaryButton: .cancel(Text("Batal"))
            )
        }
        .onAppear {
            client.startPolling()
            remapper.start()
            remapper.updateInstances(client.instances)
        }
        .onChange(of: client.instances.map { "\($0.name):\($0.pid ?? -1):\($0.running)" }) { _, _ in
            remapper.updateInstances(client.instances)
        }
        .onDisappear {
            client.stopPolling()
        }
    }

    private var headerBar: some View {
        HStack(spacing: 16) {
            HStack(spacing: 8) {
                Image(systemName: "iphone.gen3.radiowaves.left.and.right")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(.accentColor)
                VStack(alignment: .leading, spacing: 1) {
                    Text("MuMuClone-Mac")
                        .font(.system(size: 14, weight: .semibold))
                    Text("\(client.host.chip) · Hypervisor.framework + Metal · \(client.resetpropAvailable ? "resetprop ARM64" : "build.prop")")
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                }
            }

            Spacer()

            HStack(spacing: 18) {
                resourceMeter(
                    label: "CPU",
                    valueText: "\(client.activeCpuCores) / \(client.host.cpuCores) Core",
                    fraction: min(1.0, Double(client.activeCpuCores) / Double(max(1, client.host.cpuCores))),
                    tint: .accentColor
                )
                resourceMeter(
                    label: "RAM",
                    valueText: String(format: "%.1f / %d GB", client.activeRamGb, client.host.ramGb),
                    fraction: min(1.0, client.activeRamGb / Double(max(1, client.host.ramGb))),
                    tint: .green
                )
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private func resourceMeter(label: String, valueText: String, fraction: Double, tint: Color) -> some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(.secondary)
            ProgressView(value: fraction)
                .progressViewStyle(.linear)
                .tint(tint)
                .frame(width: 72)
            Text(valueText)
                .font(.system(size: 11, design: .monospaced))
        }
    }

    private var toolbarBar: some View {
        HStack(spacing: 8) {
            Button {
                showCreateSheet = true
            } label: {
                Label("Buat Instance", systemImage: "plus")
            }
            .buttonStyle(.borderedProminent)
            .disabled(client.isBusy)

            Button {
                if let inst = client.selectedInstance {
                    cloneSource = inst
                }
            } label: {
                Label("Clone Terpilih", systemImage: "doc.on.doc")
            }
            .disabled(client.isBusy || client.selectedInstance == nil || client.selectedInstance?.running == true)

            Button {
                client.startAll()
            } label: {
                Label("Start Semua", systemImage: "play.fill")
            }
            .disabled(client.isBusy || client.instances.isEmpty)

            Button {
                client.stopAll()
            } label: {
                Label("Stop Semua", systemImage: "stop.fill")
            }
            .disabled(client.isBusy || !client.instances.contains(where: \.running))

            Button {
                client.refreshStatus()
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .help("Refresh Status")

            if client.isBusy {
                ProgressView()
                    .controlSize(.small)
                Text(client.busyText)
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }

            Spacer()

            Picker("Filter", selection: $filterMode) {
                ForEach(FilterMode.allCases) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 220)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Color(nsColor: .controlBackgroundColor))
    }

    private var instanceListPane: some View {
        ScrollView {
            LazyVStack(spacing: 8) {
                if filteredInstances.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "square.stack.3d.up")
                            .font(.system(size: 28))
                            .foregroundColor(.secondary)
                        Text("Belum ada instance di folder terisolasi.")
                            .font(.system(size: 13, weight: .medium))
                        Text("Klik '+ Buat Instance' untuk membuat emulator Android ringan pertama.")
                            .font(.system(size: 12))
                            .foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 60)
                } else {
                    ForEach(filteredInstances) { inst in
                        InstanceRowView(
                            instance: inst,
                            preset: client.presets[inst.preset],
                            isSelected: client.selectedInstance?.name == inst.name,
                            isBusy: client.isBusy,
                            onSelect: { client.selectedName = inst.name },
                            onToggleRun: { inst.running ? client.stopInstance(inst) : client.startInstance(inst) },
                            onDelete: { instancePendingDelete = inst },
                            onDropAPK: { url in client.installAPK(instanceName: inst.name, apkURL: url) }
                        )
                    }
                }
            }
            .padding(14)
        }
        .onDrop(of: [.fileURL], isTargeted: nil) { providers in
            handleDrop(providers: providers, targetInstance: client.selectedInstance)
        }
    }

    @ViewBuilder
    private var inspectorPane: some View {
        if let inst = client.selectedInstance {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    // Instance Header
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(inst.name)
                                .font(.system(size: 15, weight: .semibold))
                            Text("\(inst.androidLabel) · \(inst.adbSerial)")
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                        statusBadge(inst)
                    }

                    // Restart-to-apply indicator when boot-time config changes while running
                    if inst.needsRestart {
                        HStack(spacing: 8) {
                            Image(systemName: "arrow.triangle.2.circlepath.circle.fill")
                                .foregroundColor(.orange)
                            VStack(alignment: .leading, spacing: 1) {
                                Text("Restart untuk menerapkan")
                                    .font(.system(size: 12, weight: .semibold))
                                Text(inst.restartReasons.joined(separator: " · "))
                                    .font(.system(size: 11))
                                    .foregroundColor(.secondary)
                            }
                            Spacer()
                            Button("Restart") {
                                client.restartInstance(inst)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(.orange)
                            .controlSize(.small)
                            .disabled(client.isBusy)
                        }
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Color.orange.opacity(0.12)))
                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.orange.opacity(0.45)))
                    }

                    // Practical Quick Actions
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Aksi Cepat")
                            .font(.system(size: 12, weight: .semibold))
                        HStack(spacing: 8) {
                            Button {
                                client.pickAndInstallAPK(for: inst)
                            } label: {
                                Label("Install APK...", systemImage: "arrow.down.app")
                                    .frame(maxWidth: .infinity)
                            }
                            .disabled(!inst.running || client.isBusy)

                            Button {
                                client.openADBShell(for: inst)
                            } label: {
                                Label("ADB Shell", systemImage: "terminal")
                                    .frame(maxWidth: .infinity)
                            }
                            .disabled(!inst.running)
                        }

                        Text("Drag & drop file .apk ke baris instance atau ke panel ini untuk install instan.")
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                    }
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .controlBackgroundColor)))

                    // Performance, Keyboard & Audio Controls
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Performa, Keyboard & Audio")
                            .font(.system(size: 12, weight: .semibold))

                        Picker("Preset", selection: Binding(
                            get: { inst.preset },
                            set: { client.configureInstance(inst, preset: $0) }
                        )) {
                            Text("Ultra Lite (2C · 1.5GB · 720p)").tag("ultra_lite")
                            Text("Lite (2C · 2.0GB · 720p)").tag("lite")
                            Text("Balanced (4C · 4.0GB · 1080p)").tag("balanced")
                        }

                        Picker("GPU Metal", selection: Binding(
                            get: { inst.gpuMode },
                            set: { client.configureInstance(inst, gpuMode: $0) }
                        )) {
                            Text("Metal Host (Cepat)").tag("host")
                            Text("ANGLE Indirect (Fallback)").tag("angle_indirect")
                        }

                        Toggle("Audio Emulator Aktif (-no-audio)", isOn: Binding(
                            get: { inst.audioEnabled },
                            set: { client.configureInstance(inst, audioOn: $0) }
                        ))
                        .font(.system(size: 12))

                        Toggle("Sembunyikan Keyboard Virtual (Ketik Langsung Mac)", isOn: Binding(
                            get: { inst.hideVirtualKeyboard ?? true },
                            set: { client.configureInstance(inst, hideIme: $0) }
                        ))
                        .font(.system(size: 12))

                        Toggle("Auto-Sync Clipboard saat Fokus/Keluar Emulator", isOn: $remapper.isEnabled)
                            .font(.system(size: 12))

                        HStack {
                            Text("Ukuran Disk AVD:")
                                .font(.system(size: 11))
                                .foregroundColor(.secondary)
                            Spacer()
                            Text(String(format: "%.0f MB", inst.diskMb))
                                .font(.system(size: 11, design: .monospaced))
                        }
                    }
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .controlBackgroundColor)))

                    // Device Profile & Spoofing Inspector
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Device Profile & Spoofing")
                                .font(.system(size: 12, weight: .semibold))
                            Spacer()
                            Button("Acak") { client.setProfile(inst, profileId: "random") }
                                .controlSize(.small)
                                .disabled(client.isBusy)
                            Button("Terapkan") { client.applySpoof(inst) }
                                .controlSize(.small)
                                .disabled(!inst.running || client.isBusy)
                        }

                        Picker("Profil", selection: Binding(
                            get: { inst.identity.profileId },
                            set: { client.setProfile(inst, profileId: $0) }
                        )) {
                            ForEach(client.profiles) { p in
                                Text("\(p.displayName) (\(p.model))").tag(p.id)
                            }
                        }
                        .labelsHidden()
                        .disabled(client.isBusy)

                        spoofBadge(inst)

                        Group {
                            infoRow("Brand", inst.liveVerified["BRAND"] ?? inst.identity.brand)
                            infoRow("Manufacturer", inst.liveVerified["MANUF"] ?? inst.identity.manufacturer)
                            infoRow("Model", inst.liveVerified["MODEL"] ?? inst.identity.model)
                            infoRow("Device / Name", "\(inst.liveVerified["DEVICE"] ?? inst.identity.device) / \(inst.liveVerified["NAME"] ?? inst.identity.name)")
                            infoRow("Serial (ro.serialno)", inst.liveVerified["SERIAL"] ?? inst.identity.serial)
                            infoRow("Android ID", inst.liveVerified["AID"] ?? inst.identity.androidId)
                            infoRow("Wi-Fi MAC", inst.liveVerified["MAC"] ?? inst.identity.mac)
                        }

                        VStack(alignment: .leading, spacing: 2) {
                            Text("ro.build.description")
                                .font(.system(size: 11))
                                .foregroundColor(.secondary)
                            Text(inst.liveVerified["DESC"] ?? inst.identity.buildDescription)
                                .font(.system(size: 11, design: .monospaced))
                                .textSelection(.enabled)
                                .padding(6)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(RoundedRectangle(cornerRadius: 6).fill(Color(nsColor: .textBackgroundColor)))
                        }

                        VStack(alignment: .leading, spacing: 2) {
                            Text("ro.build.fingerprint")
                                .font(.system(size: 11))
                                .foregroundColor(.secondary)
                            Text(inst.liveVerified["FP"] ?? inst.identity.fingerprint)
                                .font(.system(size: 11, design: .monospaced))
                                .textSelection(.enabled)
                                .padding(6)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(RoundedRectangle(cornerRadius: 6).fill(Color(nsColor: .textBackgroundColor)))
                        }
                    }
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .controlBackgroundColor)))
                }
                .padding(14)
            }
            .background(Color(nsColor: .windowBackgroundColor))
            .onDrop(of: [.fileURL], isTargeted: nil) { providers in
                handleDrop(providers: providers, targetInstance: inst)
            }
        } else {
            VStack {
                Text("Pilih instance untuk melihat detail.")
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func infoRow(_ key: String, _ val: String) -> some View {
        HStack {
            Text(key)
                .font(.system(size: 11))
                .foregroundColor(.secondary)
            Spacer()
            Text(val)
                .font(.system(size: 11, design: .monospaced))
                .textSelection(.enabled)
                .lineLimit(1)
        }
    }

    private func statusBadge(_ inst: EmulatorInstance) -> some View {
        Text(inst.running ? "Running" : "Stopped")
            .font(.system(size: 11, weight: .medium))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .foregroundColor(inst.running ? .green : .secondary)
            .background(Capsule().strokeBorder(inst.running ? Color.green : Color.secondary.opacity(0.4)))
    }

    private func spoofBadge(_ inst: EmulatorInstance) -> some View {
        let color: Color = {
            switch inst.spoofStatus {
            case "applied": return .green
            case "waiting_boot", "patching_props": return .orange
            case "error", "partial": return .red
            default: return .secondary
            }
        }()
        return HStack(spacing: 6) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(inst.spoofMessage)
                .font(.system(size: 11))
                .foregroundColor(.secondary)
                .lineLimit(2)
        }
    }

    private func handleDrop(providers: [NSItemProvider], targetInstance: EmulatorInstance?) -> Bool {
        guard let inst = targetInstance, inst.running else {
            client.showToast("Jalankan instance target terlebih dahulu sebelum drag-and-drop APK.", isError: true)
            return false
        }
        guard let provider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }) else {
            return false
        }
        provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
            guard let data = item as? Data,
                  let url = URL(dataRepresentation: data, relativeTo: nil) else { return }
            Task { @MainActor in
                client.installAPK(instanceName: inst.name, apkURL: url)
            }
        }
        return true
    }
}

struct InstanceRowView: View {
    let instance: EmulatorInstance
    let preset: PresetInfo?
    let isSelected: Bool
    let isBusy: Bool
    let onSelect: () -> Void
    let onToggleRun: () -> Void
    let onDelete: () -> Void
    let onDropAPK: (URL) -> Void

    @State private var isDropTargeted = false

    var body: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(instance.running ? Color.green : Color.secondary.opacity(0.4))
                .frame(width: 9, height: 9)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(instance.name)
                        .font(.system(size: 13, weight: .semibold))
                    Text(instance.adbSerial)
                        .font(.system(size: 11, design: .monospaced))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(RoundedRectangle(cornerRadius: 4).fill(Color(nsColor: .controlBackgroundColor)))
                    Text(instance.androidLabel)
                        .font(.system(size: 11))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(RoundedRectangle(cornerRadius: 4).fill(Color.accentColor.opacity(0.12)))
                    if instance.needsRestart {
                        Text("Restart")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(.orange)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(RoundedRectangle(cornerRadius: 4).fill(Color.orange.opacity(0.16)))
                    }
                }

                HStack(spacing: 6) {
                    Text("\(instance.identity.displayName) (\(instance.identity.model))")
                    Text("·")
                    Text("\(preset?.label ?? instance.preset): \(preset?.cpuCores ?? 2)C / \(String(format: "%.1f", Double(preset?.ramMb ?? 2048) / 1024.0))GB")
                        .font(.system(size: 11, design: .monospaced))
                    Text("·")
                    Text("Spoof: \(instance.spoofStatus)")
                        .foregroundColor(instance.spoofStatus == "applied" ? .green : .secondary)
                }
                .font(.system(size: 11))
                .foregroundColor(.secondary)
            }

            Spacer()

            HStack(spacing: 5) {
                Button(instance.running ? "Stop" : "Start", action: onToggleRun)
                    .buttonStyle(.borderedProminent)
                    .tint(instance.running ? .red : .accentColor)
                    .controlSize(.small)
                    .disabled(isBusy)

                Button(action: onDelete) {
                    Image(systemName: "trash")
                }
                .help("Hapus Instance")
                .controlSize(.small)
                .disabled(isBusy)
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(isSelected ? Color.accentColor.opacity(0.1) : Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(isDropTargeted ? Color.green : (isSelected ? Color.accentColor : Color.secondary.opacity(0.2)), lineWidth: isDropTargeted ? 2 : 1)
        )
        .contentShape(Rectangle())
        .onTapGesture(perform: onSelect)
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            guard instance.running else { return false }
            guard let provider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }) else {
                return false
            }
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                guard let data = item as? Data,
                      let url = URL(dataRepresentation: data, relativeTo: nil) else { return }
                Task { @MainActor in
                    onDropAPK(url)
                }
            }
            return true
        }
    }
}

struct CreateInstanceSheet: View {
    @ObservedObject var client: EngineClient
    @Binding var isPresented: Bool

    @State private var name: String = ""
    @State private var androidKey: String = "android-31-play"
    @State private var presetKey: String = "lite"
    @State private var profileId: String = "random"
    @State private var audioOn: Bool = false

    private var selectedImage: AndroidImageInfo? {
        client.androidImages.first { $0.key == androidKey }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Buat Instance Android Baru")
                .font(.system(size: 15, weight: .semibold))

            VStack(alignment: .leading, spacing: 4) {
                Text("Nama Instance").font(.system(size: 12, weight: .medium))
                TextField("Device_01", text: $name)
                    .textFieldStyle(.roundedBorder)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Versi Android (ARM64 google_apis)").font(.system(size: 12, weight: .medium))
                HStack {
                    Picker("Versi Android", selection: $androidKey) {
                        ForEach(client.androidImages) { img in
                            let suffix = img.installed ? "Terpasang" : "Belum Terpasang"
                            let defTag = img.isDefault ? " · Default" : ""
                            Text("\(img.label)\(defTag) [\(suffix)]").tag(img.key)
                        }
                    }
                    .labelsHidden()

                    if let img = selectedImage, !img.installed {
                        Button("Unduh Image") {
                            client.installAndroidImage(img.key)
                        }
                        .disabled(client.isBusy)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Preset Performa Apple Silicon").font(.system(size: 12, weight: .medium))
                Picker("Preset", selection: $presetKey) {
                    Text("Ultra Lite (2C · 1.5GB · 720p)").tag("ultra_lite")
                    Text("Lite (2C · 2.0GB · 720p · Default)").tag("lite")
                    Text("Balanced (4C · 4.0GB · 1080p)").tag("balanced")
                }
                .labelsHidden()
                .onChange(of: presetKey) { _, newVal in
                    audioOn = (newVal == "balanced")
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Device Profile").font(.system(size: 12, weight: .medium))
                Picker("Device Profile", selection: $profileId) {
                    Text("Acak Otomatis (10 Profil HP Nyata)").tag("random")
                    ForEach(client.profiles) { p in
                        Text("\(p.displayName) (\(p.model))").tag(p.id)
                    }
                }
                .labelsHidden()
            }

            Toggle("Nyalakan Audio (Non-default untuk Lite)", isOn: $audioOn)
                .font(.system(size: 12))

            HStack {
                Spacer()
                Button("Batal") { isPresented = false }
                Button("Buat Instance") {
                    let finalName = name.trimmingCharacters(in: .whitespacesAndNewlines)
                    client.createInstance(
                        name: finalName.isEmpty ? "Device_01" : finalName,
                        androidKey: androidKey,
                        preset: presetKey,
                        profileId: profileId,
                        audioOn: audioOn
                    )
                    isPresented = false
                }
                .buttonStyle(.borderedProminent)
                .disabled(client.isBusy || (selectedImage?.installed == false))
            }
            .padding(.top, 6)
        }
        .padding(18)
        .frame(width: 470)
        .onAppear {
            name = String(format: "Play_%02d", client.instances.count + 1)
            if let defImg = client.androidImages.first(where: { $0.isDefault && $0.installed })
                ?? client.androidImages.first(where: { $0.installed }) {
                androidKey = defImg.key
            }
        }
    }
}

struct CloneInstanceSheet: View {
    @ObservedObject var client: EngineClient
    let source: EmulatorInstance
    let onClose: () -> Void

    @State private var targetName: String = ""
    @State private var profileId: String = "random"

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Clone Instance (\(source.name))")
                .font(.system(size: 15, weight: .semibold))

            Text("Menggandakan disk & aplikasi secara instan via APFS Copy-on-Write dengan port ADB dan identitas perangkat unik.")
                .font(.system(size: 12))
                .foregroundColor(.secondary)

            VStack(alignment: .leading, spacing: 4) {
                Text("Nama Instance Clone").font(.system(size: 12, weight: .medium))
                TextField("Device_02", text: $targetName)
                    .textFieldStyle(.roundedBorder)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Device Profile untuk Clone").font(.system(size: 12, weight: .medium))
                Picker("Device Profile", selection: $profileId) {
                    Text("Acak Otomatis (Berbeda dari sumber)").tag("random")
                    ForEach(client.profiles) { p in
                        Text("\(p.displayName) (\(p.model))").tag(p.id)
                    }
                }
                .labelsHidden()
            }

            HStack {
                Spacer()
                Button("Batal", action: onClose)
                Button("Clone Sekarang") {
                    let finalName = targetName.trimmingCharacters(in: .whitespacesAndNewlines)
                    client.cloneInstance(
                        source: source,
                        targetName: finalName.isEmpty ? client.suggestedCloneName(for: source) : finalName,
                        profileId: profileId
                    )
                    onClose()
                }
                .buttonStyle(.borderedProminent)
                .disabled(client.isBusy)
            }
            .padding(.top, 6)
        }
        .padding(18)
        .frame(width: 450)
        .onAppear {
            targetName = client.suggestedCloneName(for: source)
        }
    }
}
