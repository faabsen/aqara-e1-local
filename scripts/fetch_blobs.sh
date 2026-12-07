#!/bin/sh
# fetch_blobs.sh — download the two Aqara binaries this project needs and verify them by MD5.
# No Aqara firmware is committed to this repo; both come from public sources, pinned by checksum.
#
#   firmware  : the stock 4.5.20_0020 OTA (contains the rootfs.bin you build the mod from).
#               Source: absent42/Aqara-Firmware-Archive on GitHub (community archive, anonymous).
#   ai model  : the "algorithm 3.6.0" package that restores offline auto-tracking (/res/encModels).
#               Source: Aqara public CDN (the URL the camera itself logs during an AI OTA).
#
# Usage:  ./scripts/fetch_blobs.sh [dest_dir]      # default dest: ./blobs  (gitignored)
set -eu

DEST="${1:-blobs}"
mkdir -p "$DEST"

FW_URL="https://raw.githubusercontent.com/absent42/Aqara-Firmware-Archive/main/Camera%20E1/lumi.camera.acn006/4.5.20_0020/20260425103630_lumi.camera.acn006_AIOT_V4.5.20_0020_20260420_e1e088.bin"
FW_OUT="$DEST/firmware_4.5.20_0020.bin"
FW_MD5="a22216a432d80e2b0b5b89872be1e088"

MODEL_URL="https://cdn.aqara.com/cdn/opencloud-product/mainland/product-firmware/prd/lumi.camera.acn006/20260425103055_lumi.camera.acn006_model_3.6.0.bin"
MODEL_OUT="$DEST/model_3.6.0.bin"
MODEL_MD5="64d553fd06fc794feb6d7b151efb9b84"

md5_of() {
  if command -v md5sum >/dev/null 2>&1; then md5sum "$1" | cut -d' ' -f1
  else md5 -q "$1"; fi
}

fetch() {
  url="$1"; out="$2"; want="$3"
  if [ -f "$out" ] && [ "$(md5_of "$out")" = "$want" ]; then
    echo "ok (cached):   $out"; return 0
  fi
  echo "downloading:   $out"
  curl -fSL --retry 3 -o "$out" "$url"
  got="$(md5_of "$out")"
  [ "$got" = "$want" ] || { echo "MD5 MISMATCH $out: got $got, want $want" >&2; exit 1; }
  echo "ok (verified): $out"
}

fetch "$FW_URL"    "$FW_OUT"    "$FW_MD5"
fetch "$MODEL_URL" "$MODEL_OUT" "$MODEL_MD5"

echo
echo "Both files are in $DEST/ (gitignored)."
echo "  firmware_4.5.20_0020.bin -> extract rootfs.bin, then rootfs-mod/build_mod_rootfs.sh"
echo "  model_3.6.0.bin          -> wget to /tmp/lumi_fw_ai.bin on the camera, run ai_upgrade.sh"
