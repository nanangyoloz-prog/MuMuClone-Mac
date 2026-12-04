#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Backend automation engine for MuMuClone-Mac (zero external dependencies)."""

import argparse
import base64
import datetime
import json
import os
import random
import re
import shlex
import shutil
import signal
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path("/Users/needcuan/Desktop/MuMuClone-Mac")
AVD_HOME = ROOT / "avd_instances"
CONFIG_DIR = ROOT / "config"
LOGS_DIR = ROOT / "logs"
TOOLS_DIR = ROOT / "tools"

JAVA_HOME = "/opt/homebrew/opt/openjdk@17/libexec/openjdk.jdk/Contents/Home"
ANDROID_SDK_ROOT = "/opt/homebrew/share/android-commandlinetools"

ADB_BIN = f"{ANDROID_SDK_ROOT}/platform-tools/adb"
AVDMANAGER_BIN = "/opt/homebrew/bin/avdmanager"
SDKMANAGER_BIN = "/opt/homebrew/bin/sdkmanager"
EMULATOR_BIN = f"{ANDROID_SDK_ROOT}/emulator/emulator"

RESETPROP_LOCAL = TOOLS_DIR / "resetprop-arm64"
RESETPROP_REMOTE = "/data/local/tmp/resetprop"
CLIPHELPER_LOCAL = TOOLS_DIR / "cliphelper.dex"
CLIPHELPER_REMOTE = "/data/local/tmp/cliphelper.dex"
KBD_FIX_DYLIB = TOOLS_DIR / "libmumu_kbd_fix.dylib"
META_FILENAME = "mumuclone_meta.json"

ANDROID_VERSIONS = {
    "android-31-play": {
        "key": "android-31-play",
        "api": 31,
        "variant": "google_apis_playstore",
        "label": "Android 12 + Play Store (API 31 · Rooted)",
        "package": "system-images;android-31;google_apis_playstore;arm64-v8a",
        "has_play_store": True,
        "default": True,
    },
    "android-31": {
        "key": "android-31",
        "api": 31,
        "variant": "google_apis",
        "label": "Android 12 Google APIs (API 31)",
        "package": "system-images;android-31;google_apis;arm64-v8a",
        "has_play_store": False,
        "default": False,
    },
    "android-32": {
        "key": "android-32",
        "api": 32,
        "variant": "google_apis",
        "label": "Android 12L Google APIs (API 32)",
        "package": "system-images;android-32;google_apis;arm64-v8a",
        "has_play_store": False,
        "default": False,
    },
    "android-33-play": {
        "key": "android-33-play",
        "api": 33,
        "variant": "google_apis_playstore",
        "label": "Android 13 + Play Store (API 33)",
        "package": "system-images;android-33;google_apis_playstore;arm64-v8a",
        "has_play_store": True,
        "default": False,
    },
    "android-33": {
        "key": "android-33",
        "api": 33,
        "variant": "google_apis",
        "label": "Android 13 Google APIs (API 33)",
        "package": "system-images;android-33;google_apis;arm64-v8a",
        "has_play_store": False,
        "default": False,
    },
    "android-34-play": {
        "key": "android-34-play",
        "api": 34,
        "variant": "google_apis_playstore",
        "label": "Android 14 + Play Store (API 34)",
        "package": "system-images;android-34;google_apis_playstore;arm64-v8a",
        "has_play_store": True,
        "default": False,
    },
    "android-34": {
        "key": "android-34",
        "api": 34,
        "variant": "google_apis",
        "label": "Android 14 Google APIs (API 34)",
        "package": "system-images;android-34;google_apis;arm64-v8a",
        "has_play_store": False,
        "default": False,
    },
}


def build_env() -> dict:
    """Return isolated environment dictionary pointing strictly to local avd_instances."""
    env = os.environ.copy()
    env["MUMUCLONE_ROOT"] = str(ROOT)
    env["JAVA_HOME"] = JAVA_HOME
    env["ANDROID_SDK_ROOT"] = ANDROID_SDK_ROOT
    env["ANDROID_HOME"] = ANDROID_SDK_ROOT
    env["ANDROID_AVD_HOME"] = str(AVD_HOME)
    extra_path = [
        f"{JAVA_HOME}/bin",
        f"{ANDROID_SDK_ROOT}/emulator",
        f"{ANDROID_SDK_ROOT}/platform-tools",
        f"{ANDROID_SDK_ROOT}/cmdline-tools/latest/bin",
        "/opt/homebrew/bin",
    ]
    env["PATH"] = ":".join(extra_path) + ":" + env.get("PATH", "")
    return env


def load_json(path: Path) -> dict:
    with path.open("r", encoding="utf-8") as fh:
        return json.load(fh)


def save_json(path: Path, data: dict) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(path.suffix + ".tmp")
    with tmp.open("w", encoding="utf-8") as fh:
        json.dump(data, fh, indent=2, ensure_ascii=False)
    tmp.replace(path)


def now_iso() -> str:
    return datetime.datetime.now(datetime.timezone.utc).astimezone().isoformat(timespec="seconds")


def sanitize_name(raw: str) -> str:
    cleaned = re.sub(r"[^A-Za-z0-9_.-]+", "_", raw.strip()).strip("._-")
    if not cleaned:
        raise ValueError("Nama instance tidak valid (gunakan huruf, angka, _ atau -).")
    return cleaned


def run_cmd(cmd: list, timeout: int = 60, stdin_text: str | None = None) -> subprocess.CompletedProcess:
    return subprocess.run(
        cmd,
        env=build_env(),
        input=stdin_text,
        capture_output=True,
        text=True,
        timeout=timeout,
    )


def generate_identity(profiles_data: dict, profile_id: str = "random", exclude_profile_id: str | None = None) -> dict:
    catalog = profiles_data.get("profiles", [])
    if not catalog:
        raise RuntimeError("config/device_profiles.json kosong.")

    if profile_id and profile_id != "random":
        matches = [p for p in catalog if p["id"] == profile_id]
        if not matches:
            raise ValueError(f"Profil perangkat '{profile_id}' tidak ditemukan.")
        chosen = matches[0]
    else:
        pool = [p for p in catalog if p["id"] != exclude_profile_id] if exclude_profile_id and len(catalog) > 1 else catalog
        chosen = random.choice(pool)

    props = dict(chosen["props"])
    mac_oui = chosen["mac_oui"].upper()
    mac_tail = ":".join(f"{random.randint(0, 255):02X}" for _ in range(3))
    mac = f"{mac_oui}:{mac_tail}"

    android_id = "".join(random.choices("0123456789abcdef", k=16))
    serial_len = random.randint(10, 12)
    serial = "".join(random.choices("0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ", k=serial_len))

    build_description = (
        f"{props['ro.product.name']}-user "
        f"{props['ro.build.version.release']} "
        f"{props['ro.build.id']} "
        f"{props['ro.build.version.incremental']} "
        f"{props['ro.build.tags']}"
    )

    return {
        "profile_id": chosen["id"],
        "display_name": chosen["display_name"],
        "mac_oui": mac_oui,
        "brand": props["ro.product.brand"],
        "manufacturer": props["ro.product.manufacturer"],
        "model": props["ro.product.model"],
        "device": props["ro.product.device"],
        "name": props["ro.product.name"],
        "build_id": props["ro.build.id"],
        "incremental": props["ro.build.version.incremental"],
        "release": props["ro.build.version.release"],
        "security_patch": props["ro.build.version.security_patch"],
        "build_type": props["ro.build.type"],
        "build_tags": props["ro.build.tags"],
        "board_platform": props["ro.board.platform"],
        "fingerprint": props["ro.build.fingerprint"],
        "build_description": build_description,
        "android_id": android_id,
        "mac": mac,
        "serial": serial,
        "props": props,
    }


def build_spoof_props(identity: dict) -> dict:
    """Build complete Android 12 system + partition property dictionary."""
    props = dict(identity.get("props") or {})
    brand = identity["brand"]
    manufacturer = identity["manufacturer"]
    model = identity["model"]
    device = identity["device"]
    name = identity["name"]
    fingerprint = identity["fingerprint"]
    build_type = identity.get("build_type", "user")
    build_tags = identity.get("build_tags", "release-keys")
    build_id = identity["build_id"]
    incremental = identity["incremental"]
    release = identity.get("release", "12")

    for part in ("system", "vendor", "odm", "product", "system_ext", "bootimage", "vendor_dlkm"):
        props[f"ro.product.{part}.brand"] = brand
        props[f"ro.product.{part}.manufacturer"] = manufacturer
        props[f"ro.product.{part}.model"] = model
        props[f"ro.product.{part}.device"] = device
        props[f"ro.product.{part}.name"] = name
        props[f"ro.{part}.build.fingerprint"] = fingerprint
        props[f"ro.{part}.build.type"] = build_type
        props[f"ro.{part}.build.tags"] = build_tags
        props[f"ro.{part}.build.id"] = build_id
        props[f"ro.{part}.build.version.incremental"] = incremental
        props[f"ro.{part}.build.version.release"] = release

    props["ro.build.flavor"] = f"{name}-{build_type}"
    props["ro.build.characteristics"] = "default"
    props["ro.product.board"] = identity.get("board_platform", "qcom")
    props["ro.build.description"] = identity["build_description"]
    props["ro.build.display.id"] = build_id
    props["ro.build.product"] = device
    props["ro.serialno"] = identity["serial"]
    props["ro.boot.serialno"] = identity["serial"]
    return props


