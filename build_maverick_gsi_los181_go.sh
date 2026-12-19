#!/usr/bin/env bash
set -euo pipefail

# Build LineageOS 18.1 (Android 11) PHH/Andy-style GSIs for Amazon Fire HD 10 2019 (maverick)
# with Android Go (low-RAM) tuning and microG signature spoofing.
#
# Outputs (default): a64_bvN + a64_bvS, both regular and vndklite (4 images)
#   - regular  : Andy treble patches as-is (includes PHH patches that disable vndk.lite)
#   - vndklite : same but with the 3 vndk.lite-disabling patches SKIPPED (lite handling kept)
#
# NOTE: This script WILL run `repo sync` and a full build when executed.
#       It does NOT run anything by itself; you run it.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORKDIR="${WORKDIR:-$HOME/los18-gsi-maverick}"
OUTDIR="${OUTDIR:-$HOME/build-output/maverick-los181-go}"
BUILD_DATE="$(date -u +%Y%m%d)"
JOBS="${JOBS:-$(nproc --all)}"

# Targets (maverick is MT8183 binder64/32-bit => a64)
# Format: "Name:phh_target"
TARGETS=(
  "A64BN:a64_bvN"
  "A64BS:a64_bvS"
)

# Set to 1 to also build arm64 targets
BUILD_ARM64="${BUILD_ARM64:-0}"
if [[ "$BUILD_ARM64" == "1" ]]; then
  TARGETS+=("64BN:arm64_bvN" "64BS:arm64_bvS")
fi

log() { printf '\n\033[1;32m[%s]\033[0m %s\n' "$(date +%H:%M:%S)" "$*"; }
warn() { printf '\n\033[1;33m[WARN]\033[0m %s\n' "$*"; }
die() { printf '\n\033[1;31m[ERR]\033[0m %s\n' "$*"; exit 1; }

need() { command -v "$1" >/dev/null 2>&1 || die "Missing required command: $1"; }

confirm() {
  local msg="$1"
  read -r -p "$msg [y/N] " ans || true
  [[ "${ans,,}" == "y" || "${ans,,}" == "yes" ]]
}

usage() {
  cat <<EOF
Usage: WORKDIR=~/los18-gsi-maverick OUTDIR=~/build-output ./build_maverick_gsi_los181_go.sh [--sync-only]

Env vars:
  WORKDIR      Source/build workspace (default: $HOME/los18-gsi-maverick)
  OUTDIR       Output image dir (default: $HOME/build-output/maverick-los181-go)
  JOBS         Make jobs (default: nproc)
  BUILD_ARM64  Also build arm64 bvN/bvS (default: 0)
  SKIP_SYNC    Set to 1 to skip repo sync (default: 0)
EOF
}

if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then usage; exit 0; fi
SYNC_ONLY=0
[[ "${1:-}" == "--sync-only" ]] && SYNC_ONLY=1

need git
need repo
need python3

mkdir -p "$WORKDIR" "$OUTDIR"

log "Workspace: $WORKDIR"
log "Output:    $OUTDIR"
log "Targets:   ${TARGETS[*]}"

cd "$WORKDIR"

if [[ ! -d .repo ]]; then
  log "Initializing LineageOS 18.1 manifest"
  repo init -u https://github.com/LineageOS/android.git -b lineage-18.1 --git-lfs
else
  log "Repo already initialized (.repo exists) - skipping repo init"
fi

log "Installing local manifest (PHH treble)"
mkdir -p .repo/local_manifests
cp -f "$SCRIPT_DIR/local_manifests_treble/manifest.xml" .repo/local_manifests/maverick_gsi.xml

log "Cloning AndyCGYan build/patch repos (lineage-18.1)"
if [[ ! -d lineage_build_unified ]]; then
  git clone https://github.com/AndyCGYan/lineage_build_unified.git lineage_build_unified -b lineage-18.1
else
  git -C lineage_build_unified fetch --all || true
fi
if [[ ! -d lineage_patches_unified ]]; then
  git clone https://github.com/AndyCGYan/lineage_patches_unified.git lineage_patches_unified -b lineage-18.1
else
  git -C lineage_patches_unified fetch --all || true
fi

