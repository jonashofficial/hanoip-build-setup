#!/usr/bin/env bash
set -euo pipefail

TARGET_ARG=""
REMOTE_DEST="${RCLONE_DEST:-gdrive:Lunaris}"
INCLUDE_IMAGES=0
DEVICE="${DEVICE:-hanoip}"

for arg in "$@"; do
  case "$arg" in
    --images) INCLUDE_IMAGES=1 ;;
    --help|-h)
      echo "Usage: $0 [ROM_DIR_OR_ZIP] [REMOTE_DEST] [--images]"
      echo "  ROM_DIR_OR_ZIP  Path to ROM root or specific .zip (default: \$PWD or /root/rom)"
      echo "  REMOTE_DEST     rclone destination (default: \$RCLONE_DEST or gdrive:Lunaris)"
      echo "  --images        Also upload boot.img, dtbo.img, and vendor_boot.img"
      exit 0
      ;;
    -*)
      echo "ERROR: Unknown option: $arg" >&2
      exit 1
      ;;
    *)
      if [[ -z "$TARGET_ARG" ]]; then
        TARGET_ARG="$arg"
      else
        REMOTE_DEST="$arg"
      fi
      ;;
  esac
done

if ! command -v rclone >/dev/null 2>&1; then
  echo "ERROR: rclone is not installed." >&2
  exit 1
fi
if [[ ! -f "${HOME}/.config/rclone/rclone.conf" ]]; then
  echo "ERROR: Missing ${HOME}/.config/rclone/rclone.conf." >&2
  exit 1
fi

if [[ -z "$TARGET_ARG" ]]; then
  if [[ -d "$PWD/out/target/product/$DEVICE" ]]; then
    TARGET_ARG="$PWD"
  elif [[ -d "/root/rom/out/target/product/$DEVICE" ]]; then
    TARGET_ARG="/root/rom"
  else
    TARGET_ARG="$PWD"
  fi
fi

FILES=()
OUT_DIR=""
if [[ -f "$TARGET_ARG" ]]; then
  ZIP_FILE="$TARGET_ARG"
  OUT_DIR="$(dirname "$ZIP_FILE")"
else
  OUT_DIR="$TARGET_ARG/out/target/product/$DEVICE"
  if [[ ! -d "$OUT_DIR" ]]; then
    echo "ERROR: Output directory not found: $OUT_DIR" >&2
    exit 1
  fi
  ZIP_FILE="$(find "$OUT_DIR" -maxdepth 1 -type f \( -name "Lunaris-*.zip" -o -name "lineage-*.zip" \) ! -name "*-ota-*" ! -name "*-img-*" -printf "%T@ %p\n" | sort -nr | head -n 1 | cut -d" " -f2-)"
  if [[ -z "${ZIP_FILE:-}" ]]; then
    echo "ERROR: No built ROM .zip found in $OUT_DIR" >&2
    exit 1
  fi
fi

FILES+=("$ZIP_FILE")
if [[ -f "${ZIP_FILE}.sha256sum" ]]; then
  FILES+=("${ZIP_FILE}.sha256sum")
fi
if [[ -f "$OUT_DIR/${DEVICE}.json" ]]; then
  FILES+=("$OUT_DIR/${DEVICE}.json")
fi
if [[ "$INCLUDE_IMAGES" -eq 1 ]]; then
  for img in boot.img dtbo.img vendor_boot.img; do
    if [[ -f "$OUT_DIR/$img" ]]; then
      FILES+=("$OUT_DIR/$img")
    fi
  done
fi

echo "==> Destination: $REMOTE_DEST"
for f in "${FILES[@]}"; do
  echo "==> Uploading $(basename "$f") ($(du -h "$f" | cut -f1))..."
  rclone copy "$f" "$REMOTE_DEST" --progress --drive-chunk-size 64M
done

echo "==> Upload finished. Files in $REMOTE_DEST:"
rclone ls "$REMOTE_DEST" | tail -n 10
