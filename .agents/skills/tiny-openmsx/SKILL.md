---
name: tiny-openmsx
description: >-
  Development, patching, build, and release runbook for the tiny-openmsx project
  (universal 64-bit Raspberry Pi Buildroot Linux OS + openMSX 22.0 + QEMU test target).
  Use this skill whenever modifying tiny-openmsx Buildroot configs, openMSX patches,
  board/rootfs scripts, boot firmware/DTBs, splash.png, or GitHub Actions release workflows.
---

# Tiny-openMSX Development Runbook

Use this skill for all development and maintenance tasks in `tiny-openmsx`. For the full file map, patch inventory (`0001`–`0017`), partition layout, and known pitfalls, see [references/architecture.md](./references/architecture.md).

## 1. Buildroot & Docker Build Workflow

Buildroot lives at `/opt/buildroot` inside the `tiny-openmsx-builder` Docker image. **Never run `make -C output` directly on the host** — always invoke `./build.sh`:

- **Universal RPi 64-bit image (`output/images/sdcard.img`):**
  ```bash
  ./build.sh build
  ```
- **QEMU test image (`output-qemu/images/`):**
  ```bash
  ./build.sh build-qemu
  ```
- **Targeted Buildroot make commands:**
  - RPi: `./build.sh make <target>`
  - QEMU: `./build.sh make-qemu <target>`

### Incremental Rebuild Rules

| What changed | Command |
| :--- | :--- |
| Rootfs overlay, `config.txt`, `cmdline.txt`, `splash.png`, `post-*.sh`, `genimage.cfg` | `./build.sh build` (or `./build.sh build-qemu`) |
| `external/package/openmsx/*.patch` (C++ code) | `./build.sh make openmsx-dirclean && ./build.sh build` (or `make-qemu` + `build-qemu`) |
| `external/package/openmsx/*.patch` (XML/data-only, fast path) | Apply patch to `output/build/openmsx-RELEASE_22_0`, then `./build.sh make openmsx-reinstall && ./build.sh build` |
| Kernel DTBs (`BR2_LINUX_KERNEL_INTREE_DTS_NAME`) | `./build.sh make tiny_openmsx_rpi64_defconfig && ./build.sh make linux-rebuild && ./build.sh build` |
| Package Kconfig options (e.g. `mesa3d`, `util-linux`, `wpa_supplicant`) | `./build.sh make <pkg>-dirclean && ./build.sh build` |
| Removed packages in defconfig | Remove stale files from `output/target/` or run `./build.sh make clean` |

## 2. Authoring & Updating openMSX Patches

Patches live in `external/package/openmsx/00XX-<slug>.patch` and are applied by Buildroot in lexicographical order with strict zero-fuzz matching.

1. **Always generate patches with `diff -ruN`** — never hand-count unified diff hunk headers:
   - Copy the target file(s) from `output/build/openmsx-RELEASE_22_0/` (or `output-qemu/build/openmsx-RELEASE_22_0/`) into `/tmp/openmsx-diff/a/` and `/tmp/openmsx-diff/b/`.
   - When updating an existing patch, reverse-apply it on `a/` first (`patch -R -p1 -d /tmp/openmsx-diff/a < ...`).
   - Edit `b/`, generate the patch:
     ```bash
     (cd /tmp/openmsx-diff && diff -ruN a b > external/package/openmsx/00XX-name.patch || true)
     ```
2. **Verify zero-fuzz application** before building:
   ```bash
   patch --fuzz=0 --dry-run -p1 -d /tmp/openmsx-diff/a < external/package/openmsx/00XX-name.patch
   ```
3. **Test in QEMU first** before rebuilding the RPi image:
   ```bash
   ./build.sh make-qemu openmsx-dirclean && ./build.sh build-qemu
   ./run-qemu.sh
   # With virtual eth0 NIC to test Ethernet auto-DHCP and Settings -> Network -> Ethernet:
   ./run-qemu.sh -netdev user,id=net0 -device virtio-net-pci,netdev=net0
   ```

## 3. Boot Config, RootFS Overlay & Runtime Scripts

- **Boot & firmware (`external/board/tiny-openmsx/`):**
  - `config.txt` uses `[pi02]`, `[pi2]`, `[pi3]`, `[pi4]`, `[pi5]` conditional sections; do not hardcode `start_file`/`fixup_file`.
  - `post-image.sh` stages `start4.elf` and `fixup4.dat` alongside `start.elf`/`fixup.dat` so one `boot.vfat` (`96M`) boots Pi Zero 2 W, Pi 3, Pi 4/400/CM4, and Pi 5/500/CM5.
  - `cmdline.txt` sets `video=HDMI-A-1:1280x720@60 video=HDMI-A-2:1280x720@60`.
- **Runtime scripts (`external/board/tiny-openmsx/rootfs_overlay/`):**
  - `etc/init.d/rcS`: loads `vc4` + `v3d`, waits for `/dev/dri/card*`, runs `expand-msxdata.sh`, dynamically writes `/tmp/asound.conf` for the connected HDMI port, starts `tiny-openmsx-net.sh --daemon`, and launches `openmsx` as user `tiny`.
  - `usr/libexec/expand-msxdata.sh`: expands `/dev/mmcblk0p3` on first boot (capped at 2 TB MBR/FAT32) using `sfdisk` + `resizepart` + `mkfs.vfat`, with an on-screen `/dev/tty1` warning banner and RAM-fit safety check.
  - `usr/libexec/tiny-openmsx-net.sh`: background `eth0_watcher()` auto-DHCP + Wi-Fi (`wpa_supplicant`/`iw`) + OpenSSH + `ksmbd`/`wsdd2`.
  - Any new script in `rootfs_overlay/` must be added to the `chmod +x` list in `external/board/tiny-openmsx/post-build.sh`.

## 4. Generating `splash.png`

`external/board/tiny-openmsx/splash.png` is a `1280×720` 8-bit RGB PNG rendered with Python `PIL` using the authentic 8×8 MSX BIOS bitmap font extracted from `output/target/usr/share/openmsx/systemroms/cbios_main_msx2+.rom` (via `CGTABL = rom[4] | (rom[5] << 8)`) over V9938 Color 4 blue `#2424FF` (`(36, 36, 255)`), with integer nearest-neighbor scaling (no anti-aliasing).

## 5. Release CI (`.github/workflows/release.yml`)

- Triggered on `v*` tag pushes and `workflow_dispatch`.
- Outputs `tiny-openmsx.img.zip`, `tiny-openmsx.img.xz`, and `SHA256SUMS.txt`.
- **Repository uses Git SHA-256 object format:** always keep `actions/checkout@v7` (or `>= v6.0.3`); older `@v4`/`@v5` fail with `couldn't find remote ref`.

## 6. Verification

After any edit to scripts, patches, or workflows, run:
```bash
./.agents/skills/tiny-openmsx/scripts/verify.sh
```
For image rebuilds, verify the output artifacts exist and have updated timestamps:
- RPi: `ls -lh output/images/sdcard.img`, `ls output/images/bcm*.dtb | wc -l` (`18`), and `output/images/rpi-firmware/{start,start4}.elf` + `{fixup,fixup4}.dat`.
- QEMU: `ls -lh output-qemu/images/rootfs.squashfs`.
