#!/bin/sh
# udev/mdev hotplug handler for USB flash drives
ACT="${1:-${ACTION:-add}}"
NAME="${2:-${MDEV:-}}"
[ -n "${NAME}" ] || exit 0

DEV="/dev/${NAME}"
MNT="/media/usb/${NAME}"

case "${ACT}" in
    add)
        mkdir -p "${MNT}"
        mount -o rw,utf8,shortname=mixed,uid=1000,gid=1000,umask=0022 "${DEV}" "${MNT}" 2>/dev/null || \
        mount -o ro "${DEV}" "${MNT}" 2>/dev/null || rmdir "${MNT}" 2>/dev/null || true
        ;;
    remove)
        umount -l "${MNT}" 2>/dev/null || true
        rmdir "${MNT}" 2>/dev/null || true
        ;;
esac
