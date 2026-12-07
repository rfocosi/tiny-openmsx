#!/usr/bin/env bash
set -euo pipefail

TARGET_DIR="$1"
BOARD_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Ensure mount points exist on read-only rootfs
mkdir -p "${TARGET_DIR}/tiny-openmsx" "${TARGET_DIR}/media/usb" "${TARGET_DIR}/usr/share/tiny-openmsx"

# Ensure minimal boot splash
install -m 0644 "${BOARD_DIR}/splash.png" "${TARGET_DIR}/usr/share/tiny-openmsx/splash.png"

# Install Tiny-openMSX GPL-2.0 license alongside NOTICE
if [ -f "${TARGET_DIR}/usr/share/licenses/openmsx/GPL.txt" ]; then
    install -D -m 0644 "${TARGET_DIR}/usr/share/licenses/openmsx/GPL.txt" \
        "${TARGET_DIR}/usr/share/licenses/tiny-openmsx/LICENSE"
fi

# Make /etc/asound.conf writable at runtime (via /tmp/asound.conf) for dual-HDMI routing
if [ -f "${TARGET_DIR}/etc/asound.conf" ] && [ ! -L "${TARGET_DIR}/etc/asound.conf" ]; then
    cp -a "${TARGET_DIR}/etc/asound.conf" "${TARGET_DIR}/etc/asound.conf.default"
    ln -sf /tmp/asound.conf "${TARGET_DIR}/etc/asound.conf"
fi

# Remove slow/blocking SysV init scripts; Tiny-openMSX uses /etc/init.d/rcS directly
rm -f \
    "${TARGET_DIR}/etc/init.d/S01syslogd" \
    "${TARGET_DIR}/etc/init.d/S02klogd" \
    "${TARGET_DIR}/etc/init.d/S02sysctl" \
    "${TARGET_DIR}/etc/init.d/S10udev" \
    "${TARGET_DIR}/etc/init.d/S20urandom" \
    "${TARGET_DIR}/etc/init.d/S40network" \
    "${TARGET_DIR}/etc/init.d/S50sshd" \
    "${TARGET_DIR}"/etc/init.d/S*ksmbd*

# Ensure executable permissions on our scripts
chmod +x "${TARGET_DIR}/etc/init.d/rcS" \
         "${TARGET_DIR}/usr/bin/tiny-openmsx-launch" \
         "${TARGET_DIR}/usr/libexec/expand-msxdata.sh" \
         "${TARGET_DIR}/usr/libexec/tiny-openmsx-net.sh" \
         "${TARGET_DIR}/usr/libexec/usb-automount.sh" \
         "${TARGET_DIR}/usr/libexec/usb-audio-init.sh"
