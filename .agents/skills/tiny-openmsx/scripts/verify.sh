#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
FAIL=0

echo "[verify] Checking bash scripts..."
for f in \
    "${ROOT_DIR}/build.sh" \
    "${ROOT_DIR}/run-qemu.sh" \
    "${ROOT_DIR}"/external/board/tiny-openmsx/post-*.sh
do
    [ -f "${f}" ] || continue
    if bash -n "${f}"; then
        echo "  OK  ${f#${ROOT_DIR}/}"
    else
        echo "  FAIL ${f#${ROOT_DIR}/}" >&2
        FAIL=1
    fi
done

echo "[verify] Checking POSIX sh scripts..."
for f in \
    "${ROOT_DIR}/external/board/tiny-openmsx/rootfs_overlay/etc/init.d/rcS" \
    "${ROOT_DIR}/external/board/tiny-openmsx/rootfs_overlay/usr/bin/tiny-openmsx-launch" \
    "${ROOT_DIR}"/external/board/tiny-openmsx/rootfs_overlay/usr/libexec/*.sh
do
    [ -f "${f}" ] || continue
    if sh -n "${f}"; then
        echo "  OK  ${f#${ROOT_DIR}/}"
    else
        echo "  FAIL ${f#${ROOT_DIR}/}" >&2
        FAIL=1
    fi
done

echo "[verify] Checking GitHub Actions workflows..."
for f in "${ROOT_DIR}"/.github/workflows/*.yml "${ROOT_DIR}"/.github/workflows/*.yaml; do
    [ -f "${f}" ] || continue
    if python3 -c "import sys, yaml; yaml.safe_load(open(sys.argv[1]))" "${f}"; then
        echo "  OK  ${f#${ROOT_DIR}/}"
    else
        echo "  FAIL ${f#${ROOT_DIR}/}" >&2
        FAIL=1
    fi
done

echo "[verify] Checking openMSX patches..."
PATCH_COUNT=0
for f in "${ROOT_DIR}"/external/package/openmsx/*.patch; do
    [ -f "${f}" ] || continue
    PATCH_COUNT=$((PATCH_COUNT + 1))
    if [ -s "${f}" ] && grep -q '^--- ' "${f}" && grep -q '^+++ ' "${f}" && grep -q '^@@ ' "${f}"; then
        echo "  OK  ${f#${ROOT_DIR}/}"
    else
        echo "  FAIL ${f#${ROOT_DIR}/} (missing unified diff headers)" >&2
        FAIL=1
    fi
done
echo "[verify] Checked ${PATCH_COUNT} openMSX patch(es)."

if [ "${FAIL}" -ne 0 ]; then
    echo "[verify] FAILED" >&2
    exit 1
fi

echo "[verify] ALL CHECKS PASSED"