def image_dir_for(info: dict) -> Path:
    return Path(ANDROID_SDK_ROOT) / "system-images" / f"android-{info['api']}" / info["variant"] / "arm64-v8a"


def installed_images_set() -> set:
    found = set()
    for key, info in ANDROID_VERSIONS.items():
        img_dir = image_dir_for(info)
        if img_dir.is_dir() and (img_dir / "system.img").exists():
            found.add(key)
    return found


def live_adb_map() -> dict:
    if not Path(ADB_BIN).exists():
        return {}
    res = run_cmd([ADB_BIN, "devices"], timeout=10)
    mapping = {}
    for line in res.stdout.splitlines()[1:]:
        parts = line.strip().split("\t")
        if len(parts) >= 2:
            mapping[parts[0].strip()] = parts[1].strip()
    return mapping


def running_emulator_pids() -> dict:
    res = subprocess.run(["ps", "-ax", "-o", "pid=,command="], capture_output=True, text=True, timeout=5)
    pids = {}
    for line in res.stdout.splitlines():
        if "qemu-system-aarch64" in line or "/emulator/emulator" in line:
            m_avd = re.search(r"-avd\s+(\S+)", line)
            m_pid = re.match(r"^\s*(\d+)\s+", line)
            if m_avd and m_pid:
                pids[m_avd.group(1)] = int(m_pid.group(1))
    return pids


def pid_alive(pid: int | None) -> bool:
    if not pid or pid <= 0:
        return False
    try:
        os.kill(pid, 0)
        return True
    except OSError:
        return False


def avd_dir(name: str) -> Path:
    return AVD_HOME / f"{name}.avd"


def avd_ini(name: str) -> Path:
    return AVD_HOME / f"{name}.ini"


def meta_path(name: str) -> Path:
    return avd_dir(name) / META_FILENAME


def load_all_metas() -> list:
    AVD_HOME.mkdir(parents=True, exist_ok=True)
    metas = []
    for item in sorted(AVD_HOME.iterdir()):
        if item.is_dir() and item.name.endswith(".avd"):
            mp = item / META_FILENAME
            if mp.exists():
                try:
                    metas.append(load_json(mp))
                except Exception:
                    pass
    return metas


def next_even_port(used_ports: set) -> int:
    port = 5554
    while port in used_ports:
        port += 2
    return port


def allocate_port(metas: list, adb_map: dict) -> int:
    used = set()
    for m in metas:
        if isinstance(m.get("port"), int):
            used.add(m["port"])
    for serial in adb_map:
        if serial.startswith("emulator-"):
            try:
                used.add(int(serial.split("-")[1]))
            except ValueError:
                pass
    return next_even_port(used)


def parse_ini(path: Path) -> list[tuple[str, str]]:
    if not path.exists():
        return []
    pairs = []
    for line in path.read_text(encoding="utf-8", errors="replace").splitlines():
        if "=" in line and not line.lstrip().startswith("#"):
            k, v = line.split("=", 1)
            pairs.append((k.strip(), v.strip()))
    return pairs


def write_ini(path: Path, updates: dict) -> None:
    existing = dict(parse_ini(path))
    existing.update({k: str(v) for k, v in updates.items()})
    lines = [f"{k}={v}" for k, v in sorted(existing.items())]
    path.write_text("\n".join(lines) + "\n", encoding="utf-8")


def read_host_clipboard_sharing() -> bool:
    """Read Android Emulator global clipboard sharing preference from macOS defaults."""
    res = subprocess.run(
        ["defaults", "read", "com.android.Emulator", "set.clipboardSharing"],
        capture_output=True,
        text=True,
        timeout=5,
    )
    if res.returncode != 0:
        return False
    return res.stdout.strip().lower() in ("1", "true", "yes")


def ensure_host_clipboard_sharing() -> bool:
    """Force-enable Android Emulator clipboard sharing, disable pinch-to-zoom overlay, and forward shortcuts."""
    subprocess.run(
        ["defaults", "write", "com.android.Emulator", "set.clipboardSharing", "-bool", "true"],
        capture_output=True,
        text=True,
        timeout=5,
    )
    subprocess.run(
        ["defaults", "write", "com.android.Emulator", "set.disablePinchToZoom", "-bool", "true"],
        capture_output=True,
        text=True,
        timeout=5,
    )
    subprocess.run(
        ["defaults", "write", "com.android.Emulator", "set.forwardShortcutsToDevice", "-bool", "true"],
        capture_output=True,
        text=True,
        timeout=5,
    )
    return read_host_clipboard_sharing()


def ensure_avd_conf_keycode_forwarding(name: str) -> None:
    """Ensure QSettings AVD.conf disables enforceKeycodeForwarding so QtRawKeyboardInput handles Cmd+A/C/V/X/Z."""
    conf_path = avd_dir(name) / "AVD.conf"
    key = "set\\enforceKeycodeForwarding"
    target_line = f"{key}=false"

    if not conf_path.exists():
        conf_path.write_text(f"[perAvd]\n{target_line}\n", encoding="utf-8")
        return

    lines = conf_path.read_text(encoding="utf-8").splitlines()
    out: list[str] = []
    in_per_avd = False
    found_per_avd = False
    wrote_key = False

    for line in lines:
        stripped = line.strip()
        if stripped.startswith("[") and stripped.endswith("]"):
            if in_per_avd and not wrote_key:
                out.append(target_line)
                wrote_key = True
            in_per_avd = stripped == "[perAvd]"
            if in_per_avd:
                found_per_avd = True
            out.append(line)
            continue
        if in_per_avd and stripped.split("=", 1)[0].strip() == key:
            if not wrote_key:
                out.append(target_line)
                wrote_key = True
            continue
        out.append(line)

    if in_per_avd and not wrote_key:
        out.append(target_line)
        wrote_key = True

    if not found_per_avd:
        if out and out[-1] != "":
            out.append("")
        out.append("[perAvd]")
        out.append(target_line)

    conf_path.write_text("\n".join(out) + "\n", encoding="utf-8")


def sync_avd_config(name: str, meta: dict, preset: dict) -> None:
    cfg = avd_dir(name) / "config.ini"
    audio_val = "yes" if meta.get("audio_enabled", False) else "no"
    sensors_off = bool(preset.get("disable_unused_sensors", True))
    identity = meta["identity"]
    updates = {
        "AvdId": name,
        "avd.ini.displayname": name,
        "hw.cpu.ncore": str(preset["cpu_cores"]),
        "hw.ramSize": str(preset["ram_mb"]),
        "vm.heapSize": str(preset["heap_mb"]),
        "hw.lcd.width": str(preset["width"]),
        "hw.lcd.height": str(preset["height"]),
        "hw.lcd.density": str(preset["dpi"]),
        "hw.gpu.enabled": "yes",
        "hw.gpu.mode": meta.get("gpu_mode", preset.get("gpu_mode", "host")),
        "hw.keyboard": "yes",
        "hw.keyboard.lid": "no",
        "hw.keyboard.charmap": "qwerty2",
        "hw.dPad": "yes",
        "hw.audioInput": audio_val,
        "hw.audioOutput": audio_val,
        "disk.dataPartition.size": f"{preset['disk_data_mb']}M",
        "hw.device.manufacturer": identity["manufacturer"],
        "hw.device.name": identity["model"],
        "fastboot.chosenSnapshotFile": "",
        "fastboot.forceChosenSnapshotBoot": "no",
        "fastboot.forceColdBoot": "yes",
        "fastboot.forceFastBoot": "no",
    }
    if sensors_off:
        updates.update({
            "hw.sensors.proximity": "no",
            "hw.sensors.magnetic_field": "no",
            "hw.sensors.orientation": "no",
            "hw.gps": "no",
            "hw.camera.back": "none",
            "hw.camera.front": "none",
        })
    else:
        updates.update({
            "hw.sensors.proximity": "yes",
            "hw.sensors.magnetic_field": "yes",
            "hw.sensors.orientation": "yes",
            "hw.gps": "yes",
        })
    write_ini(cfg, updates)
    ensure_avd_conf_keycode_forwarding(name)


def folder_size_mb(path: Path) -> float:
    if not path.exists():
        return 0.0
    res = subprocess.run(["du", "-sk", str(path)], capture_output=True, text=True, timeout=10)
    if res.returncode == 0 and res.stdout.strip():
        kb = int(res.stdout.strip().split()[0])
        return round(kb / 1024.0, 1)
    return 0.0


def compute_restart_state(meta: dict, is_running: bool) -> tuple[bool, list[str]]:
    if not is_running:
        return False, []
    boot_cfg = meta.get("boot_config") or {}
    if not boot_cfg:
        return False, []
    reasons = []
    if boot_cfg.get("audio_enabled") != meta.get("audio_enabled"):
        reasons.append("Audio diubah — restart untuk menerapkan")
    if boot_cfg.get("preset") != meta.get("preset"):
        reasons.append("Preset CPU/RAM/resolusi diubah — restart untuk menerapkan")
    if boot_cfg.get("gpu_mode") != meta.get("gpu_mode"):
        reasons.append("Mode GPU diubah — restart untuk menerapkan")
    return len(reasons) > 0, reasons


