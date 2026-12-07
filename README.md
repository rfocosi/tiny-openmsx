# Tiny-openMSX (Raspberry Pi 64-bit)

A custom, minimal **64-bit (`aarch64`) Buildroot Linux OS** for **64-bit Raspberry Pi boards** (Zero 2 W, Pi 3, Pi 4/400/CM4, and Pi 5/500/CM5) that fast-boots directly into **openMSX 22.0 (MSX2+)** over HDMI (`VC4`/`V3D` KMSDRM + OpenGL ES 2.0) and ALSA HDMI audio (including dual-HDMI auto-routing on Pi 4/5), with no desktop environment, no X11, and no systemd.

---

## Features

- **Fast Boot**: Minimal BusyBox `/etc/init.d/rcS` displays a static MSX2+ splash screen (`fbv`) and launches `openMSX` directly.
- **Read-Only RootFS**: LZ4-compressed **SquashFS** (`~58 MB`), making hard power-offs safe at any time.
- **Built-in OSD Menu**: Move the mouse to the top of the screen (or press **`Super`/`Win`** or **`Menu`**) to open openMSX 22.0's Dear ImGui menu bar (supports keyboard, mouse, and gamepad navigation) to load `.rom` cartridges, `.dsk` floppies, savestates, and exit cleanly; press **`F10`** to toggle the command console.
- **Clean Power-Off on Exit**: Exiting `openMSX` syncs the FAT32 data partition and powers off the Raspberry Pi cleanly.
- **C-BIOS MSX2+**:
  - Boots **C-BIOS MSX2+** (`C-BIOS_MSX2+`) out-of-the-box with zero extra files.
  - Override the machine explicitly by writing a machine name (e.g. `C-BIOS_MSX2`) to `config/machine.conf`.
- **USB Hot-Plug**: USB keyboards, gamepads (including 2.4GHz wireless dongles), and USB flash drives (auto-mounted under `/media/usb/`) work via `eudev`.
- **Background Networking (Zero Boot Delay)**: Ethernet (`eth0` auto-DHCP), Wi-Fi (with network scanning), SSH/SFTP, and Windows Share (SMB, `\\tiny-openmsx\msx`) are managed from **Settings → Network** and start asynchronously *after* `openMSX` launches.
- **Real Cassette Input**: Supports live USB audio capture and 1-bit GPIO cassette input with automatic Pi 0–5 GPIO chip detection (see [gpio-audio-input-plans.md](docs/gpio-audio-input-plans.md) and [msx-tape-format-and-openmsx.md](docs/msx-tape-format-and-openmsx.md)).

---

## Building the Image

Prerequisites: Docker on Linux (`x86_64`).

```bash
./build.sh
```

This builds the `tiny-openmsx-builder` Docker image (Buildroot `2026.02.3` LTS), cross-compiles the kernel, Mesa3D VC4/V3D (`EGL`/`GLES2`/`GBM`), `SDL2` (`KMSDRM`), and `openMSX 22.0`, and writes the flashable universal image to:

```text
output/images/sdcard.img
```

Other helper commands:
- `./build.sh menuconfig` — Open Buildroot menuconfig
- `./build.sh linux-menuconfig` — Open Linux kernel menuconfig
- `./build.sh clean-openmsx` — Clean `openmsx` build directory
- `./build.sh make <target>` — Run any Buildroot `make` target for Raspberry Pi (`output/`)
- `./build.sh make legal-info` — Collect licenses, manifest, and corresponding source tarballs into `output/legal-info/`
- `./build.sh make-qemu <target>` — Run any Buildroot `make` target for QEMU (`output-qemu/`)
- `./build.sh shell` — Open an interactive shell inside the builder container

### Incremental Rebuilds

> **Note:** Buildroot lives at `/opt/buildroot` inside the Docker container, so always run build commands through `./build.sh` rather than invoking `make -C output` directly on the host.