# Install our patches into lineage_patches_unified (personal patch groups are picked up by buildbot)
# NOTE: do NOT put device_phh_treble patches in patches_treble_personal because Andy's finalize_treble()
# runs `git clean -fdx` inside device/phh/treble and would wipe them. We inject Go defaults after generate.sh.
log "Installing microG/platform personal patches (if any)"
mkdir -p lineage_patches_unified/patches_platform_personal/frameworks_base
cp -f "$SCRIPT_DIR"/patches/platform_personal/frameworks_base/*.patch lineage_patches_unified/patches_platform_personal/frameworks_base/ 2>/dev/null || true

mkdir -p "$WORKDIR/.maverick_patches"
cp -f "$SCRIPT_DIR"/patches/treble_personal/device_phh_treble/*.patch "$WORKDIR/.maverick_patches/" 2>/dev/null || true

if [[ "${SKIP_SYNC:-0}" != "1" ]]; then
  log "Syncing sources (this is large / takes a while)"
  repo sync -c --force-sync --no-clone-bundle --no-tags -j"$JOBS"
else
  warn "SKIP_SYNC=1 set - skipping repo sync"
fi

[[ "$SYNC_ONLY" == "1" ]] && { log "sync-only requested; exiting"; exit 0; }

# Sanity check: required PHH device dir exists
[[ -d device/phh/treble ]] || die "device/phh/treble not found after sync. Check manifest/network."

apply_patch_dir() {
  local dir="$1"
  [[ -d "$dir" ]] || return 0
  log "Applying patches from $dir"
  bash ./lineage_build_unified/apply_patches.sh "$dir"
}

apply_treble_phh_but_skip_vndklite_disablers() {
  # Andy/PHH 18.1 patches_treble_phh includes 3 patches that DISABLE vndk.lite.
  # For a "vndklite" build we skip those so lite handling remains enabled.
  local src="lineage_patches_unified/patches_treble_phh"
  local tmp="$WORKDIR/.tmp_patches_treble_phh_vndklite"
  rm -rf "$tmp"
  cp -a "$src" "$tmp"
  rm -f "$tmp/platform_system_linkerconfig/0001-Disable-vndk.lite.patch"
  rm -f "$tmp/platform_bionic/0001-Use-vndk_lite-ld.config-only-on-same-version-vendor.patch"
  rm -f "$tmp/platform_bionic/0002-Ignore-vndk-lite-when-looking-for-ld.config.patch"
  apply_patch_dir "$tmp"
}

reset_tree_state() {
  # Best-effort reset of patched projects so we can do a second pass cleanly.
  # This is intentionally conservative; if it fails, do a fresh WORKDIR.
  warn "Resetting patched projects (best-effort). For a perfectly clean rebuild, use a fresh WORKDIR."
  local projects=(
    frameworks/base
    frameworks/native
    frameworks/opt/net/wifi
    frameworks/opt/telephony
    system/core
    system/nfc
    system/netd
    system/vold
    system/extras
    system/bt
    system/memory/lmkd
    system/linkerconfig
    external/selinux
    packages/apps/Bluetooth
    packages/apps/Settings
    packages/services/Telephony
    packages/apps/Nfc
    bootable/recovery
    device/phh/treble
    build/make
    vendor/lineage
    bionic
  )
  for p in "${projects[@]}"; do
    if [[ -d "$p/.git" ]]; then
      (cd "$p" && git reset --hard HEAD >/dev/null 2>&1 && git clean -fd >/dev/null 2>&1) || true
    fi
  done
}

prep_treble_base() {
  log "Applying prerequisite PHH/treble patches"
  apply_patch_dir lineage_patches_unified/patches_treble_prerequisite
}

finalize_treble() {
  log "Finalizing device/phh/treble (generate.sh)"
  rm -f device/*/sepolicy/common/private/genfs_contexts || true
  (cd device/phh/treble && git clean -fdx && bash generate.sh lineage)

  # Re-apply Go/low-RAM defaults AFTER generate.sh (generate.sh cleans the dir)
  log "Injecting Android Go (low-RAM) defaults into device/phh/treble/base.mk"
  local base_mk="device/phh/treble/base.mk"
  if ! grep -q "go_defaults.mk" "$base_mk"; then
    tmpf=$(mktemp)
    cat > "$tmpf" <<'MK'
# Android Go / low-RAM (2GB target: Amazon maverick)
# Full Go: maximum memory savings. Alternative: go_defaults_common.mk
$(call inherit-product, $(SRC_TARGET_DIR)/product/go_defaults.mk)

# Conservative low-RAM hints (complement go_defaults; harmless if duplicated)
PRODUCT_SYSTEM_DEFAULT_PROPERTIES += \
	ro.config.low_ram=true \
	ro.lmk.use_minfree_levels=true

MK
    cat "$tmpf" "$base_mk" > "${base_mk}.new" && mv "${base_mk}.new" "$base_mk"
    rm -f "$tmpf"
  fi
}

post_patch_fixes() {
  # microG: LOS 18.1 already has restricted signature spoofing for com.google.android.gms.
  # We DO NOT apply broad "any app can spoof" patches. Ensure privapp permission is present for GmsCore
  # if/when microG is installed as priv-app (harmless otherwise).
  log "Ensuring microG signature-spoof privapp permission exists (restricted spoofing is built into LOS 18.1)"
  mkdir -p vendor/lineage/prebuilt/common/etc/permissions
  cat > vendor/lineage/prebuilt/common/etc/permissions/privapp-permissions-microg.xml <<'XML'
<?xml version="1.0" encoding="utf-8"?>
<permissions>
    <!-- microG GmsCore: allow signature spoofing (LOS 18.1 restricted spoofing supports microG) -->
    <privapp-permissions package="com.google.android.gms">
        <permission name="android.permission.FAKE_PACKAGE_SIGNATURE"/>
    </privapp-permissions>
    <privapp-permissions package="com.google.android.gsf">
        <permission name="android.permission.FAKE_PACKAGE_SIGNATURE"/>
    </privapp-permissions>
</permissions>
XML

  # Safety: keep adb insecure off by default in userdebug; Andy script sets it, but be explicit.
  export WITH_ADB_INSECURE="${WITH_ADB_INSECURE:-false}"
}

