#!/usr/bin/env bash
set -euo pipefail

BOARD_DIR="$(dirname "$0")"
GENIMAGE_CFG="${BOARD_DIR}/genimage-qemu.cfg"
GENIMAGE_TMP="${BUILD_DIR}/genimage.tmp"

MSXDATA_DIR="${BINARIES_DIR}/msxdata"
rm -rf "${MSXDATA_DIR}"
mkdir -p \
    "${MSXDATA_DIR}/roms" \
    "${MSXDATA_DIR}/disks" \
    "${MSXDATA_DIR}/systemroms" \
    "${MSXDATA_DIR}/saves" \
    "${MSXDATA_DIR}/config/openmsx"

cat > "${MSXDATA_DIR}/README.txt" <<'EOF'
Tiny-openMSX (QEMU virt) - MSXDATA Partition
============================================

- roms/       : Put MSX / MSX2 / MSX2+ cartridge ROMs (.rom) here
- disks/      : Put MSX floppy disk images (.dsk) here
- systemroms/ : Optional real MSX2+ BIOS ROMs
                If absent, Tiny-openMSX boots C-BIOS MSX2+ automatically.
- saves/      : Savestates and SRAM saves
- config/     : openMSX settings, setup.conf / machine.conf overrides
EOF

trap 'rm -rf "${GENIMAGE_TMP}"' EXIT
rm -rf "${GENIMAGE_TMP}"

genimage \
    --rootpath "${MSXDATA_DIR}" \
    --tmppath "${GENIMAGE_TMP}" \
    --inputpath "${BINARIES_DIR}" \
    --outputpath "${BINARIES_DIR}" \
    --config "${GENIMAGE_CFG}"