def build_status_payload() -> dict:
    env_cfg = load_json(CONFIG_DIR / "env.json")
    presets_cfg = load_json(CONFIG_DIR / "presets.json")
    profiles_cfg = load_json(CONFIG_DIR / "device_profiles.json")

    installed = installed_images_set()
    adb_map = live_adb_map()
    pids = running_emulator_pids()
    metas = load_all_metas()

    enriched = []
    for meta in metas:
        name = meta["name"]
        port = meta["port"]
        serial = f"emulator-{port}"
        adb_state = adb_map.get(serial)
        proc_pid = pids.get(name) or (meta.get("pid") if pid_alive(meta.get("pid")) else None)
        is_running = (adb_state is not None) or (proc_pid is not None)
        needs_restart, restart_reasons = compute_restart_state(meta, is_running)

        item = dict(meta)
        cfg_map = dict(parse_ini(avd_dir(name) / "config.ini"))
        item["keyboard_enabled"] = (
            cfg_map.get("hw.keyboard", "").lower() in ("yes", "true")
            and cfg_map.get("hw.keyboard.lid", "no").lower() in ("no", "false")
        )
        item["hide_virtual_keyboard"] = bool(meta.get("hide_virtual_keyboard", True))
        item["native_shortcuts_ready"] = (meta.get("live_verified", {}).get("QWERTY_CTRL") == "1")
        item["running"] = is_running
        item["adb_serial"] = serial
        item["adb_state"] = adb_state or ("booting" if is_running else "offline")
        item["pid"] = proc_pid
        item["disk_mb"] = folder_size_mb(avd_dir(name))
        item["android_label"] = ANDROID_VERSIONS.get(meta["android_key"], {}).get("label", meta["android_key"])
        item["needs_restart"] = needs_restart
        item["restart_reasons"] = restart_reasons
        enriched.append(item)

    images_list = []
    for key, info in ANDROID_VERSIONS.items():
        img_dir = image_dir_for(info)
        images_list.append({
            "key": key,
            "api": info["api"],
            "label": info["label"],
            "package": info["package"],
            "installed": key in installed,
            "has_play_store": info.get("has_play_store", False),
            "ramdisk_patched": (img_dir / "ramdisk.img.bak").exists(),
            "default": info["default"],
        })

    profiles_summary = [
        {
            "id": p["id"],
            "display_name": p["display_name"],
            "mac_oui": p["mac_oui"],
            "brand": p["props"]["ro.product.brand"],
            "manufacturer": p["props"]["ro.product.manufacturer"],
            "model": p["props"]["ro.product.model"],
            "fingerprint": p["props"]["ro.build.fingerprint"],
        }
        for p in profiles_cfg.get("profiles", [])
    ]

    return {
        "ok": True,
        "host": env_cfg.get("host", {}),
        "emulator_installed": Path(EMULATOR_BIN).exists(),
        "resetprop_available": RESETPROP_LOCAL.exists(),
        "clipboard_sharing_enabled": read_host_clipboard_sharing(),
        "cliphelper_available": CLIPHELPER_LOCAL.exists(),
        "android_images": images_list,
        "presets": presets_cfg.get("presets", {}),
        "default_preset": presets_cfg.get("default_preset", "lite"),
        "profiles": profiles_summary,
        "instances": enriched,
        "adb_devices_raw": adb_map,
    }


def cmd_status(_args) -> dict:
    return build_status_payload()


def cmd_create(args) -> dict:
    name = sanitize_name(args.name)
    if avd_dir(name).exists() or avd_ini(name).exists():
        raise RuntimeError(f"Instance '{name}' sudah ada.")
    if args.android not in ANDROID_VERSIONS:
        raise ValueError(f"Versi Android '{args.android}' tidak didukung.")
    if args.android not in installed_images_set():
        pkg = ANDROID_VERSIONS[args.android]["package"]
        raise RuntimeError(f"System image {pkg} belum terunduh. Unduh dulu lewat dropdown versi Android.")

    presets_cfg = load_json(CONFIG_DIR / "presets.json")
    presets = presets_cfg["presets"]
    if args.preset not in presets:
        raise ValueError(f"Preset '{args.preset}' tidak dikenal.")
    preset = presets[args.preset]

    profiles_cfg = load_json(CONFIG_DIR / "device_profiles.json")
    api_level = ANDROID_VERSIONS[args.android]["api"]
    pkg = ANDROID_VERSIONS[args.android]["package"]

    metas = load_all_metas()
    port = allocate_port(metas, live_adb_map())
    identity = generate_identity(profiles_cfg, args.profile)

    AVD_HOME.mkdir(parents=True, exist_ok=True)
    res = run_cmd(
        [AVDMANAGER_BIN, "create", "avd", "-n", name, "-k", pkg, "--force"],
        timeout=120,
        stdin_text="no\n",
    )
    if res.returncode != 0:
        raise RuntimeError(f"avdmanager gagal: {res.stderr.strip() or res.stdout.strip()}")

    audio_enabled = (args.audio == "on") if args.audio in ("on", "off") else (not preset.get("no_audio", True))
    meta = {
        "name": name,
        "android_key": args.android,
        "api_level": api_level,
        "has_play_store": ANDROID_VERSIONS[args.android].get("has_play_store", False),
        "preset": args.preset,
        "gpu_mode": args.gpu or preset.get("gpu_mode", "host"),
        "audio_enabled": audio_enabled,
        "hide_virtual_keyboard": True,
        "boot_config": None,
        "port": port,
        "created_at": now_iso(),
        "cloned_from": None,
        "identity": identity,
        "spoof_status": "pending",
        "spoof_message": "Menunggu boot untuk injeksi resetprop.",
        "live_verified": {},
        "pid": None,
    }
    sync_avd_config(name, meta, preset)
    if ANDROID_VERSIONS[args.android].get("has_play_store"):
        write_ini(avd_dir(name) / "config.ini", {"PlayStore.enabled": "true"})
    save_json(meta_path(name), meta)
    return {"ok": True, "message": f"Instance '{name}' ({identity['display_name']}) berhasil dibuat.", "instance": meta}


def cmd_clone(args) -> dict:
    src = sanitize_name(args.source)
    dst = sanitize_name(args.name)
    if not avd_dir(src).exists() or not meta_path(src).exists():
        raise RuntimeError(f"Instance sumber '{src}' tidak ditemukan.")
    if avd_dir(dst).exists() or avd_ini(dst).exists():
        raise RuntimeError(f"Instance tujuan '{dst}' sudah ada.")

    pids = running_emulator_pids()
    src_meta = load_json(meta_path(src))
    adb_map = live_adb_map()
    if src in pids or f"emulator-{src_meta['port']}" in adb_map:
        raise RuntimeError(f"Hentikan '{src}' terlebih dahulu sebelum melakukan clone agar disk userdata konsisten.")

    src_dir = avd_dir(src)
    dst_dir = avd_dir(dst)
    cp_res = subprocess.run(["cp", "-c", "-R", str(src_dir), str(dst_dir)], capture_output=True, text=True)
    if cp_res.returncode != 0:
        shutil.rmtree(dst_dir, ignore_errors=True)
        cp_res2 = subprocess.run(["cp", "-R", str(src_dir), str(dst_dir)], capture_output=True, text=True)
        if cp_res2.returncode != 0:
            raise RuntimeError(f"Gagal menyalin AVD: {cp_res2.stderr}")

    # Clean runtime locks, cached qemu hardware config, and snapshots so clone boots cleanly
    for stale in list(dst_dir.glob("*.lock")) + list(dst_dir.glob("cache.img*")) + [dst_dir / "hardware-qemu.ini"]:
        try:
            if stale.is_dir():
                shutil.rmtree(stale, ignore_errors=True)
            else:
                stale.unlink(missing_ok=True)
        except Exception:
            pass
    shutil.rmtree(dst_dir / "snapshots", ignore_errors=True)

    avd_ini(dst).write_text(
        f"avd.ini.encoding=UTF-8\npath={dst_dir}\npath.rel=avd/{dst}.avd\ntarget=android-{src_meta['api_level']}\n",
        encoding="utf-8",
    )

    presets_cfg = load_json(CONFIG_DIR / "presets.json")
    profiles_cfg = load_json(CONFIG_DIR / "device_profiles.json")
    metas = load_all_metas()
    port = allocate_port(metas, adb_map)
    new_identity = generate_identity(
        profiles_cfg,
        args.profile,
        exclude_profile_id=src_meta["identity"].get("profile_id"),
    )

    new_meta = dict(src_meta)
    new_meta.update({
        "name": dst,
        "port": port,
        "created_at": now_iso(),
        "cloned_from": src,
        "hide_virtual_keyboard": bool(src_meta.get("hide_virtual_keyboard", True)),
        "boot_config": None,
        "identity": new_identity,
        "spoof_status": "pending",
        "spoof_message": "Clone APFS selesai; menunggu boot untuk injeksi resetprop.",
        "live_verified": {},
        "pid": None,
    })

    preset = presets_cfg["presets"][new_meta["preset"]]
    sync_avd_config(dst, new_meta, preset)
    save_json(meta_path(dst), new_meta)
    return {"ok": True, "message": f"Clone '{dst}' ({new_identity['display_name']}) selesai dari '{src}' (APFS CoW).", "instance": new_meta}


