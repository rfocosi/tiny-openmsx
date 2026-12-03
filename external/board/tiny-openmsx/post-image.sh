#!/usr/bin/env bash
set -euo pipefail

BOARD_DIR="$(dirname "$0")"
GENIMAGE_CFG="${BOARD_DIR}/genimage.cfg"
GENIMAGE_TMP="${BUILD_DIR}/genimage.tmp"

# Stage config.txt and cmdline.txt into BINARIES_DIR/rpi-firmware/
install -m 0644 "${BOARD_DIR}/config.txt" "${BINARIES_DIR}/rpi-firmware/config.txt"
install -m 0644 "${BOARD_DIR}/cmdline.txt" "${BINARIES_DIR}/rpi-firmware/cmdline.txt"

# Stage MSXDATA FAT32 template directory
MSXDATA_DIR="${BINARIES_DIR}/msxdata"
rm -rf "${MSXDATA_DIR}"
mkdir -p \
    "${MSXDATA_DIR}/roms" \
    "${MSXDATA_DIR}/disks" \
    "${MSXDATA_DIR}/systemroms" \
    "${MSXDATA_DIR}/saves" \
    "${MSXDATA_DIR}/config/openmsx" \
    "${MSXDATA_DIR}/config/ssh"

cat > "${MSXDATA_DIR}/wifi.conf.example" <<'EOF'
# Rename this file to wifi.conf to enable background Wi-Fi + SSH/SFTP.
# Wi-Fi connects asynchronously after openMSX starts (zero boot delay).
SSID=YourNetworkName
PSK=YourWifiPassword
COUNTRY=US
EOF

cat > "${MSXDATA_DIR}/README.txt" <<'EOF'
Tiny-openMSX (Raspberry Pi Zero 2W) - MSXDATA Partition
=======================================================

- roms/       : Put MSX / MSX2 / MSX2+ cartridge ROMs (.rom) here
- disks/      : Put MSX floppy disk images (.dsk) here
- systemroms/ : Optional real MSX2+ BIOS ROMs (e.g. Panasonic FS-A1WSX)
                If absent, Tiny-openMSX boots C-BIOS MSX2+ automatically.
- saves/      : Savestates and SRAM saves
- config/     : openMSX settings, setup.conf / machine.conf overrides, and SSH host keys

Press F10 inside openMSX to open the on-screen menu (load ROMs/disks,
savestates, or Exit to cleanly power off the Raspberry Pi).
EOF

trap 'rm -rf "${GENIMAGE_TMP}"' EXIT
rm -rf "${GENIMAGE_TMP}"

genimage \
    --rootpath "${MSXDATA_DIR}" \
    --tmppath "${GENIMAGE_TMP}" \
    --inputpath "${BINARIES_DIR}" \
    --outputpath "${BINARIES_DIR}" \
    --config "${GENIMAGE_CFG}"