build_one() {
  local name="$1" target="$2" variant="$3" # variant=regular|vndklite
  log "=== BUILD: $name ($target) [$variant] ==="
  source build/envsetup.sh >/dev/null
  # PHH generate.sh names products treble_* (PRODUCT_NAME=treble_<target>).
  # Try common lunch names for robustness across PHH/Andy variants.
  lunch "treble_${target}-userdebug" 2>/dev/null || \
    lunch "lineage_${target}-userdebug" 2>/dev/null || \
    lunch "lineage_${target}-eng" 2>/dev/null || \
    { echo "Could not lunch target ${target}. Available:"; lunch 2>/dev/null | grep -i "${target}" || true; exit 1; }
  make installclean
  make -j"$JOBS" systemimage
  make vndk-test-sepolicy || warn "vndk-test-sepolicy failed (non-fatal for image output)"

  local variant_suffix=""
  [[ "$variant" == "vndklite" ]] && variant_suffix="-vndklite"
  local out="$OUTDIR/lineage-18.1-${BUILD_DATE}-UNOFFICIAL-${target}-maverick-go${variant_suffix}.img"
  cp -f "$OUT/system.img" "$out"
  log "Wrote: $out"
}

run_pass() {
  local variant="$1" # regular|vndklite
  log "========== PASS: $variant =========="

  reset_tree_state
  prep_treble_base

  # PHH treble patches: regular applies all; vndklite skips the 3 vndk.lite-disabling patches
  if [[ "$variant" == "regular" ]]; then
    apply_patch_dir lineage_patches_unified/patches_treble_phh
  else
    apply_treble_phh_but_skip_vndklite_disablers
  fi

  # Platform + treble patches
  apply_patch_dir lineage_patches_unified/patches_platform
  apply_patch_dir lineage_patches_unified/patches_treble

  # Personal patches: OFF by default (Andy's personal patches change UX/branding).
  # Our Go defaults are injected after finalize_treble; microG spoofing is native in LOS 18.1.
  if [[ "${APPLY_PERSONAL_PATCHES:-0}" == "1" ]]; then
    apply_patch_dir lineage_patches_unified/patches_platform_personal
    apply_patch_dir lineage_patches_unified/patches_treble_personal
  else
    log "Skipping Andy personal patches (set APPLY_PERSONAL_PATCHES=1 to include them)"
  fi

  finalize_treble

  # vndklite/regular marker prop (after finalize_treble because it regenerates/cleans)
  if [[ "$variant" == "vndklite" ]]; then
    echo 'PRODUCT_SYSTEM_DEFAULT_PROPERTIES += ro.maverick.gsi.variant=vndklite' >> device/phh/treble/base.mk || true
  else
    echo 'PRODUCT_SYSTEM_DEFAULT_PROPERTIES += ro.maverick.gsi.variant=regular' >> device/phh/treble/base.mk || true
  fi

  post_patch_fixes

  for t in "${TARGETS[@]}"; do
    local name="${t%%:*}"
    local tgt="${t##*:}"
    build_one "$name" "$tgt" "$variant"
  done
}

log "Starting builds (regular + vndklite). This will take a long time."
log "IMPORTANT: microG signature spoofing on LOS 18.1 is restricted/native (microG only) - no unsafe broad spoof patch applied."

run_pass regular
run_pass vndklite

log "Done. Images in: $OUTDIR"
ls -lh "$OUTDIR" | sed -n '1,200p'

cat <<'NOTE'

Flash notes (maverick / Fire HD 10 2019, MT8183, A-only, 2GB RAM):
- RECOMMENDED FIRST TEST: a64_bvN-vndklite (you reported Andy vndklite LOS 18.1 works).
- Backup data. Unlock/bootloader state as required. Battery > 50%.
- From fastboot: `fastboot flash system <image>.img` then `fastboot -w` (wipes data) then `fastboot reboot`.
  (Legacy A-only device; use TWRP if preferred.)
- Verify after boot: `adb shell getprop ro.config.low_ram` (true), `adb shell getprop ro.maverick.gsi.variant`.
- microG: install microG Services/Core + Companion; LOS 18.1 has restricted signature spoofing for microG.
- If bootloop: `adb logcat -b all -d > logcat.txt`, `adb logcat -b crash -d > crash.txt`, `adb shell dmesg > dmesg.txt`.

NOTE
