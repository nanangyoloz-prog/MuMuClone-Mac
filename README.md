# MuMuClone-Mac

![macOS Apple Silicon](https://img.shields.io/badge/macOS-Apple%20Silicon-black?logo=apple)
![SwiftUI](https://img.shields.io/badge/UI-SwiftUI-blue?logo=swift)
![Android](https://img.shields.io/badge/Android-ARM64%20%2B%20Root-green?logo=android)

Manajer multi-instance emulator Android lokal yang ringan untuk **macOS Apple Silicon (M1–M4)**, ditenagai **Google Android Emulator (ARM64 / QEMU)** + **Hypervisor.framework** + GPU Metal (`host` / `angle_indirect`), lengkap dengan **Root (Magisk)** dan **Device Spoofing (`resetprop`)** bawaan.

---

## Tampilan Aplikasi

![MuMuClone-Mac Screenshot](assets/screenshot.png)

---

## Instalasi Cepat (DMG)

Tidak perlu build manual — cukup unduh file `.dmg` dari halaman Releases:

1. Buka [**GitHub Releases (v1.0.0)**](https://github.com/nanangyoloz-prog/MuMuClone-Mac/releases/latest) dan unduh **`MuMuClone-Mac-v1.0.0.dmg`**.
2. Buka file `.dmg`, lalu **drag `MuMuClone.app` ke folder `Applications`**.
3. Pastikan environment Android SDK & `engine.py` berada di `/Users/needcuan/Desktop/MuMuClone-Mac` (atau sesuaikan path di `app/Sources/EngineClient.swift` jika clone di lokasi lain).

> **Catatan macOS Gatekeeper:** Jika muncul peringatan *"unidentified developer"* saat pertama kali membuka aplikasi, jalankan:
> ```bash
> xattr -dr com.apple.quarantine /Applications/MuMuClone.app
> ```

---

## Fitur Utama

- **Multi-Instance Manager** — Buat, clone, start/stop massal, dan hapus instance AVD dengan cepat.
- **Preset Performa** — Pilihan preset ringan (`Ultra Lite`, `Lite`, `Balanced`) dengan monitoring CPU & RAM real-time.
- **Root Otomatis (Magisk)** — Patch ramdisk ARM64 otomatis dengan Magisk & `resetprop`.
- **Device Profile & Spoofing** — Profil perangkat nyata (`Google Pixel 6`, `Xiaomi`, `POCO`, `Samsung`, `OnePlus`, `OPPO`) lengkap dengan randomizer `ro.serialno`, `Android ID`, dan `Wi-Fi MAC`.
- **Drag & Drop APK** — Tarik file `.apk` langsung ke baris instance atau panel inspector untuk install instan via `adb`.
- **Integrasi Mac Native** — Keyboard Mac langsung aktif, shortcut `⌘A / ⌘C / ⌘V / ⌘X / ⌘Z`, serta auto-sync clipboard 2-arah (Mac ↔ Android).

---

## Build Manual (Dari Source)

```bash
# 1. Clone repo
git clone https://github.com/nanangyoloz-prog/MuMuClone-Mac.git
cd MuMuClone-Mac

# 2. Build MuMuClone.app + app icon + dylib keyboard fix
bash scripts/build_app.sh

# 3. (Opsional) Buat file installer .dmg di folder dist/
bash scripts/build_dmg.sh
```

---

## Struktur Proyek

```text
MuMuClone-Mac/
├── app/Sources/           # Source code aplikasi macOS (SwiftUI)
├── assets/                # Screenshot & aset dokumentasi
├── config/                # Profil device (devices.json, device_profiles.json) & presets.json
├── scripts/
│   ├── engine.py          # Backend engine (AVD, ADB, Magisk, Spoofing)
│   ├── build_app.sh       # Build MuMuClone.app & AppIcon.icns
│   ├── build_dmg.sh       # Package MuMuClone-Mac-v1.0.0.dmg
│   ├── env.sh             # Isolasi JAVA_HOME, ANDROID_SDK_ROOT, ANDROID_AVD_HOME
│   └── patch_ramdisk.py   # Patcher ramdisk Magisk ARM64
└── tools/                 # ClipHelper, Magisk ARM64 binaries, resetprop, kbd fix
```