def cmd_start(args) -> dict:
    name = sanitize_name(args.name)
    kill_spoof_workers(name)
    if not meta_path(name).exists():
        raise RuntimeError(f"Instance '{name}' tidak ditemukan.")
    if not Path(EMULATOR_BIN).exists():
        raise RuntimeError("Binary Google Android Emulator belum terpasang.")

    meta = load_json(meta_path(name))
    pids = running_emulator_pids()
    adb_map = live_adb_map()
    if name in pids:
        return {"ok": True, "message": f"Instance '{name}' sudah berjalan.", "instance": meta}

    port = meta["port"]
    if f"emulator-{port}" in adb_map:
        port = allocate_port(load_all_metas(), adb_map)
        meta["port"] = port

    presets_cfg = load_json(CONFIG_DIR / "presets.json")
    preset = presets_cfg["presets"][meta["preset"]]
    ensure_host_clipboard_sharing()
    sync_avd_config(name, meta, preset)
    (avd_dir(name) / "hardware-qemu.ini").unlink(missing_ok=True)

    LOGS_DIR.mkdir(parents=True, exist_ok=True)
    emu_log = LOGS_DIR / f"{name}-emulator.log"
    spoof_log = LOGS_DIR / f"{name}-spoof.log"

    cmd = [
        EMULATOR_BIN,
        "-avd", name,
        "-port", str(port),
        "-cores", str(preset["cpu_cores"]),
        "-memory", str(preset["ram_mb"]),
        "-gpu", meta.get("gpu_mode", "host"),
        "-feature", "QtRawKeyboardInput",
        "-feature", "-KeycodeForwarding",
        "-no-snapshot-load",
        "-no-snapshot-save",
    ]
    if not RESETPROP_LOCAL.exists():
        cmd.append("-writable-system")
    if preset.get("no_boot_anim", True):
        cmd.append("-no-boot-anim")
    if not meta.get("audio_enabled", False):
        cmd.append("-no-audio")

    emu_env = build_env()
    if KBD_FIX_DYLIB.exists():
        existing_dyld = emu_env.get("DYLD_INSERT_LIBRARIES", "").strip()
        emu_env["DYLD_INSERT_LIBRARIES"] = (
            f"{KBD_FIX_DYLIB}:{existing_dyld}" if existing_dyld else str(KBD_FIX_DYLIB)
        )

    with emu_log.open("w", encoding="utf-8") as log_fh:
        proc = subprocess.Popen(
            cmd,
            env=emu_env,
            stdin=subprocess.DEVNULL,
            stdout=log_fh,
            stderr=subprocess.STDOUT,
            start_new_session=True,
        )

    meta["pid"] = proc.pid
    meta["boot_config"] = {
        "preset": meta["preset"],
        "audio_enabled": meta.get("audio_enabled", False),
        "gpu_mode": meta.get("gpu_mode", "host"),
    }
    meta["spoof_status"] = "waiting_boot"
    meta["spoof_message"] = "Menunggu sys.boot_completed=1 untuk injeksi resetprop..."
    save_json(meta_path(name), meta)

    with spoof_log.open("w", encoding="utf-8") as s_fh:
        subprocess.Popen(
            [sys.executable, str(Path(__file__).resolve()), "apply-spoof", "--name", name, "--port", str(port), "--wait-boot"],
            env=build_env(),
            stdin=subprocess.DEVNULL,
            stdout=s_fh,
            stderr=subprocess.STDOUT,
            start_new_session=True,
        )

    return {"ok": True, "message": f"Instance '{name}' dijalankan pada emulator-{port} (PID {proc.pid}).", "instance": meta}


def kill_spoof_workers(name: str) -> None:
    """Terminate any lingering background apply-spoof worker for this instance."""
    subprocess.run(
        ["pkill", "-f", f"engine\\.py apply-spoof --name {re.escape(name)}(\\s|$)"],
        capture_output=True,
        timeout=5,
    )


def stop_instance_internal(name: str) -> None:
    kill_spoof_workers(name)
    mp = meta_path(name)
    if not mp.exists():
        return
    meta = load_json(mp)
    serial = f"emulator-{meta['port']}"
    run_cmd([ADB_BIN, "-s", serial, "emu", "kill"], timeout=10)

    pids = running_emulator_pids()
    target_pid = pids.get(name) or meta.get("pid")
    deadline = time.time() + 8
    while time.time() < deadline and pid_alive(target_pid):
        time.sleep(0.4)

    if pid_alive(target_pid):
        try:
            os.kill(target_pid, signal.SIGTERM)
            time.sleep(1.5)
        except OSError:
            pass
    if pid_alive(target_pid):
        try:
            os.kill(target_pid, signal.SIGKILL)
        except OSError:
            pass

    meta["pid"] = None
    meta["boot_config"] = None
    save_json(mp, meta)


def cmd_stop(args) -> dict:
    name = sanitize_name(args.name)
    if not meta_path(name).exists():
        raise RuntimeError(f"Instance '{name}' tidak ditemukan.")
    stop_instance_internal(name)
    return {"ok": True, "message": f"Instance '{name}' dihentikan."}


def cmd_stop_all(_args) -> dict:
    subprocess.run(["pkill", "-f", r"engine\.py apply-spoof"], capture_output=True, timeout=5)
    stopped = []
    pids_map = running_emulator_pids()
    adb_map = live_adb_map()
    target_pids = []
    target_metas = []

    for meta in load_all_metas():
        name = meta["name"]
        serial = f"emulator-{meta['port']}"
        pid = pids_map.get(name) or (meta.get("pid") if pid_alive(meta.get("pid")) else None)
        if name in pids_map or serial in adb_map or pid:
            run_cmd([ADB_BIN, "-s", serial, "emu", "kill"], timeout=6)
            stopped.append(name)
            if pid:
                target_pids.append(pid)
            target_metas.append(name)

    for serial in adb_map:
        if serial.startswith("emulator-"):
            run_cmd([ADB_BIN, "-s", serial, "emu", "kill"], timeout=6)

    deadline = time.time() + 10
    while time.time() < deadline and any(pid_alive(p) for p in target_pids):
        time.sleep(0.3)

    for p in target_pids:
        if pid_alive(p):
            try:
                os.kill(p, signal.SIGTERM)
            except OSError:
                pass
    time.sleep(1.0)
    for p in target_pids:
        if pid_alive(p):
            try:
                os.kill(p, signal.SIGKILL)
            except OSError:
                pass

    for name in target_metas:
        mp = meta_path(name)
        if mp.exists():
            m = load_json(mp)
            m["pid"] = None
            m["boot_config"] = None
            save_json(mp, m)

    return {"ok": True, "message": f"Dihentikan: {', '.join(stopped) if stopped else 'tidak ada instance aktif'}."}


def cmd_restart(args) -> dict:
    name = sanitize_name(args.name)
    if not meta_path(name).exists():
        raise RuntimeError(f"Instance '{name}' tidak ditemukan.")
    stop_instance_internal(name)
    time.sleep(1.0)
    return cmd_start(argparse.Namespace(name=name))


def adb_shell(serial: str, script: str, timeout: int = 30) -> subprocess.CompletedProcess:
    return run_cmd([ADB_BIN, "-s", serial, "shell", script], timeout=timeout)


def wait_for_boot(serial: str, timeout: int = 210) -> None:
    deadline = time.time() + timeout
    while time.time() < deadline:
        res = run_cmd([ADB_BIN, "-s", serial, "shell", "getprop", "sys.boot_completed"], timeout=8)
        if res.returncode == 0 and res.stdout.strip() == "1":
            return
        time.sleep(1.5)
    raise RuntimeError(f"Timeout menunggu {serial} selesai boot.")


def detect_root_mode(serial: str) -> str:
    """Detect whether root commands run via adbd ('adbd') or Magisk su ('/debug_ramdisk/su', '/sbin/su', 'su')."""
    chk = run_cmd([ADB_BIN, "-s", serial, "shell", "id"], timeout=10)
    if chk.returncode == 0 and "uid=0" in chk.stdout:
        return "adbd"

    # For production Play Store builds patched with Magisk, check explicit su paths
    su_candidates = ["/debug_ramdisk/su", "/sbin/su", "su"]
    for _ in range(8):
        for su_bin in su_candidates:
            su_chk = run_cmd([ADB_BIN, "-s", serial, "shell", f"{su_bin} -c id"], timeout=10)
            if su_chk.returncode == 0 and "uid=0" in su_chk.stdout:
                return f"magisk_su:{su_bin}"
        time.sleep(1.5)

    run_cmd([ADB_BIN, "-s", serial, "root"], timeout=15)
    time.sleep(1.2)
    run_cmd([ADB_BIN, "-s", serial, "wait-for-device"], timeout=30)
    chk2 = run_cmd([ADB_BIN, "-s", serial, "shell", "id"], timeout=10)
    if chk2.returncode == 0 and "uid=0" in chk2.stdout:
        return "adbd"

    raise RuntimeError(f"Akses root tidak tersedia di {serial} (pastikan ramdisk Play Store sudah di-patch Magisk).")


def root_shell(serial: str, script: str, root_mode: str, timeout: int = 30) -> subprocess.CompletedProcess:
    if root_mode.startswith("magisk_su:"):
        su_bin = root_mode.split(":", 1)[1]
        return run_cmd([ADB_BIN, "-s", serial, "shell", f"{su_bin} -mm -c sh"], timeout=timeout, stdin_text=script)
    return run_cmd([ADB_BIN, "-s", serial, "shell", "sh"], timeout=timeout, stdin_text=script)


