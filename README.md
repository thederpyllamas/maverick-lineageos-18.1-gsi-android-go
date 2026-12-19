# LineageOS 18.1 GSI (Android 11) — Android Go build for Amazon Fire HD 10 (maverick)

This repo contains a small, reproducible build wrapper for **unofficial PHH/AndyCGYan-style LineageOS 18.1 treble GSIs** tuned for the **Amazon Fire HD 10 (9th gen, 2019, codename `maverick`, MediaTek MT8183, 2 GB RAM)**.

It is **GSI-based** (no device tree/kernel/vendor port). It exists because Andy Yan's LineageOS 18.1 vndklite GSI runs on this device, and the goal is to produce the same kind of GSI with **Android Go / low-RAM configuration** and **microG-compatible signature spoofing**.

> Unofficial project. Not affiliated with LineageOS, PHH, AndyCGYan, Google, Amazon, or microG.

## Android Go changes (what this repo adds)

The actual Android Go changes are intentionally small and live in `build_maverick_gsi_los181_go.sh` (they are applied during the build, after PHH generates the treble products).

### 1) Inherit Android's Go product defaults

The script injects this into `device/phh/treble/base.mk` (after `bash generate.sh lineage` regenerates/cleans that directory):

```make
# Android Go / low-RAM (2GB target: Amazon maverick)
# Full Go: maximum memory savings. Alternative: go_defaults_common.mk
$(call inherit-product, $(SRC_TARGET_DIR)/product/go_defaults.mk)

# Conservative low-RAM hints (complement go_defaults; harmless if duplicated)
PRODUCT_SYSTEM_DEFAULT_PROPERTIES += \
	ro.config.low_ram=true \
	ro.lmk.use_minfree_levels=true
```

**Why `go_defaults.mk` (default):** it is AOSP's full "Go" product configuration. It sets `ro.config.low_ram=true` and pulls in Go-oriented low-RAM behavior/defaults intended for memory-constrained devices. This is the best fit for the 2 GB maverick.

**Trade-off / fallback:** `go_defaults.mk` is the more aggressive option. If it causes regressions, change it to:

```make
$(call inherit-product, $(SRC_TARGET_DIR)/product/go_defaults_common.mk)
```

`go_defaults_common.mk` applies the common low-RAM baseline with fewer Go-specific behavior changes.

### 2) Explicit low-RAM properties

The build also pins:

- `ro.config.low_ram=true` — marks the device as low-RAM so the system/framework uses low-RAM behavior.
- `ro.lmk.use_minfree_levels=true` — conservative LMK hint for low-memory devices.

(These complement `go_defaults.mk`; harmless if duplicated.)

### 3) Variant marker property

Each image gets a marker so you can confirm what you flashed:

- `ro.maverick.gsi.variant=regular`
- `ro.maverick.gsi.variant=vndklite`

### What this does *not* change

