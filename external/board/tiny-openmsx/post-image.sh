#!/usr/bin/env bash
set -euo pipefail

BOARD_DIR="$(dirname "$0")"
GENIMAGE_CFG="${BOARD_DIR}/genimage.cfg"
GENIMAGE_TMP="${BUILD_DIR}/genimage.tmp"

# Stage config.txt, cmdline.txt, and Pi 4 firmware into BINARIES_DIR/rpi-firmware/
install -m 0644 "${BOARD_DIR}/config.txt" "${BINARIES_DIR}/rpi-firmware/config.txt"
install -m 0644 "${BOARD_DIR}/cmdline.txt" "${BINARIES_DIR}/rpi-firmware/cmdline.txt"

RPI_FW_BOOT_DIR="$(ls -d "${BUILD_DIR}"/rpi-firmware-*/boot 2>/dev/null | head -n 1)"
if [ -z "${RPI_FW_BOOT_DIR}" ] || [ ! -f "${RPI_FW_BOOT_DIR}/start4.elf" ] || [ ! -f "${RPI_FW_BOOT_DIR}/fixup4.dat" ]; then
    echo "Error: start4.elf / fixup4.dat not found in ${BUILD_DIR}/rpi-firmware-*/boot/" >&2
    exit 1
fi
install -m 0644 "${RPI_FW_BOOT_DIR}/start4.elf" "${BINARIES_DIR}/rpi-firmware/start4.elf"
install -m 0644 "${RPI_FW_BOOT_DIR}/fixup4.dat" "${BINARIES_DIR}/rpi-firmware/fixup4.dat"

# Stage MSXDATA FAT32 template directory
MSXDATA_DIR="${BINARIES_DIR}/msxdata"
rm -rf "${MSXDATA_DIR}"
mkdir -p \
    "${MSXDATA_DIR}/roms" \
    "${MSXDATA_DIR}/disks" \
    "${MSXDATA_DIR}/systemroms" \
    "${MSXDATA_DIR}/saves" \
    "${MSXDATA_DIR}/config/openmsx" \
    "${MSXDATA_DIR}/config/ssh" \
    "${MSXDATA_DIR}/LICENSES"

# Stage open-source license texts and attribution notices on MSXDATA
[ -f "${TARGET_DIR}/usr/share/licenses/openmsx/GPL.txt" ] && \
    install -m 0644 "${TARGET_DIR}/usr/share/licenses/openmsx/GPL.txt" "${MSXDATA_DIR}/LICENSES/GPL-2.0.txt"
[ -f "${TARGET_DIR}/usr/share/licenses/openmsx/authors.txt" ] && \
    install -m 0644 "${TARGET_DIR}/usr/share/licenses/openmsx/authors.txt" "${MSXDATA_DIR}/LICENSES/openMSX-authors.txt"
[ -f "${TARGET_DIR}/usr/share/licenses/openmsx/cbios.txt" ] && \
    install -m 0644 "${TARGET_DIR}/usr/share/licenses/openmsx/cbios.txt" "${MSXDATA_DIR}/LICENSES/C-BIOS-LICENSE.txt"
[ -f "${TARGET_DIR}/usr/share/licenses/openmsx/imgui-LICENSE.txt" ] && \
    install -m 0644 "${TARGET_DIR}/usr/share/licenses/openmsx/imgui-LICENSE.txt" "${MSXDATA_DIR}/LICENSES/imgui-LICENSE.txt"
[ -f "${TARGET_DIR}/usr/share/licenses/openmsx/ImGuiFileDialog-LICENSE.txt" ] && \
    install -m 0644 "${TARGET_DIR}/usr/share/licenses/openmsx/ImGuiFileDialog-LICENSE.txt" "${MSXDATA_DIR}/LICENSES/ImGuiFileDialog-LICENSE.txt"
[ -f "${TARGET_DIR}/usr/share/licenses/tiny-openmsx/NOTICE" ] && \
    install -m 0644 "${TARGET_DIR}/usr/share/licenses/tiny-openmsx/NOTICE" "${MSXDATA_DIR}/LICENSES/NOTICE.txt"

cat > "${MSXDATA_DIR}/wifi.conf.example" <<'EOF'
# Rename this file to wifi.conf to enable background Wi-Fi + SSH/SFTP.
# Wi-Fi connects asynchronously after openMSX starts (zero boot delay).
SSID=YourNetworkName
PSK=YourWifiPassword
COUNTRY=US
EOF

cat > "${MSXDATA_DIR}/README.txt" <<'EOF'
Tiny-openMSX (Raspberry Pi 64-bit) - MSXDATA Partition
=====================================================

- roms/       : Put MSX / MSX2 / MSX2+ cartridge ROMs (.rom) here
- disks/      : Put MSX floppy disk images (.dsk) here
- systemroms/ : Optional real MSX2+ BIOS ROMs
                If absent, Tiny-openMSX boots C-BIOS MSX2+ automatically.
- saves/      : Savestates and SRAM saves
- config/     : openMSX settings, setup.conf / machine.conf overrides, and SSH host keys
- LICENSES/   : GPL-2.0, C-BIOS BSD-2-Clause, Dear ImGui, and Tiny-openMSX notices

Move the mouse to the top of the screen (or press Super/Win or Menu) inside
openMSX to open the on-screen menu bar (load ROMs/disks, savestates, network
settings, or Exit to cleanly power off). Press F10 to toggle the command console.

License & Attribution
---------------------
Tiny-openMSX is an unofficial, independent distribution and is not affiliated
with or endorsed by the openMSX Team. Built with openMSX (https://openmsx.org,
GPL-2.0-only) and C-BIOS (http://cbios.sourceforge.net/, BSD-2-Clause).
Complete source code and Buildroot legal-info are available at:
  https://github.com/rfocosi/tiny-openmsx
EOF

trap 'rm -rf "${GENIMAGE_TMP}"' EXIT
rm -rf "${GENIMAGE_TMP}"

genimage \
    --rootpath "${MSXDATA_DIR}" \
    --tmppath "${GENIMAGE_TMP}" \
    --inputpath "${BINARIES_DIR}" \
    --outputpath "${BINARIES_DIR}" \
    --config "${GENIMAGE_CFG}"
