#!/usr/bin/env bash
# merge a PlatformIO build into one image flashable at 0x0: bootloader, partitions, boot_app0 (otadata), app
set -euo pipefail
env="$1"; out="$2"
b="firmware/.pio/build/$env"
esptool="$(ls ~/.platformio/packages/tool-esptoolpy/esptool.py 2>/dev/null || true)"
bootapp="$(find ~/.platformio/packages -name boot_app0.bin | head -1)"
args=(--chip esp32s3 merge_bin -o "$out" 0x0 "$b/bootloader.bin" 0x8000 "$b/partitions.bin" 0xe000 "$bootapp" 0x10000 "$b/firmware.bin")
if [ -n "$esptool" ]; then python "$esptool" "${args[@]}"; else python -m esptool "${args[@]}"; fi