KEYLAYOUT_PATCH_SCRIPT = """KL_DST="/data/adb/mumuclone_qwerty.kl"
mkdir -p /data/adb
if [ -f /vendor/usr/keylayout/qwerty.kl ] && ! grep -q '^key 125 .*CTRL_LEFT' /vendor/usr/keylayout/qwerty.kl; then
  if grep -q '/vendor/usr/keylayout/qwerty.kl' /proc/mounts 2>/dev/null; then
    umount /vendor/usr/keylayout/qwerty.kl 2>/dev/null || true
  fi
  if ! [ -f "$KL_DST" ] || ! grep -q '^# MuMuClone-Mac v2:' "$KL_DST"; then
    cp /vendor/usr/keylayout/qwerty.kl "$KL_DST"
    cat <<'EOF_KL' >> "$KL_DST"

# MuMuClone-Mac v2: map macOS Cmd (evdev 29/97) & Ctrl (evdev 125/126) to Android CTRL
key 29    CTRL_LEFT
key 97    CTRL_RIGHT
key 125   CTRL_LEFT
key 126   CTRL_RIGHT
key 133   COPY
key 135   PASTE
key 137   CUT
EOF_KL
    grep -q '^key 399 ' "$KL_DST" || echo 'key 399   GRAVE' >> "$KL_DST"
  fi
  chmod 644 "$KL_DST"
  chcon u:object_r:vendor_keylayout_file:s0 "$KL_DST" 2>/dev/null || true
  if ! grep -q '/vendor/usr/keylayout/qwerty.kl' /proc/mounts 2>/dev/null; then
    mount -o bind "$KL_DST" /vendor/usr/keylayout/qwerty.kl 2>/dev/null || true
  fi
fi
"""


SU_PATH_BIND_SCRIPT = """if [ -x /debug_ramdisk/su ] && [ ! -e /system_ext/bin/su ] && [ -d /system_ext/bin ]; then
  rm -rf /data/adb/mumuclone_sysext_bin
  mkdir -p /data/adb/mumuclone_sysext_bin
  cp -a /system_ext/bin/. /data/adb/mumuclone_sysext_bin/
  ln -sf /debug_ramdisk/su /data/adb/mumuclone_sysext_bin/su
  chown root:shell /data/adb/mumuclone_sysext_bin /data/adb/mumuclone_sysext_bin/su 2>/dev/null || true
  chmod 0751 /data/adb/mumuclone_sysext_bin
  chmod 0755 /data/adb/mumuclone_sysext_bin/su
  chcon u:object_r:system_file:s0 /data/adb/mumuclone_sysext_bin 2>/dev/null || true
  chcon -h u:object_r:system_file:s0 /data/adb/mumuclone_sysext_bin/su 2>/dev/null || true
  mount -o bind /data/adb/mumuclone_sysext_bin /system_ext/bin 2>/dev/null || true
fi
"""


def apply_keylayout_bind_mount(serial: str, root_mode: str) -> bool:
    """Bind-mount patched qwerty.kl over /vendor/usr/keylayout/qwerty.kl; returns True if newly mounted."""
    before = root_shell(
        serial,
        "grep -c '^key 125 .*CTRL_LEFT' /vendor/usr/keylayout/qwerty.kl 2>/dev/null || echo 0",
        root_mode,
        timeout=10,
    ).stdout.strip().splitlines()[-1]
    if before == "1":
        return False

    root_shell(serial, KEYLAYOUT_PATCH_SCRIPT, root_mode, timeout=15)
    after = root_shell(
        serial,
        "grep -c '^key 125 .*CTRL_LEFT' /vendor/usr/keylayout/qwerty.kl 2>/dev/null || echo 0",
        root_mode,
        timeout=10,
    ).stdout.strip().splitlines()[-1]
    return after == "1"


def apply_via_resetprop(serial: str, props: dict, root_mode: str) -> tuple[bool, str]:
    """Inject props via Magisk resetprop (and persist post-fs-data.d hook when rooted via Magisk)."""
    rp_bin = ""
    if root_mode.startswith("magisk_su"):
        chk_sys_rp = root_shell(
            serial,
            "for p in /debug_ramdisk/resetprop /sbin/resetprop; do [ -x \"$p\" ] && echo \"$p\" && exit 0; done; true",
            root_mode,
            timeout=10,
        )
        rp_bin = chk_sys_rp.stdout.strip().splitlines()[0] if chk_sys_rp.stdout.strip() else ""

    if not rp_bin:
        if not RESETPROP_LOCAL.exists():
            return False, "resetprop-arm64 tidak ada"
        chk_bin = adb_shell(serial, f"[ -x {RESETPROP_REMOTE} ] && echo OK || echo MISS", timeout=10)
        if "OK" not in chk_bin.stdout:
            push_res = run_cmd([ADB_BIN, "-s", serial, "push", str(RESETPROP_LOCAL), RESETPROP_REMOTE], timeout=30)
            if push_res.returncode != 0:
                return False, f"Gagal push resetprop: {push_res.stderr.strip()}"
            adb_shell(serial, f"chmod 755 {RESETPROP_REMOTE}", timeout=10)
        rp_bin = RESETPROP_REMOTE

    lines = ["#!/system/bin/sh"]
    for key, val in props.items():
        lines.append(f"{rp_bin} -n {shlex.quote(key)} {shlex.quote(str(val))} || {rp_bin} {shlex.quote(key)} {shlex.quote(str(val))}")
    script_text = "\n".join(lines) + "\n"

    if root_mode.startswith("magisk_su"):
        persist_hook = (
            "mkdir -p /data/adb/post-fs-data.d /data/adb/service.d /data/adb/modules/mumuclone_su/system/bin\n"
            "rm -rf /data/adb/modules/mumuclone_su/system/vendor\n"
            "ln -sf /debug_ramdisk/su /data/adb/modules/mumuclone_su/system/bin/su\n"
            "cat <<'EOF_MOD' > /data/adb/modules/mumuclone_su/module.prop\n"
            "id=mumuclone_su\n"
            "name=MuMuClone SU Path\n"
            "version=1.2\n"
            "versionCode=3\n"
            "author=MuMuClone-Mac\n"
            "description=Expose su in /system/bin for adb shell\n"
            "EOF_MOD\n"
            "cat <<'EOF_HOOK' > /data/adb/post-fs-data.d/99-mumuclone-spoof.sh\n"
            + script_text
            + "\n"
            + KEYLAYOUT_PATCH_SCRIPT
            + "\n"
            + SU_PATH_BIND_SCRIPT
            + "EOF_HOOK\n"
            "chmod 755 /data/adb/post-fs-data.d/99-mumuclone-spoof.sh\n"
        )
        root_shell(serial, persist_hook, root_mode, timeout=20)

    res = root_shell(serial, script_text, root_mode, timeout=30)
    if res.returncode != 0:
        return False, f"resetprop gagal: {res.stderr.strip() or res.stdout.strip()}"
    return True, f"resetprop ({root_mode})"


def apply_via_build_prop(serial: str, props: dict) -> tuple[bool, str]:
    """Fallback method if resetprop is unavailable: patch build.prop with adb remount."""
    remount_res = run_cmd([ADB_BIN, "-s", serial, "remount"], timeout=30)
    remount_out = (remount_res.stdout + " " + remount_res.stderr).strip()

    chk = adb_shell(serial, "touch /system/.mumu_rw 2>/dev/null && rm -f /system/.mumu_rw && echo RW || echo RO", timeout=10)
    if "RW" not in chk.stdout or "reboot" in remount_out.lower():
        run_cmd([ADB_BIN, "-s", serial, "reboot"], timeout=20)
        wait_for_boot(serial, timeout=210)
        ensure_adb_root(serial)
        remount_res = run_cmd([ADB_BIN, "-s", serial, "remount"], timeout=30)
        remount_out = (remount_res.stdout + " " + remount_res.stderr).strip()

    chk2 = adb_shell(serial, "touch /system/.mumu_rw 2>/dev/null && rm -f /system/.mumu_rw && echo RW || echo RO", timeout=10)
    if "RW" not in chk2.stdout:
        return False, f"Partisi sistem tidak writable ({remount_out})"

    prop_block = "\n".join(f"{k}={v}" for k, v in props.items())
    patch_script = f"""
cat <<'EOF_PROPS' > /data/local/tmp/mumuclone_patch.props
{prop_block}
EOF_PROPS
for f in /system/build.prop /vendor/build.prop /product/etc/build.prop /system_ext/etc/build.prop /odm/etc/build.prop /system/etc/prop.default /vendor/default.prop /product/build.prop /system_ext/build.prop; do
  if [ -f "$f" ]; then
    cp "$f" /data/local/tmp/mumu_tmp_prop
    while IFS='=' read -r k v; do
      [ -z "$k" ] && continue
      grep -v "^$k=" /data/local/tmp/mumu_tmp_prop > /data/local/tmp/mumu_tmp_prop2
      mv /data/local/tmp/mumu_tmp_prop2 /data/local/tmp/mumu_tmp_prop
    done < /data/local/tmp/mumuclone_patch.props
    cat /data/local/tmp/mumuclone_patch.props >> /data/local/tmp/mumu_tmp_prop
    cat /data/local/tmp/mumu_tmp_prop > "$f"
    chmod 0644 "$f"
  fi
done
rm -f /data/local/tmp/mumu_tmp_prop /data/local/tmp/mumu_tmp_prop2 /data/local/tmp/mumuclone_patch.props
sync
"""
    patch_res = adb_shell(serial, patch_script, timeout=40)
    if patch_res.returncode != 0:
        return False, f"Gagal menulis build.prop: {patch_res.stderr.strip()}"
    return True, "build.prop"


