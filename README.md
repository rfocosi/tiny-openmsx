# Tiny-openMSX (Raspberry Pi 64-bit)

A custom, minimal **64-bit (`aarch64`) Buildroot Linux OS** for **64-bit Raspberry Pi boards** (Zero 2 W, Pi 3, Pi 4/400/CM4, and Pi 5/500/CM5) that fast-boots directly into **openMSX 22.0 (MSX2+)** over HDMI (`VC4`/`V3D` KMSDRM + OpenGL ES 2.0) and ALSA HDMI audio (including dual-HDMI auto-routing on Pi 4/5), with no desktop environment, no X11, and no systemd.

---

## Features

- **Fast Boot**: Minimal BusyBox `/etc/init.d/rcS` displays a static MSX2+ splash screen (`fbv`) and launches `openMSX` directly.
- **Read-Only RootFS**: LZ4-compressed **SquashFS** (`~55 MB`), making hard power-offs safe at any time.
- **Built-in OSD Menu (`F10`)**: Uses openMSX 22.0's native Dear ImGui menu to load `.rom` cartridges, `.dsk` floppies, savestates, and exit cleanly.
- **Clean Power-Off on Exit**: Exiting `openMSX` syncs the FAT32 data partition and powers off the Raspberry Pi cleanly.
- **C-BIOS MSX2+**:
  - Boots **C-BIOS MSX2+** (`C-BIOS_MSX2+`) out-of-the-box with zero extra files.
  - Override the machine explicitly by writing a machine name (e.g. `C-BIOS_MSX2`) to `config/machine.conf`.
- **USB Hot-Plug**: USB keyboards, gamepads (including 2.4GHz wireless dongles), and USB flash drives (auto-mounted under `/media/usb/`) work via `mdev`.
- **Optional Background Wi-Fi, Ethernet & SSH/SFTP**: Ethernet (`eth0`, when present) auto-configures via DHCP in the background, and Wi-Fi starts asynchronously *after* `openMSX` launches (zero boot delay).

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
| `2` (`rootfs`) | SquashFS (LZ4) | ~55 MB | Read-only Linux root filesystem + `openMSX 22.0` + C-BIOS |
| `3` (`MSXDATA`) | FAT32 | 256 MB | User data: `roms/`, `disks/`, `saves/`, `config/`, `wifi.conf` |

*(On Raspberry Pi, `MSXDATA` automatically expands on first boot to fill the rest of your microSD card, up to the 2 TB FAT32 limit.)*

---

## Using Tiny-openMSX

1. **Adding Games**: Plug the microSD card into your PC and open the `MSXDATA` partition:
   - `roms/` — Cartridge ROMs (`.rom`)
   - `disks/` — Floppy disk images (`.dsk`)
   - `saves/` — Savestates and SRAM saves
2. **In-Emulator Menu**:
   - Move the mouse to the top of the screen (or press the **`Menu`** key) to open openMSX's ImGui menu bar (insert cartridges/disks, savestates, settings, or **Exit** to power off).
   - Press **`F10`** to toggle the openMSX command console.
   - *(Note: C-BIOS boots to a static "No cartridge" screen until you insert a `.rom` from the menu.)*
3. **Optional Background Wi-Fi & SSH/SFTP**:
   - Configure Wi-Fi directly in openMSX via **Settings → Wi-Fi → Configure Wi-Fi...** (writes `SSID`, `PSK`, and `COUNTRY` to `MSXDATA/wifi.conf`, connects in the background, and displays the current IP under **Settings → Wi-Fi**), or on `MSXDATA` by renaming `wifi.conf.example` to `wifi.conf`.
   - `openMSX` and SSH/SFTP run as the non-root user **`tiny`** (root login is disabled; `tiny` has full write access only to `/tiny-openmsx`).
   - Set or change `tiny`'s SSH password (default: `msx2plus`) via **Settings → SSH password...** (stored as a SHA-512 hash in `MSXDATA/config/ssh/tiny.shadow`, separate from `wifi.conf`).
   - Connect via SSH or SFTP as `tiny@<pi-ip>` to copy ROMs/disks to `/tiny-openmsx/roms/` or `/tiny-openmsx/disks/` or inspect `/tmp/openmsx.log` and `/tmp/net.log` (if Wi-Fi fails to connect, `/tmp/net.log` is also copied to `MSXDATA/config/net.log`).

---

## Testing Locally with QEMU (`aarch64-virt` + VirGL)

You can test the full OS, boot splash, `openMSX 22.0` (GLES2 + KMSDRM), keyboard input, and `F10` menu on your x86_64 Linux desktop without touching the Raspberry Pi build (`output/`):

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
- Persistent test data is stored in `output-qemu/msxdata.vfat` (you can inspect/copy files into it with `mtools` or mount it via loop device).