- No device-specific kernel is built (GSI uses the device's existing kernel). Real zram sizing/tuning is kernel/device-vendor dependent and is not modified by this GSI.
- No vendor blobs are modified.
- No "Go apps" are forced; this applies the Android Go/low-RAM system configuration.

## Build outputs

Default architecture is **`a64`** (ARM 32-bit userspace + 64-bit binder), which matches maverick (`TARGET_ARCH=arm`, binder64). Default variants:

| Image | Variant | Root |
|---|---|---|
| `*-a64_bvN-maverick-go.img` | regular | no (bvN) |
| `*-a64_bvS-maverick-go.img` | regular | PHH su (bvS) |
| `*-a64_bvN-maverick-go-vndklite.img` | vndklite | no (bvN) |
| `*-a64_bvS-maverick-go-vndklite.img` | vndklite | PHH su (bvS) |

**Recommended first test:** `a64_bvN-maverick-go-vndklite.img` (you reported AndyCGYan's LOS 18.1 vndklite GSI works on maverick).

## How regular vs vndklite is handled

The script uses AndyCGYan's LineageOS 18.1 treble patch flow:

- **regular**: applies `patches_treble_phh` as-is.
- **vndklite**: applies `patches_treble_phh` but **skips** the 3 patches that disable vndk-lite handling:
  - `platform_bionic/0001-Use-vndk_lite-ld.config-only-on-same-version-vendor.patch`
  - `platform_bionic/0002-Ignore-vndk-lite-when-looking-for-ld.config.patch`
  - `platform_system_linkerconfig/0001-Disable-vndk.lite.patch`

This keeps vndk-lite behavior available for the vndklite pass.

## microG / signature spoofing

LineageOS 18.1 already contains **restricted/native signature spoofing support for microG** (the OS-side support used by microG, scoped to microG packages). This build does **not** apply an unsafe "allow any app to spoof signatures" patch.

The script also writes a small privapp-permissions stub for microG (`com.google.android.gms` / `com.google.android.gsf`) as a compatibility convenience.

After flashing, install microG and confirm in microG Self-Check that **system grants signature spoofing permission**.

## Build locally (Ubuntu)

Requirements: LineageOS 18.1 build deps, `git`, `git-lfs`, `repo`, Python 3, ~200GB+ free disk, RAM/swap, and time.

```bash
git clone https://github.com/thederpyllamas/maverick-lineageos-18.1-gsi-android-go.git
cd maverick-lineageos-18.1-gsi-android-go
./build_maverick_gsi_los181_go.sh
```

Useful options:

```bash
# only init + sync sources
./build_maverick_gsi_los181_go.sh --sync-only

# reuse an existing synced tree
SKIP_SYNC=1 ./build_maverick_gsi_los181_go.sh

# custom locations
WORKDIR=$HOME/los18-gsi-maverick OUTDIR=$HOME/build-output/maverick-los181-go ./build_maverick_gsi_los181_go.sh

# also build arm64 targets
BUILD_ARM64=1 ./build_maverick_gsi_los181_go.sh

# include AndyCGYan personal patches (off by default; can change UX/branding)
APPLY_PERSONAL_PATCHES=1 ./build_maverick_gsi_los181_go.sh
```

## GitHub Actions

A manual workflow is included: `.github/workflows/build-gsi.yml` (`workflow_dispatch`).

It installs build deps, runs the script, and uploads produced `.img` files as artifacts. GSI builds are very large; GitHub-hosted runners may run out of disk/time depending on configuration. For reliable builds, use a self-hosted runner or a local machine.

## Flashing (maverick / MT8183 / A-only)

> **Warning:** flashing can wipe data or soft-brick a device. Backup first. Battery > 50%.

Maverick is a legacy A-only device. Test **vndklite** first.

```bash
# confirm device
adb devices
adb reboot bootloader
fastboot devices
fastboot getvar product

# flash system GSI
fastboot flash system lineage-18.1-<date>-UNOFFICIAL-a64_bvN-maverick-go-vndklite.img

# recommended when switching ROM/GSI type
fastboot -w
fastboot reboot
```

You can also use TWRP if preferred. If the `system` partition is too small for the image, partition resizing is device-specific/risky and is not automated here.

## Verify after boot

```bash
adb shell getprop ro.config.low_ram          # true
adb shell getprop ro.maverick.gsi.variant     # regular or vndklite
adb shell getprop ro.product.cpu.abi          # armeabi-v7a / armeabi (a64)
adb shell dumpsys meminfo | head -30
adb shell cat /proc/swaps
```

## Bootloop / debug capture

```bash
adb wait-for-device
adb logcat -b all -d > /tmp/maverick-logcat.txt
adb logcat -b crash -d > /tmp/maverick-crash.txt
adb shell dmesg > /tmp/maverick-dmesg.txt || true
adb shell getprop | grep vndk
```

Try the other variant (regular vs vndklite, bvN vs bvS) if one fails to boot.

## Sources / credits

This project builds on the work of:

- **LineageOS** — https://lineageos.org/ (LineageOS 18.1 sources; Apache-2.0/AOSP licensing applies to upstream components)
- **PHH (phhusson)** — treble GSI device/framework work, including `device_phh_treble` and related treble repos: https://github.com/phhusson/device_phh_treble
- **AndyCGYan** — LineageOS GSI build/patch workflow this script follows:
  - https://github.com/AndyCGYan/lineage_build_unified (branch `lineage-18.1`)
  - https://github.com/AndyCGYan/lineage_patches_unified (branch `lineage-18.1`)
- **microG** — signature spoofing context / compatibility target: https://microg.org/

Upstream PHH/AndyCGYan repos listed above did not include an explicit top-level license file at the time this repo was prepared (checked 2026-12-18). This repository does **not** redistribute their source code; the build script clones them at build time and applies local configuration changes. Please respect upstream project licenses/terms.

## License

The original scripts/docs in this repository are licensed under the MIT License (see `LICENSE`). Upstream projects retain their own licenses.