def wait_for_framework_ready(serial: str, timeout: int = 120) -> None:
    """Wait until Zygote + PackageManager + SettingsProvider are responsive after stop && start."""
    time.sleep(3.0)
    deadline = time.time() + timeout
    while time.time() < deadline:
        pm_res = run_cmd([ADB_BIN, "-s", serial, "shell", "pm path android"], timeout=8)
        set_res = run_cmd([ADB_BIN, "-s", serial, "shell", "settings get global window_animation_scale"], timeout=8)
        anim_res = run_cmd([ADB_BIN, "-s", serial, "shell", "getprop init.svc.bootanim"], timeout=8)
        if (
            pm_res.returncode == 0
            and "package:" in pm_res.stdout
            and set_res.returncode == 0
            and "Failure" not in set_res.stdout
            and "Failure" not in set_res.stderr
            and anim_res.stdout.strip() in ("stopped", "")
        ):
            return
        time.sleep(1.5)
    raise RuntimeError(f"Timeout menunggu framework {serial} siap setelah soft-restart.")


def cmd_apply_spoof(args) -> dict:
    name = sanitize_name(args.name)
    mp = meta_path(name)
    if not mp.exists():
        raise RuntimeError(f"Metadata '{name}' tidak ditemukan.")
    meta = load_json(mp)
    port = args.port or meta["port"]
    serial = f"emulator-{port}"
    identity = meta["identity"]

    presets_cfg = load_json(CONFIG_DIR / "presets.json")
    preset = presets_cfg["presets"][meta["preset"]]
    spoof_props = build_spoof_props(identity)

    try:
        if args.wait_boot:
            wait_for_boot(serial, timeout=210)
        root_mode = detect_root_mode(serial)

        meta["spoof_status"] = "patching_props"
        meta["spoof_message"] = f"Menyuntikkan properti via resetprop ({root_mode})..."
        save_json(mp, meta)

        rp_ok, method_used = apply_via_resetprop(serial, spoof_props, root_mode)
        if not rp_ok:
            if root_mode != "adbd":
                raise RuntimeError(method_used)
            needs_reboot, method_used = apply_via_build_prop(serial, spoof_props)
            if needs_reboot:
                meta["spoof_message"] = "Reboot singkat untuk menerapkan fallback build.prop..."
                save_json(mp, meta)
                run_cmd([ADB_BIN, "-s", serial, "reboot"], timeout=20)
                wait_for_boot(serial, timeout=210)
                root_mode = detect_root_mode(serial)
        else:
            if root_mode.startswith("magisk_su"):
                root_shell(serial, SU_PATH_BIND_SCRIPT, root_mode, timeout=15)
            kl_just_mounted = apply_keylayout_bind_mount(serial, root_mode)
            # Refresh Zygote & InputReader if android.os.Build is stale OR qwerty.kl was just bind-mounted
            zygote_chk = root_shell(serial, "dumpsys package 2>/dev/null | grep -m1 'fingerprint=' || true", root_mode, timeout=15)
            if identity["fingerprint"] not in zygote_chk.stdout or kl_just_mounted:
                meta["spoof_message"] = "Soft-restart framework agar Zygote & InputReader memuat profil + keylayout baru..."
                save_json(mp, meta)
                root_shell(serial, "stop && sleep 1 && start", root_mode, timeout=20)
                wait_for_framework_ready(serial, timeout=120)
                root_mode = detect_root_mode(serial)

        # Runtime settings AFTER framework restart: android_id, animation scales, hard keyboard IME, Wi-Fi MAC
        anim = "0" if preset.get("disable_animations", True) else "1"
        show_ime = "0" if meta.get("hide_virtual_keyboard", True) else "1"
        for _attempt in range(8):
            runtime_script = (
                f"settings put secure android_id {shlex.quote(identity['android_id'])}\n"
                f"settings put secure show_ime_with_hard_keyboard {show_ime}\n"
                f"settings put global window_animation_scale {anim}\n"
                f"settings put global transition_animation_scale {anim}\n"
                f"settings put global animator_duration_scale {anim}\n"
            )
            root_shell(serial, runtime_script, root_mode, timeout=20)
            chk_aid = adb_shell(serial, "settings get secure android_id", timeout=10).stdout.strip()
            chk_anim = adb_shell(serial, "settings get global window_animation_scale", timeout=10).stdout.strip()
            if chk_aid == identity["android_id"] and chk_anim == anim:
                break
            time.sleep(2.0)

        mac_script = f"""
IFACE=""
if ip link show wlan0 >/dev/null 2>&1; then IFACE="wlan0"; elif ip link show eth0 >/dev/null 2>&1; then IFACE="eth0"; fi
if [ -n "$IFACE" ]; then
  if [ "$IFACE" = "wlan0" ]; then svc wifi disable 2>/dev/null || true; sleep 1; fi
  ip link set "$IFACE" down 2>/dev/null || true
  ip link set "$IFACE" address {shlex.quote(identity['mac'].lower())} 2>/dev/null || true
  ip link set "$IFACE" up 2>/dev/null || true
  if [ "$IFACE" = "wlan0" ]; then svc wifi enable 2>/dev/null || true; fi
fi
"""
        root_shell(serial, mac_script, root_mode, timeout=30)

        # Wait briefly for wlan0 to re-acquire IPv4 after MAC change
        for _ in range(10):
            ip_chk = adb_shell(serial, "ip -4 addr show wlan0 2>/dev/null | grep 'inet ' || true", timeout=8)
            if "inet " in ip_chk.stdout:
                break
            time.sleep(1.0)

        # Pre-push cliphelper.dex so Cmd+V/C/X remapper has zero first-use delay
        if CLIPHELPER_LOCAL.exists():
            try:
                ensure_cliphelper_pushed(serial)
            except Exception:
                pass

        # Verify live properties across base + partition namespaces + Zygote Build cache
        verify_cmd = (
            "echo BRAND=$(getprop ro.product.brand); "
            "echo MANUF=$(getprop ro.product.manufacturer); "
            "echo MODEL=$(getprop ro.product.model); "
            "echo DEVICE=$(getprop ro.product.device); "
            "echo NAME=$(getprop ro.product.name); "
            "echo SYS_MODEL=$(getprop ro.product.system.model); "
            "echo VEND_MODEL=$(getprop ro.product.vendor.model); "
            "echo PROD_MODEL=$(getprop ro.product.product.model); "
            "echo ODM_MODEL=$(getprop ro.product.odm.model); "
            "echo FP=$(getprop ro.build.fingerprint); "
            "echo SYS_FP=$(getprop ro.system.build.fingerprint); "
            "echo VEND_FP=$(getprop ro.vendor.build.fingerprint); "
            "echo PROD_FP=$(getprop ro.product.build.fingerprint); "
            "echo ODM_FP=$(getprop ro.odm.build.fingerprint); "
            "echo BOOT_FP=$(getprop ro.bootimage.build.fingerprint); "
            "echo VDLKM_FP=$(getprop ro.vendor_dlkm.build.fingerprint); "
            "echo DESC=$(getprop ro.build.description); "
            "echo FLAVOR=$(getprop ro.build.flavor); "
            "echo CHAR=$(getprop ro.build.characteristics); "
            "echo BOARD=$(getprop ro.product.board); "
            "echo SERIAL=$(getprop ro.serialno); "
            "echo BOOT_SERIAL=$(getprop ro.boot.serialno); "
            "echo ZYGOTE_FP=$(dumpsys package 2>/dev/null | grep -m1 'fingerprint=' | sed 's/.*fingerprint=//' | tr -d ' '); "
            "echo PLAY_STORE=$(pm path com.android.vending 2>/dev/null | head -n 1 || echo none); "
            f"echo ROOT_MODE={root_mode}; "
            "echo AID=$(settings get secure android_id); "
            "echo MAC=$(cat /sys/class/net/wlan0/address 2>/dev/null || cat /sys/class/net/eth0/address 2>/dev/null || echo unknown); "
            "echo SHOW_IME=$(settings get secure show_ime_with_hard_keyboard); "
            "echo QWERTY_CTRL=$(grep -c '^key 29 .*CTRL_LEFT' /vendor/usr/keylayout/qwerty.kl 2>/dev/null || echo 0); "
            "echo ANIM=$(settings get global window_animation_scale)"
        )
        v_res = root_shell(serial, verify_cmd, root_mode, timeout=20)
        verified = {}
        for line in v_res.stdout.splitlines():
            if "=" in line:
                k, v = line.split("=", 1)
                verified[k.strip()] = v.strip()

        expected_flavor = f"{identity['name']}-{identity.get('build_type', 'user')}"
        ok_match = (
            verified.get("MODEL") == identity["model"]
            and verified.get("SYS_MODEL") == identity["model"]
            and verified.get("VEND_MODEL") == identity["model"]
            and verified.get("FP") == identity["fingerprint"]
            and verified.get("VDLKM_FP") == identity["fingerprint"]
            and verified.get("DESC") == identity["build_description"]
            and verified.get("FLAVOR") == expected_flavor
            and verified.get("CHAR") == "default"
            and verified.get("SERIAL") == identity["serial"]
            and verified.get("BOOT_SERIAL") == identity["serial"]
            and identity.get("fingerprint") in verified.get("ZYGOTE_FP", "")
            and verified.get("AID") == identity["android_id"]
        )
        meta["live_verified"] = verified
        meta["spoof_status"] = "applied" if ok_match else "partial"
        meta["spoof_message"] = (
            f"Aktif via {method_used} + Zygote refresh: {verified.get('MODEL', '?')} · serial={verified.get('SERIAL', '?')}"
            if ok_match
            else f"Sebagian diterapkan ({method_used}): model={verified.get('MODEL')}, zygote={verified.get('ZYGOTE_FP')}"
        )
        save_json(mp, meta)
        return {"ok": True, "message": meta["spoof_message"], "instance": meta}
    except Exception as exc:
        meta["spoof_status"] = "error"
        meta["spoof_message"] = str(exc)
        save_json(mp, meta)
        raise


