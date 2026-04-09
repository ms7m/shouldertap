#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APKM="$SCRIPT_DIR/sonyAndroidApp/apk/sony.apkm"
OUT_DIR="$SCRIPT_DIR/sonyAndroidApp/decompiled"
WORK_DIR="$(mktemp -d)"

cleanup() { rm -rf "$WORK_DIR"; }
trap cleanup EXIT

echo "Extracting .apkm..."
unzip -q "$APKM" -d "$WORK_DIR"

# Find the base APK (base.apk or the largest .apk if no base.apk)
BASE_APK="$WORK_DIR/base.apk"
if [ ! -f "$BASE_APK" ]; then
  BASE_APK=$(find "$WORK_DIR" -name "*.apk" | xargs ls -S | head -1)
fi

echo "Base APK: $BASE_APK"
echo "Decompiling with apktool into $OUT_DIR..."

apktool d -f -o "$OUT_DIR" "$BASE_APK"

echo "Done. Output: $OUT_DIR"
