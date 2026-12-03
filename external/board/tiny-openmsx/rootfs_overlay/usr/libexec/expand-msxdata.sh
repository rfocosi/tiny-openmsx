#!/bin/sh
# First-boot automatic expansion of the MSXDATA (partition 3) FAT32 partition.
# Expands partition 3 to fill the SD card (up to the 2 TB MBR/FAT32 limit).

[ -b /dev/mmcblk0p3 ] || exit 0
[ -r /sys/block/mmcblk0/size ] || exit 0
[ -r /sys/block/mmcblk0/mmcblk0p3/start ] || exit 0
[ -r /sys/block/mmcblk0/mmcblk0p3/size ] || exit 0

DISK_SECTORS="$(cat /sys/block/mmcblk0/size 2>/dev/null || echo 0)"
P3_START="$(cat /sys/block/mmcblk0/mmcblk0p3/start 2>/dev/null || echo 0)"
P3_SIZE="$(cat /sys/block/mmcblk0/mmcblk0p3/size 2>/dev/null || echo 0)"

[ "${DISK_SECTORS}" -gt 0 ] 2>/dev/null || exit 0
[ "${P3_START}" -gt 0 ] 2>/dev/null || exit 0
[ "${P3_SIZE}" -gt 0 ] 2>/dev/null || exit 0

# Cap end sector at 32-bit MBR limit (4294967294 => ~2 TB with 512B sectors)
TARGET_END=$((DISK_SECTORS - 1))
if [ "${TARGET_END}" -gt 4294967294 ]; then
    TARGET_END=4294967294
fi

TARGET_SECTORS=$((TARGET_END - P3_START + 1))
GROW_SECTORS=$((TARGET_SECTORS - P3_SIZE))

# Skip if <= 16 MB (32768 sectors) unallocated
if [ "${GROW_SECTORS}" -le 32768 ]; then
    exit 0
fi

OLD_MNT="/tmp/msxdata-old"
NEW_MNT="/tmp/msxdata-new"
BAK_DIR="/tmp/msxdata-backup"

mkdir -p "${OLD_MNT}"
if ! mount -t vfat -o ro /dev/mmcblk0p3 "${OLD_MNT}" 2>/dev/null; then
    rmdir "${OLD_MNT}" 2>/dev/null || true
    exit 0
fi

# Safety check: only back up & reformat if existing data fits comfortably in RAM
USED_KB="$(du -sk "${OLD_MNT}" 2>/dev/null | awk '{print $1}')"
MEM_AVAIL_KB="$(awk '/^MemAvailable:/ {print $2}' /proc/meminfo 2>/dev/null)"
[ -n "${USED_KB}" ] || USED_KB=0
[ -n "${MEM_AVAIL_KB}" ] || MEM_AVAIL_KB=0

if [ "${MEM_AVAIL_KB}" -eq 0 ] || [ "${USED_KB}" -ge $((MEM_AVAIL_KB / 2)) ]; then
    umount "${OLD_MNT}" 2>/dev/null || true
    rmdir "${OLD_MNT}" 2>/dev/null || true
    exit 0
fi

# Show high-visibility warning banner on HDMI console (tty1)
killall fbv 2>/dev/null || true
chvt 1 2>/dev/null || true
if [ -w /dev/tty1 ]; then
    printf '\033[2J\033[H\n\n' > /dev/tty1
    printf '  ============================================================\n' > /dev/tty1
    printf '   Tiny-openMSX - First Boot Setup\n' > /dev/tty1
    printf '  ============================================================\n\n' > /dev/tty1
    printf '   Expanding MSXDATA partition to fill the SD card...\n\n' > /dev/tty1
    printf '   Please wait and DO NOT power off the Raspberry Pi!\n\n' > /dev/tty1
fi

rm -rf "${BAK_DIR}"
mkdir -p "${BAK_DIR}"
if ! cp -a "${OLD_MNT}/." "${BAK_DIR}/" 2>/tmp/expand-msxdata.log; then
    umount "${OLD_MNT}" 2>/dev/null || true
    rm -rf "${BAK_DIR}" "${OLD_MNT}"
    exit 0
fi
umount "${OLD_MNT}" 2>/dev/null || true
rmdir "${OLD_MNT}" 2>/dev/null || true

if ! printf '%s,%s,0c\n' "${P3_START}" "${TARGET_SECTORS}" | sfdisk -N 3 --no-reread --force /dev/mmcblk0 >>/tmp/expand-msxdata.log 2>&1; then
    rm -rf "${BAK_DIR}"
    exit 0
fi

if ! resizepart /dev/mmcblk0 3 "${TARGET_SECTORS}" >>/tmp/expand-msxdata.log 2>&1; then
    rm -rf "${BAK_DIR}"
    exit 0
fi

if ! mkfs.vfat -F 32 -n MSXDATA /dev/mmcblk0p3 >>/tmp/expand-msxdata.log 2>&1; then
    rm -rf "${BAK_DIR}"
    exit 0
fi

mkdir -p "${NEW_MNT}"
if mount -t vfat -o rw,noatime,flush,utf8,shortname=mixed /dev/mmcblk0p3 "${NEW_MNT}" >>/tmp/expand-msxdata.log 2>&1; then
    cp -a "${BAK_DIR}/." "${NEW_MNT}/" >>/tmp/expand-msxdata.log 2>&1 || true
    sync
    umount "${NEW_MNT}" 2>/dev/null || true
fi
rm -rf "${BAK_DIR}" "${NEW_MNT}"

if [ -w /dev/tty1 ]; then
    printf '   MSXDATA expansion complete! Starting Tiny-openMSX...\n' > /dev/tty1
fi