- **Board overlay / script / config changes** (`external/board/tiny-openmsx/rootfs_overlay/`, `config.txt`, `post-*.sh`):
  ```bash
  ./build.sh build
  ```
- **openMSX patch changes** (`external/package/openmsx/*.patch`):
  ```bash
  ./build.sh clean-openmsx && ./build.sh build
  ```
- **Package option changes** in `external/configs/tiny_openmsx_rpi64_defconfig` (for example, `wpa_supplicant`):
  ```bash
  ./build.sh make wpa_supplicant-dirclean && ./build.sh build
  ```
- **Removing or replacing packages** in `defconfig`: Buildroot does not automatically delete files already staged in `output/target/`. Remove the stale files from `output/target/` (or run `./build.sh make clean`) before `./build.sh build`.

---

## Flashing to a microSD Card

Double-check your microSD card device with `lsblk` first and unmount any auto-mounted partitions before flashing:

```bash
# USB SD card reader (replace /dev/sdX with your device):
sudo dd if=output/images/sdcard.img of=/dev/sdX bs=4M status=progress conv=fsync

# Built-in SD card reader (e.g. /dev/mmcblk0):
sudo umount /dev/mmcblk0p* 2>/dev/null || true
sudo dd if=output/images/sdcard.img of=/dev/mmcblk0 bs=4M status=progress conv=fsync
```

You can also flash `output/images/sdcard.img` using **Raspberry Pi Imager** (*Use custom*).

### Partition Layout

| Partition | Format | Size | Purpose |
| :--- | :--- | :--- | :--- |
| `1` (`boot`) | FAT32 | 96 MB | RPi 0–5 firmware, `config.txt`, `cmdline.txt`, `Image`, DTBs/overlays |
| `2` (`rootfs`) | SquashFS (LZ4) | ~58 MB | Read-only Linux root filesystem + `openMSX 22.0` + C-BIOS |
| `3` (`MSXDATA`) | FAT32 | 256 MB | User data: `roms/`, `disks/`, `systemroms/`, `saves/`, `config/`, `wifi.conf` |

*(On Raspberry Pi, `MSXDATA` automatically expands on first boot to fill the rest of your microSD card, up to the 2 TB FAT32 limit.)*

---

## Using Tiny-openMSX

1. **Adding Games & System ROMs**: Plug the microSD card into your PC and open the `MSXDATA` partition:
   - `roms/` — Cartridge ROMs (`.rom`)
   - `disks/` — Floppy disk images (`.dsk`)
   - `systemroms/` — Optional real MSX/MSX2/MSX2+/turboR BIOS and extension ROMs
   - `saves/` — Savestates and SRAM saves
2. **In-Emulator Menu**:
   - Move the mouse to the top of the screen (or press **`Super`/`Win`** or the **`Menu`** key) to open openMSX's ImGui menu bar (supports keyboard, mouse, and gamepad navigation to insert cartridges/disks, savestates, settings, or **Exit** to power off).
   - Press **`F10`** to toggle the openMSX command console.
   - *(Note: C-BIOS boots to a static "No cartridge" screen until you insert a `.rom` from the menu.)*
3. **Networking (Ethernet, Wi-Fi, SSH/SFTP & Windows Share)**:
   All network services are managed under **Settings → Network** inside openMSX:
   - **Settings → Network → Ethernet** *(shown when `eth0` is available)*: Displays the auto-assigned DHCP IP address when an Ethernet cable is connected.
   - **Settings → Network → Wi-Fi**: Enable or disable Wi-Fi (disabled by default), view the current IP/status, and open **Configure Wi-Fi...** (with built-in Wi-Fi network scanning; writes `SSID`, `PSK`, and `COUNTRY` to `MSXDATA/wifi.conf`). You can also rename `wifi.conf.example` to `wifi.conf` on `MSXDATA`.
   - **Settings → Network → SSH**: Enable or disable the SSH/SFTP server (disabled by default). Connect as `tiny@<pi-ip>` to copy ROMs/disks to `/tiny-openmsx/roms/` or `/tiny-openmsx/disks/` or inspect `/tmp/openmsx.log` and `/tmp/net.log` (if Wi-Fi fails to connect, diagnostics are also saved to `MSXDATA/config/net.log`).
   - **Settings → Network → Windows Share (SMB)**: Enable or disable the `\\tiny-openmsx\msx` SMB share (disabled by default; uses `ksmbd` + `wsdd2` discovery and authenticates as `tiny`).
   - **Settings → Network → User password...**: Change user `tiny`'s password (default: `msx2plus`) for both SSH/SFTP and SMB (stored as a SHA-512 hash in `MSXDATA/config/ssh/tiny.shadow` and SMB passdb in `MSXDATA/config/smb/ksmbdpwd.db`; root login is disabled and `tiny` has write access only to `/tiny-openmsx`).

