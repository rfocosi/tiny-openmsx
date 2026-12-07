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
    "${MSXDATA_DIR}/config/openmsx" \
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

cat > "${MSXDATA_DIR}/README.txt" <<'EOF'
Tiny-openMSX (QEMU virt) - MSXDATA Partition
============================================

- roms/       : Put MSX / MSX2 / MSX2+ cartridge ROMs (.rom) here
- disks/      : Put MSX floppy disk images (.dsk) here
- systemroms/ : Optional real MSX2+ BIOS ROMs
                If absent, Tiny-openMSX boots C-BIOS MSX2+ automatically.
- saves/      : Savestates and SRAM saves
- config/     : openMSX settings, setup.conf / machine.conf overrides
- LICENSES/   : GPL-2.0, C-BIOS BSD-2-Clause, Dear ImGui, and Tiny-openMSX notices

Move the mouse to the top of the screen (or press Super/Win or Menu) inside
openMSX to open the on-screen menu bar; press F10 to toggle the command console.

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
