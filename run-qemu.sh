#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
IMG_DIR="${ROOT_DIR}/output-qemu/images"
USER_DATA="${ROOT_DIR}/output-qemu/msxdata.vfat"

if [ ! -f "${IMG_DIR}/Image" ] || [ ! -f "${IMG_DIR}/rootfs.squashfs" ]; then
    echo "QEMU images not found. Build them first with:"
    echo "  ./build.sh build-qemu"
    exit 1
fi

if [ ! -f "${USER_DATA}" ] && [ -f "${IMG_DIR}/msxdata.vfat" ]; then
    cp "${IMG_DIR}/msxdata.vfat" "${USER_DATA}"
fi

GPU_ARGS=(-device virtio-gpu-gl-pci,xres=1280,yres=720 -display "${QEMU_DISPLAY:-sdl,gl=on}")
if [ "${1:-}" = "--soft" ]; then
    shift
    GPU_ARGS=(-device virtio-gpu-pci,xres=1280,yres=720 -display "${QEMU_DISPLAY:-sdl}")
elif [ "${1:-}" = "--headless" ]; then
    shift
    GPU_ARGS=(-device virtio-gpu-gl-pci,xres=1280,yres=720 -display egl-headless)
fi

AUDIO_DRV="${QEMU_AUDIO:-pa}"
if [ "${AUDIO_DRV}" = "none" ]; then
    AUDIO_ARGS=()
else
    AUDIO_ARGS=(-audiodev "${AUDIO_DRV},id=snd0" -device intel-hda -device hda-duplex,audiodev=snd0)
fi

exec qemu-system-aarch64 \
    -M virt \
    -cpu cortex-a53 \
    -smp 4 \
    -m 512M \
    -kernel "${IMG_DIR}/Image" \
    -append "root=/dev/vda rootfstype=squashfs ro rootwait console=ttyAMA0 quiet loglevel=3" \
    -drive "if=none,file=${IMG_DIR}/rootfs.squashfs,format=raw,readonly=on,id=root" \
    -device virtio-blk-pci,drive=root \
    -drive "if=none,file=${USER_DATA},format=raw,id=data" \
    -device virtio-blk-pci,drive=data \
    "${GPU_ARGS[@]}" \
    -device virtio-keyboard-pci \
    -device virtio-tablet-pci \
    "${AUDIO_ARGS[@]}" \
    -serial mon:stdio \
    "$@"
