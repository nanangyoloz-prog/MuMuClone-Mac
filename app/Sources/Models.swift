import Foundation

struct HostInfo: Codable, Sendable {
    let chip: String
    let arch: String
    let cpuCores: Int
    let ramGb: Int
    let macosVersion: String
    let freeDiskGb: Int

    enum CodingKeys: String, CodingKey {
        case chip, arch
        case cpuCores = "cpu_cores"
        case ramGb = "ram_gb"
        case macosVersion = "macos_version"
        case freeDiskGb = "free_disk_gb"
    }
}

struct AndroidImageInfo: Codable, Identifiable, Hashable, Sendable {
    let key: String
    let api: Int
    let label: String
    let package: String
    let installed: Bool
    let hasPlayStore: Bool
    let ramdiskPatched: Bool
    let isDefault: Bool

    var id: String { key }

    enum CodingKeys: String, CodingKey {
        case key, api, label, package, installed
        case hasPlayStore = "has_play_store"
        case ramdiskPatched = "ramdisk_patched"
        case isDefault = "default"
    }
}

struct PresetInfo: Codable, Identifiable, Sendable {
    let label: String
    let description: String
    let cpuCores: Int
    let ramMb: Int
    let heapMb: Int
    let width: Int
    let height: Int
    let dpi: Int
    let gpuMode: String
    let noAudio: Bool
    let noBootAnim: Bool
    let disableAnimations: Bool
    let disableUnusedSensors: Bool
    let diskDataMb: Int

    var id: String { label }

    enum CodingKeys: String, CodingKey {
        case label, description, width, height, dpi
        case cpuCores = "cpu_cores"
        case ramMb = "ram_mb"
        case heapMb = "heap_mb"
        case gpuMode = "gpu_mode"
        case noAudio = "no_audio"
        case noBootAnim = "no_boot_anim"
        case disableAnimations = "disable_animations"
        case disableUnusedSensors = "disable_unused_sensors"
        case diskDataMb = "disk_data_mb"
    }
}

struct DeviceProfileEntry: Codable, Identifiable, Hashable, Sendable {
    let id: String
    let displayName: String
    let macOui: String
    let brand: String
    let manufacturer: String
    let model: String
    let fingerprint: String

    enum CodingKeys: String, CodingKey {
        case id, brand, manufacturer, model, fingerprint
        case displayName = "display_name"
        case macOui = "mac_oui"
    }
}

struct DeviceIdentity: Codable, Sendable {
    let profileId: String
    let displayName: String
    let macOui: String
    let brand: String
    let manufacturer: String
    let model: String
    let device: String
    let name: String
    let buildId: String
    let incremental: String
    let release: String
    let securityPatch: String
    let boardPlatform: String
    let fingerprint: String
    let buildDescription: String
    let androidId: String
    let mac: String
    let serial: String

    enum CodingKeys: String, CodingKey {
        case brand, manufacturer, model, device, name, incremental, release, fingerprint, mac, serial
        case profileId = "profile_id"
        case displayName = "display_name"
        case macOui = "mac_oui"
        case buildId = "build_id"
        case securityPatch = "security_patch"
        case boardPlatform = "board_platform"
        case buildDescription = "build_description"
        case androidId = "android_id"
    }
}

struct EmulatorInstance: Codable, Identifiable, Sendable {
    let name: String
    let androidKey: String
    let androidLabel: String
    let apiLevel: Int
    let preset: String
    let gpuMode: String
    let audioEnabled: Bool
    let port: Int
    let createdAt: String
    let clonedFrom: String?
    let identity: DeviceIdentity
    let spoofStatus: String
    let spoofMessage: String
    let liveVerified: [String: String]
    let pid: Int?
    let running: Bool
    let adbSerial: String
    let adbState: String
    let diskMb: Double
    let needsRestart: Bool
    let restartReasons: [String]
    let keyboardEnabled: Bool?
    let hideVirtualKeyboard: Bool?

    var id: String { name }

    enum CodingKeys: String, CodingKey {
        case name, preset, port, identity, pid, running
        case androidKey = "android_key"
        case androidLabel = "android_label"
        case apiLevel = "api_level"
        case gpuMode = "gpu_mode"
        case audioEnabled = "audio_enabled"
        case createdAt = "created_at"
        case clonedFrom = "cloned_from"
        case spoofStatus = "spoof_status"
        case spoofMessage = "spoof_message"
        case liveVerified = "live_verified"
        case adbSerial = "adb_serial"
        case adbState = "adb_state"
        case diskMb = "disk_mb"
        case needsRestart = "needs_restart"
        case restartReasons = "restart_reasons"
        case keyboardEnabled = "keyboard_enabled"
        case hideVirtualKeyboard = "hide_virtual_keyboard"
    }
}

struct StatusResponse: Codable, Sendable {
    let ok: Bool
    let error: String?
    let host: HostInfo?
    let emulatorInstalled: Bool?
    let resetpropAvailable: Bool?
    let clipboardSharingEnabled: Bool?
    let cliphelperAvailable: Bool?
    let androidImages: [AndroidImageInfo]?
    let presets: [String: PresetInfo]?
    let defaultPreset: String?
    let profiles: [DeviceProfileEntry]?
    let instances: [EmulatorInstance]?

    enum CodingKeys: String, CodingKey {
        case ok, error, host, presets, profiles, instances
        case emulatorInstalled = "emulator_installed"
        case resetpropAvailable = "resetprop_available"
        case clipboardSharingEnabled = "clipboard_sharing_enabled"
        case cliphelperAvailable = "cliphelper_available"
        case androidImages = "android_images"
        case defaultPreset = "default_preset"
    }
}

struct ActionResponse: Codable, Sendable {
    let ok: Bool
    let message: String?
    let error: String?
    let needsRestart: Bool?
    let text: String?
    let length: Int?

    enum CodingKeys: String, CodingKey {
        case ok, message, error, text, length
        case needsRestart = "needs_restart"
    }
}
