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

## Build dependencies (major distros)

> You need a 64-bit Linux system, lots of disk (**~200-300 GB** recommended for sources + build), RAM (16 GB+ recommended; 32 GB is comfortable), and a fast connection for `repo sync`.

### Arch Linux / Manjaro
```bash
sudo pacman -Syu --needed \
  base-devel git git-lfs repo python python-setuptools python-virtualenv \
  gnupg flex bison gperf zip curl unzip lzop rsync \
  ncurses ncurses5-compat-libs lib32-ncurses lib32-ncurses5-compat-libs \
  zlib lib32-zlib libffi libxml2 libxslt \
  openssl libelf lz4 squashfs-tools pngcrush schedtool \
  imagemagick sdl wxwidgets-gtk3 inetutils perl-switch \
  android-tools android-udev ccache
```

Notes (Arch):
- `ncurses5-compat-libs` and `lib32-ncurses5-compat-libs` are AUR packages on some setups; install with an AUR helper if needed (e.g. `yay -S ncurses5-compat-libs lib32-ncurses5-compat-libs`).
- Enable the **[multilib]** repo in `/etc/pacman.conf` (required for `lib32-*` packages), then `sudo pacman -Syu`.
- `repo` is available in Arch repos/community; if missing, install it from AUR or download the Google `repo` launcher manually.
- Use a recent Python 3 (Arch default is fine). Make sure `python` points to Python 3.

### Ubuntu / Debian (22.04+ recommended)
```bash
sudo apt-get update
sudo apt-get install -y \
  bc bison build-essential ccache curl flex g++-multilib gcc-multilib \
  git git-lfs gnupg gperf imagemagick lib32ncurses5-dev lib32readline-dev \
  lib32z1-dev libelf-dev liblz4-tool libncurses5 libncurses5-dev \
  libsdl1.2-dev libssl-dev libxml2 libxml2-utils lzop pngcrush rsync \
  schedtool squashfs-tools xsltproc zip zlib1g-dev python3 python-is-python3 unzip xz-utils repo
```

### Fedora
```bash
sudo dnf install -y \
  @development-tools \
  android-tools automake bison bzip2 bzip2-libs ccache curl dpkg-dev \
  flex gawk gcc gcc-c++ git git-lfs glibc-devel glibc-devel.i686 gnupg gperf \
  ImageMagick libstdc++-static libxml2-devel lz4-libs lzop make maven \
  ncurses ncurses-compat-libs ncurses-devel ncurses-devel.i686 \
  openssl-devel patch pngcrush python3 python3-mako python3-networkx \
  python3-pip python3-pyelftools rsync schedtool SDL squashfs-tools \
  syslinux-devel zip zlib-devel zlib-devel.i686
```
(You may also need the Google `repo` launcher: `curl https://storage.googleapis.com/git-repo-downloads/repo > ~/bin/repo && chmod a+x ~/bin/repo`.)

### openSUSE (Tumbleweed/Leap)
```bash
sudo zypper install -y \
  bc bison curl ccache flex gcc-c++ gcc-c++-32bit git git-lfs gperf \
  ImageMagick libncurses5 libncurses6 libxml2-tools lz4 lzop make patch \
  python3 python3-Mako python3-networkx rsync schedtool squashfs zip \
  zlib-devel zlib-devel-32bit libopenssl-devel
```

## Build instructions (local)

1. **Install dependencies** for your distro (see above).
2. **Configure git (required by repo):**
   ```bash
   git config --global user.name "Your Name"
   git config --global user.email "you@example.com"
   git lfs install
   ```
3. **Clone this repo:**
   ```bash
   git clone https://github.com/thederpyllamas/maverick-lineageos-18.1-gsi-android-go.git
   cd maverick-lineageos-18.1-gsi-android-go
   ```
4. **Run the build script:**
   ```bash
   ./build_maverick_gsi_los181_go.sh
   ```
   The script will:
   - `repo init` LineageOS 18.1
   - clone AndyCGYan `lineage_build_unified` / `lineage_patches_unified` (lineage-18.1)
   - `repo sync` the full source (large download)
   - apply patches + inject Android Go low-RAM config
   - build **regular** and **vndklite** passes for `a64_bvN` and `a64_bvS`
   - copy images to the output dir

5. **Outputs** (default): `~/build-output/maverick-los181-go/`
   - `lineage-18.1-<date>-UNOFFICIAL-a64_bvN-maverick-go.img`
   - `lineage-18.1-<date>-UNOFFICIAL-a64_bvS-maverick-go.img`
   - `lineage-18.1-<date>-UNOFFICIAL-a64_bvN-maverick-go-vndklite.img`
   - `lineage-18.1-<date>-UNOFFICIAL-a64_bvS-maverick-go-vndklite.img`

### Useful script options
```bash
# only init + sync sources (no build)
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