---

## Testing Locally with QEMU (`aarch64-virt` + VirGL)

You can test the full OS, boot splash, `openMSX 22.0` (GLES2 + KMSDRM), keyboard input, ImGui menu bar, and `F10` console on your x86_64 Linux desktop without touching the Raspberry Pi build (`output/`):

```bash
# 1. Install QEMU AArch64 (Ubuntu/Debian)
sudo apt update && sudo apt install -y qemu-system-arm

# 2. Build the QEMU image in output-qemu/
./build.sh build-qemu

# (Incremental openMSX rebuild for QEMU after patch changes)
./build.sh make-qemu openmsx-dirclean && ./build.sh build-qemu

# 3. Boot Tiny-openMSX interactively (VirGL hardware-accelerated GLES2 + Intel HDA audio)
./run-qemu.sh
```

Fallback options for `./run-qemu.sh`:
- `./run-qemu.sh --soft` — Use Mesa `softpipe` software rendering if your host GPU doesn't support VirGL.
- `./run-qemu.sh --headless` — Headless VirGL (`egl-headless`) smoke test.
- `./run-qemu.sh -netdev user,id=net0 -device virtio-net-pci,netdev=net0` — Attach a virtual `eth0` NIC to test Ethernet auto-DHCP and **Settings → Network → Ethernet**.
- Persistent test data is stored in `output-qemu/msxdata.vfat` (you can inspect/copy files into it with `mtools` or mount it via loop device).

---

## License, Attribution & Disclaimer

- **License (`GPL-2.0-only`):** Tiny-openMSX, its Buildroot external integration, and all patches in [`external/package/openmsx/`](external/package/openmsx/) are licensed under the **GNU General Public License, Version 2 (GPL-2.0-only)** to match upstream openMSX 22.0 (see [`LICENSE`](LICENSE)).
- **Non-Affiliation:** Tiny-openMSX is an independent, unofficial community distribution and is **not** affiliated with, maintained by, or endorsed by the openMSX Team. The emulator binary identifies itself as `openMSX 22.0-tiny-openmsx` and notes the downstream build in **Help → About openMSX**.
- **openMSX Attribution:** Built with [openMSX](https://openmsx.org) (`Copyright 2001–2026 The openMSX Team`, `GPL-2.0-only`).
- **C-BIOS Attribution:** Out-of-the-box boot firmware uses [C-BIOS](http://cbios.sourceforge.net/) (`2-Clause BSD License`), and the 8×8 bitmap font in `splash.png` is extracted from `cbios_main_msx2+.rom`. No copyrighted MSX system ROMs are included in the image.
- **Aggregate OS Components & Corresponding Source:** Other Linux OS packages bundled in the SD card image (Linux kernel, BusyBox, Mesa3D, SDL2, OpenSSH, `ksmbd-tools`, `wsdd2`, Raspberry Pi firmware, etc.) are independent works in an aggregate distribution and remain under their respective licenses. Complete license files are installed in `/usr/share/licenses/` and `MSXDATA/LICENSES/`, and every GitHub Release includes `tiny-openmsx-legal-info.tar.gz` and `tiny-openmsx-sources.tar` (reproducible locally with `./build.sh make legal-info`).
