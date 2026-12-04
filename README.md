# MuMuClone-Mac

Manajer multi-instance emulator Android lokal yang ringan untuk macOS Apple Silicon (Apple M4), ditenagai **Google Android Emulator (ARM64 / QEMU)** + **Hypervisor.framework** + GPU Metal (`host` / `angle_indirect`), tanpa ketergantungan pada emulator berbayar.

## Struktur Direktori Terisolasi

```text
/Users/needcuan/Desktop/MuMuClone-Mac/
├── app/             # Source code GUI Manager (Tahap 2-3)
├── avd_instances/   # Direktori AVD terpisah (ANDROID_AVD_HOME)
├── config/
│   ├── devices.json # Database profil perangkat nyata (Xiaomi, POCO, Samsung, OnePlus, OPPO)
│   ├── env.json     # Hasil audit environment & path SDK/Java terisolasi
│   └── presets.json # Preset performa ringan (Ultra Lite, Lite, Balanced)
├── logs/            # Log runtime & per-instance emulator
├── scripts/
│   └── env.sh       # Script isolasi JAVA_HOME, ANDROID_SDK_ROOT, dan ANDROID_AVD_HOME
└── README.md
```

## Penggunaan `env.sh`

```bash
source /Users/needcuan/Desktop/MuMuClone-Mac/scripts/env.sh
```

## Tahapan Pengembangan

1. **Tahap 1 (Selesai):** Audit environment macOS & setup folder proyek terisolasi beserta konfigurasi dasar (`env.json`, `presets.json`, `devices.json`, `env.sh`).
2. **Tahap 2 (Menunggu Konfirmasi):** Desain UI Multi-Instance Manager ringan & arsitektur sistem.
3. **Tahap 3 (Menunggu Konfirmasi):** Instalasi paket `emulator` + ARM64 system image, implementasi lengkap, serta uji multi-instance bersamaan via `adb`.