def cmd_reroll(args) -> dict:
    name = sanitize_name(args.name)
    mp = meta_path(name)
    if not mp.exists():
        raise RuntimeError(f"Instance '{name}' tidak ditemukan.")
    meta = load_json(mp)
    profiles_cfg = load_json(CONFIG_DIR / "device_profiles.json")
    presets_cfg = load_json(CONFIG_DIR / "presets.json")

    exclude = meta["identity"].get("profile_id") if args.profile == "random" else None
    new_identity = generate_identity(profiles_cfg, args.profile, exclude_profile_id=exclude)
    meta["identity"] = new_identity
    meta["spoof_status"] = "pending"
    meta["spoof_message"] = "Identitas baru dibuat; menunggu penerapan."
    sync_avd_config(name, meta, presets_cfg["presets"][meta["preset"]])
    save_json(mp, meta)

    adb_map = live_adb_map()
    serial = f"emulator-{meta['port']}"
    if serial in adb_map:
        spoof_log = LOGS_DIR / f"{name}-spoof.log"
        meta["spoof_status"] = "patching_props"
        save_json(mp, meta)
        with spoof_log.open("w", encoding="utf-8") as s_fh:
            subprocess.Popen(
                [sys.executable, str(Path(__file__).resolve()), "apply-spoof", "--name", name, "--port", str(meta["port"])],
                env=build_env(),
                stdin=subprocess.DEVNULL,
                stdout=s_fh,
                stderr=subprocess.STDOUT,
                start_new_session=True,
            )

    return {"ok": True, "message": f"Identitas '{name}' disetel ke {new_identity['display_name']}.", "instance": meta}


def cmd_configure(args) -> dict:
    name = sanitize_name(args.name)
    mp = meta_path(name)
    if not mp.exists():
        raise RuntimeError(f"Instance '{name}' tidak ditemukan.")
    meta = load_json(mp)
    presets_cfg = load_json(CONFIG_DIR / "presets.json")

    if args.preset:
        if args.preset not in presets_cfg["presets"]:
            raise ValueError(f"Preset '{args.preset}' tidak valid.")
        meta["preset"] = args.preset
        if args.audio is None:
            meta["audio_enabled"] = not presets_cfg["presets"][args.preset].get("no_audio", True)
    if args.audio in ("on", "off"):
        meta["audio_enabled"] = (args.audio == "on")
    if args.gpu in ("host", "angle_indirect"):
        meta["gpu_mode"] = args.gpu
    if getattr(args, "hide_ime", None) in ("on", "off"):
        meta["hide_virtual_keyboard"] = (args.hide_ime == "on")

    sync_avd_config(name, meta, presets_cfg["presets"][meta["preset"]])
    save_json(mp, meta)

    serial = f"emulator-{meta['port']}"
    adb_map = live_adb_map()
    if getattr(args, "hide_ime", None) in ("on", "off") and adb_map.get(serial) == "device":
        show_ime = "0" if meta.get("hide_virtual_keyboard", True) else "1"
        adb_shell(serial, f"settings put secure show_ime_with_hard_keyboard {show_ime}", timeout=10)

    is_running = (name in running_emulator_pids()) or (serial in adb_map)
    needs_restart, reasons = compute_restart_state(meta, is_running)
    msg = reasons[0] if needs_restart and reasons else f"Konfigurasi '{name}' diperbarui."
    return {
        "ok": True,
        "message": msg,
        "needs_restart": needs_restart,
        "instance": meta,
    }


def cmd_install_apk(args) -> dict:
    name = sanitize_name(args.name)
    mp = meta_path(name)
    if not mp.exists():
        raise RuntimeError(f"Instance '{name}' tidak ditemukan.")
    apk = Path(args.apk).expanduser()
    if not apk.is_file() or apk.suffix.lower() != ".apk":
        raise RuntimeError(f"File APK tidak valid: {apk}")

    meta = load_json(mp)
    serial = f"emulator-{meta['port']}"
    if live_adb_map().get(serial) != "device":
        raise RuntimeError(f"Instance '{name}' ({serial}) belum online. Jalankan instance dulu.")

    res = run_cmd([ADB_BIN, "-s", serial, "install", "-r", str(apk)], timeout=180)
    output = (res.stdout + "\n" + res.stderr).strip()
    if res.returncode != 0 or "Success" not in output:
        raise RuntimeError(f"Gagal install APK di {serial}: {output}")
    return {"ok": True, "message": f"APK '{apk.name}' berhasil dipasang ke '{name}' ({serial})."}


def cmd_delete(args) -> dict:
    name = sanitize_name(args.name)
    kill_spoof_workers(name)
    if meta_path(name).exists():
        try:
            stop_instance_internal(name)
        except Exception:
            pass
    shutil.rmtree(avd_dir(name), ignore_errors=True)
    avd_ini(name).unlink(missing_ok=True)
    for log in LOGS_DIR.glob(f"{name}-*.log"):
        log.unlink(missing_ok=True)
    return {"ok": True, "message": f"Instance '{name}' dihapus."}


def cmd_install_image(args) -> dict:
    if args.android not in ANDROID_VERSIONS:
        raise ValueError(f"Versi Android '{args.android}' tidak didukung.")
    info = ANDROID_VERSIONS[args.android]
    pkg = info["package"]
    plat = f"platforms;android-{info['api']}"
    res = run_cmd([SDKMANAGER_BIN, plat, pkg], timeout=600, stdin_text="y\ny\ny\ny\ny\n")
    if res.returncode != 0:
        raise RuntimeError(f"Gagal mengunduh {pkg}: {res.stderr.strip() or res.stdout.strip()}")

    extra = ""
    if info.get("has_play_store"):
        patch_script = ROOT / "scripts" / "patch_ramdisk.py"
        ramdisk = image_dir_for(info) / "ramdisk.img"
        if patch_script.exists() and ramdisk.exists():
            p_res = run_cmd([sys.executable, str(patch_script), "--ramdisk", str(ramdisk)], timeout=300)
            if p_res.returncode != 0:
                raise RuntimeError(f"Image terpasang, tetapi patch Magisk gagal: {p_res.stderr or p_res.stdout}")
            extra = " + ramdisk di-patch Magisk root."

    return {"ok": True, "message": f"{info['label']} ({pkg}) berhasil terpasang{extra}"}


def ensure_cliphelper_pushed(serial: str) -> None:
    if not CLIPHELPER_LOCAL.exists():
        raise RuntimeError(f"Helper DEX clipboard tidak ditemukan: {CLIPHELPER_LOCAL}")
    expected_size = str(CLIPHELPER_LOCAL.stat().st_size)
    chk = adb_shell(
        serial,
        f"[ -r {CLIPHELPER_REMOTE} ] && wc -c < {CLIPHELPER_REMOTE} || echo MISS",
        timeout=10,
    )
    if chk.stdout.strip() != expected_size:
        push_res = run_cmd([ADB_BIN, "-s", serial, "push", str(CLIPHELPER_LOCAL), CLIPHELPER_REMOTE], timeout=20)
        if push_res.returncode != 0:
            raise RuntimeError(f"Gagal push cliphelper.dex ke {serial}: {push_res.stderr.strip()}")
        adb_shell(serial, f"chmod 644 {CLIPHELPER_REMOTE}", timeout=10)


def run_cliphelper(serial: str, mode: str, b64_stdin: str | None = None) -> subprocess.CompletedProcess:
    """Invoke ClipHelper DEX as ADB shell UID 2000 first, falling back to system UID 1000 via root if needed."""
    shell_cmd = f"CLASSPATH={CLIPHELPER_REMOTE} app_process /system/bin ClipHelper {mode}"
    res = run_cmd([ADB_BIN, "-s", serial, "shell", shell_cmd], timeout=15, stdin_text=b64_stdin)
    combined = (res.stdout + "\n" + res.stderr)
    ok_shell = (
        res.returncode == 0
        and "Exception" not in combined
        and ((mode == "set-b64" and "OK" in res.stdout) or (mode == "get-b64" and "CLIP_B64:" in res.stdout))
    )
    if ok_shell:
        return res

    root_mode = detect_root_mode(serial)
    if root_mode.startswith("magisk_su:"):
        su_bin = root_mode.split(":", 1)[1]
        fb_cmd = [ADB_BIN, "-s", serial, "shell", f"{su_bin} 1000 -c {shlex.quote(shell_cmd)}"]
    else:
        fb_cmd = [ADB_BIN, "-s", serial, "shell", f"su 1000 -c {shlex.quote(shell_cmd)}"]
    return run_cmd(fb_cmd, timeout=15, stdin_text=b64_stdin)


def _preview_clip_text(text: str, limit: int = 44) -> str:
    compact = " ".join(text.splitlines()).strip()
    return compact if len(compact) <= limit else compact[:limit] + "..."


