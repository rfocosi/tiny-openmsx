#!/usr/bin/env bash
set -euo pipefail

TARGET_DIR="$1"

# Make /etc/shadow writable at runtime (via /tmp/shadow) on read-only SquashFS.
# Runs in post-fakeroot (after Buildroot's mkusers has populated etc/shadow).
if [ -f "${TARGET_DIR}/etc/shadow" ] && [ ! -L "${TARGET_DIR}/etc/shadow" ]; then
    cp -a "${TARGET_DIR}/etc/shadow" "${TARGET_DIR}/etc/shadow.default"
    chmod 600 "${TARGET_DIR}/etc/shadow.default"
    ln -sf /tmp/shadow "${TARGET_DIR}/etc/shadow"
fi
