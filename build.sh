#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
IMAGE_NAME="tiny-openmsx-builder"
HOST_UID="$(id -u)"
HOST_GID="$(id -g)"

mkdir -p "${ROOT_DIR}/dl" "${ROOT_DIR}/output" "${ROOT_DIR}/output-qemu"

echo "[tiny-openmsx] Building Docker image (${IMAGE_NAME})..."
docker build \
    --build-arg UID="${HOST_UID}" \
    --build-arg GID="${HOST_GID}" \
    -t "${IMAGE_NAME}" \
    "${ROOT_DIR}"

run_in_container() {
    local tty_flags=""
    if [ -t 0 ] && [ -t 1 ]; then
        tty_flags="-it"
    fi
    docker run --rm ${tty_flags} \
        -v "${ROOT_DIR}/external:/work/external" \
        -v "${ROOT_DIR}/dl:/work/dl" \
        -v "${ROOT_DIR}/output:/work/output" \
        -v "${ROOT_DIR}/output-qemu:/work/output-qemu" \
        -e BR2_DL_DIR=/work/dl \
        "${IMAGE_NAME}" \
        "$@"
}

CMD="${1:-build}"
shift || true

case "${CMD}" in
    build)
        echo "[tiny-openmsx] Configuring tiny_openmsx_rpi02w_defconfig..."
        run_in_container make -C /opt/buildroot O=/work/output BR2_EXTERNAL=/work/external tiny_openmsx_rpi02w_defconfig
        echo "[tiny-openmsx] Building image with $(nproc) jobs..."
        run_in_container make -C /opt/buildroot O=/work/output -j"$(nproc)" "$@"
        echo "[tiny-openmsx] Build complete: ${ROOT_DIR}/output/images/sdcard.img"
        ;;
    build-qemu)
        echo "[tiny-openmsx] Configuring tiny_openmsx_qemu_defconfig..."
        run_in_container make -C /opt/buildroot O=/work/output-qemu BR2_EXTERNAL=/work/external tiny_openmsx_qemu_defconfig
        echo "[tiny-openmsx] Building QEMU image with $(nproc) jobs..."
        run_in_container make -C /opt/buildroot O=/work/output-qemu -j"$(nproc)" "$@"
        echo "[tiny-openmsx] QEMU build complete: ${ROOT_DIR}/output-qemu/images/"
        ;;
    menuconfig)
        run_in_container make -C /opt/buildroot O=/work/output BR2_EXTERNAL=/work/external menuconfig
        ;;
    linux-menuconfig)
        run_in_container make -C /opt/buildroot O=/work/output BR2_EXTERNAL=/work/external linux-menuconfig
        ;;
    clean-openmsx)
        run_in_container make -C /opt/buildroot O=/work/output BR2_EXTERNAL=/work/external openmsx-dirclean
        ;;
    make)
        run_in_container make -C /opt/buildroot O=/work/output BR2_EXTERNAL=/work/external "$@"
        ;;
    make-qemu)
        run_in_container make -C /opt/buildroot O=/work/output-qemu BR2_EXTERNAL=/work/external "$@"
        ;;
    shell)
        run_in_container /bin/bash
        ;;
    *)
        echo "Usage: $0 [build|menuconfig|linux-menuconfig|clean-openmsx|make <target>|shell]"
        exit 1
        ;;
esac