def cmd_clipboard_push(args) -> dict:
    name = sanitize_name(args.name)
    mp = meta_path(name)
    if not mp.exists():
        raise RuntimeError(f"Instance '{name}' tidak ditemukan.")
    meta = load_json(mp)
    serial = f"emulator-{meta['port']}"
    if live_adb_map().get(serial) != "device":
        raise RuntimeError(f"Instance '{name}' ({serial}) belum online.")

    if args.from_mac:
        pb = subprocess.run(["pbpaste"], capture_output=True, timeout=5)
        if pb.returncode != 0:
            raise RuntimeError("Gagal membaca clipboard macOS via pbpaste.")
        text = pb.stdout.decode("utf-8", errors="replace")
    elif args.text is not None:
        text = args.text
    else:
        raise ValueError("Berikan --from-mac atau --text untuk mengirim ke clipboard emulator.")

    if not text:
        raise RuntimeError("Clipboard Mac kosong — salin teks terlebih dahulu.")

    ensure_cliphelper_pushed(serial)
    b64 = base64.b64encode(text.encode("utf-8")).decode("ascii")
    res = run_cliphelper(serial, "set-b64", b64_stdin=b64 + "\n")
    if res.returncode != 0 or "OK" not in res.stdout:
        raise RuntimeError(f"Gagal menulis clipboard ke {serial}: {(res.stderr or res.stdout).strip()}")

    if args.paste:
        paste_res = run_cmd([ADB_BIN, "-s", serial, "shell", "input", "keyevent", "279"], timeout=10)
        if paste_res.returncode != 0:
            raise RuntimeError(f"Clipboard terpasang, tapi KEYCODE_PASTE gagal: {paste_res.stderr.strip()}")

    preview = _preview_clip_text(text)
    action_label = "ditempel ke fokus teks" if args.paste else "dikirim ke clipboard"
    return {
        "ok": True,
        "length": len(text),
        "pasted": bool(args.paste),
        "message": f"Teks ({len(text)} kar: \"{preview}\") {action_label} '{name}'.",
    }


def cmd_clipboard_pull(args) -> dict:
    name = sanitize_name(args.name)
    mp = meta_path(name)
    if not mp.exists():
        raise RuntimeError(f"Instance '{name}' tidak ditemukan.")
    meta = load_json(mp)
    serial = f"emulator-{meta['port']}"
    if live_adb_map().get(serial) != "device":
        raise RuntimeError(f"Instance '{name}' ({serial}) belum online.")

    ensure_cliphelper_pushed(serial)
    res = run_cliphelper(serial, "get-b64")
    if res.returncode != 0 or "CLIP_B64:" not in res.stdout:
        raise RuntimeError(f"Gagal membaca clipboard dari {serial}: {(res.stderr or res.stdout).strip()}")

    b64_line = ""
    for line in res.stdout.splitlines():
        s = line.strip()
        if s.startswith("CLIP_B64:"):
            b64_line = s.split("CLIP_B64:", 1)[1].strip()
            break

    text = base64.b64decode(b64_line).decode("utf-8", errors="replace") if b64_line else ""
    if not text:
        return {"ok": True, "text": "", "length": 0, "message": f"Clipboard di '{name}' saat ini kosong."}

    if args.to_mac:
        pb = subprocess.run(["pbcopy"], input=text.encode("utf-8"), capture_output=True, timeout=5)
        if pb.returncode != 0:
            raise RuntimeError("Gagal menulis ke clipboard macOS via pbcopy.")

    preview = _preview_clip_text(text)
    msg = (
        f"Clipboard dari '{name}' ({len(text)} kar: \"{preview}\") disalin ke Mac."
        if args.to_mac
        else f"Clipboard dari '{name}' ({len(text)} karakter) berhasil dibaca."
    )
    return {"ok": True, "text": text, "length": len(text), "message": msg}


def cmd_migrate_configs(_args) -> dict:
    """Apply physical keyboard & clipboard sharing configuration to all existing AVDs."""
    clip_ok = ensure_host_clipboard_sharing()
    presets_cfg = load_json(CONFIG_DIR / "presets.json")
    presets = presets_cfg.get("presets", {})
    default_preset = presets.get(presets_cfg.get("default_preset", "lite"))
    pids = running_emulator_pids()
    adb_map = live_adb_map()

    AVD_HOME.mkdir(parents=True, exist_ok=True)
    migrated = []
    needs_restart = []

    for item in sorted(AVD_HOME.iterdir()):
        if not (item.is_dir() and item.name.endswith(".avd")):
            continue
        name = item.name[:-4]
        mp = item / META_FILENAME
        cfg = item / "config.ini"

        if mp.exists():
            meta = load_json(mp)
            if "hide_virtual_keyboard" not in meta:
                meta["hide_virtual_keyboard"] = True
                save_json(mp, meta)
            preset = presets.get(meta.get("preset", "lite"), default_preset)
            sync_avd_config(name, meta, preset)
            serial = f"emulator-{meta['port']}"
        else:
            write_ini(cfg, {
                "hw.keyboard": "yes",
                "hw.keyboard.lid": "no",
                "hw.keyboard.charmap": "qwerty2",
                "hw.dPad": "yes",
            })
            ensure_avd_conf_keycode_forwarding(name)
            serial = ""

        is_running = (name in pids) or (serial in adb_map)
        if is_running:
            if adb_map.get(serial) == "device":
                show_ime = "0" if (not mp.exists() or meta.get("hide_virtual_keyboard", True)) else "1"
                adb_shell(serial, f"settings put secure show_ime_with_hard_keyboard {show_ime}", timeout=10)
            needs_restart.append(name)
        else:
            (item / "hardware-qemu.ini").unlink(missing_ok=True)

        migrated.append(name)

    return {
        "ok": True,
        "migrated": migrated,
        "needs_restart": needs_restart,
        "clipboard_sharing_enabled": clip_ok,
        "message": (
            f"Migrasi keyboard & clipboard selesai untuk {len(migrated)} instance"
            f" ({', '.join(migrated) if migrated else 'kosong'})."
        ),
    }


def main() -> int:
    parser = argparse.ArgumentParser(description="MuMuClone-Mac Backend Engine")
    sub = parser.add_subparsers(dest="cmd", required=True)

    sub.add_parser("status")
    sub.add_parser("stop-all")

    p_create = sub.add_parser("create")
    p_create.add_argument("--name", required=True)
    p_create.add_argument("--android", default="android-31-play")
    p_create.add_argument("--preset", default="lite")
    p_create.add_argument("--profile", default="random")
    p_create.add_argument("--audio", choices=["on", "off"], default=None)
    p_create.add_argument("--gpu", choices=["host", "angle_indirect"], default=None)

    p_clone = sub.add_parser("clone")
    p_clone.add_argument("--source", required=True)
    p_clone.add_argument("--name", required=True)
    p_clone.add_argument("--profile", default="random")

    p_start = sub.add_parser("start")
    p_start.add_argument("--name", required=True)

    p_stop = sub.add_parser("stop")
    p_stop.add_argument("--name", required=True)

    p_restart = sub.add_parser("restart")
    p_restart.add_argument("--name", required=True)

    p_spoof = sub.add_parser("apply-spoof")
    p_spoof.add_argument("--name", required=True)
    p_spoof.add_argument("--port", type=int, default=None)
    p_spoof.add_argument("--wait-boot", action="store_true")

    p_reroll = sub.add_parser("reroll")
    p_reroll.add_argument("--name", required=True)
    p_reroll.add_argument("--profile", default="random")

    p_cfg = sub.add_parser("configure")
    p_cfg.add_argument("--name", required=True)
    p_cfg.add_argument("--preset", default=None)
    p_cfg.add_argument("--audio", choices=["on", "off"], default=None)
    p_cfg.add_argument("--gpu", choices=["host", "angle_indirect"], default=None)
    p_cfg.add_argument("--hide-ime", choices=["on", "off"], default=None)

    p_apk = sub.add_parser("install-apk")
    p_apk.add_argument("--name", required=True)
    p_apk.add_argument("--apk", required=True)

    p_del = sub.add_parser("delete")
    p_del.add_argument("--name", required=True)

    p_img = sub.add_parser("install-image")
    p_img.add_argument("--android", required=True)

    p_cpush = sub.add_parser("clipboard-push")
    p_cpush.add_argument("--name", required=True)
    p_cpush.add_argument("--from-mac", action="store_true")
    p_cpush.add_argument("--text", default=None)
    p_cpush.add_argument("--paste", action="store_true")

    p_cpull = sub.add_parser("clipboard-pull")
    p_cpull.add_argument("--name", required=True)
    p_cpull.add_argument("--to-mac", action="store_true")

    sub.add_parser("migrate-configs")

    args = parser.parse_args()
    dispatch = {
        "status": cmd_status,
        "stop-all": cmd_stop_all,
        "create": cmd_create,
        "clone": cmd_clone,
        "start": cmd_start,
        "stop": cmd_stop,
        "restart": cmd_restart,
        "apply-spoof": cmd_apply_spoof,
        "reroll": cmd_reroll,
        "configure": cmd_configure,
        "install-apk": cmd_install_apk,
        "delete": cmd_delete,
        "install-image": cmd_install_image,
        "clipboard-push": cmd_clipboard_push,
        "clipboard-pull": cmd_clipboard_pull,
        "migrate-configs": cmd_migrate_configs,
    }
    try:
        out = dispatch[args.cmd](args)
        print(json.dumps(out, ensure_ascii=False))
        return 0
    except Exception as exc:
        print(json.dumps({"ok": False, "error": str(exc)}, ensure_ascii=False))
        return 1


if __name__ == "__main__":
    sys.exit(main())
