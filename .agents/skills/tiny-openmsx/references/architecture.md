# Tiny-openMSX Architecture & Reference

## Directory & Key Files

```text
tiny-openmsx/
├── Dockerfile                                    # Buildroot 2026.02.3 LTS builder (Debian bookworm-slim)
├── build.sh                                      # Docker wrapper for RPi64 (output/) and QEMU (output-qemu/)
├── run-qemu.sh                                   # Local aarch64-virt + VirGL QEMU runner
├── .github/workflows/release.yml                 # Tag-triggered CI build -> tiny-openmsx.img.{zip,xz}, legal-info, sources, SHA256SUMS.txt
└── external/
    ├── configs/
    │   ├── tiny_openmsx_rpi64_defconfig          # Universal 64-bit RPi (Zero 2 W, Pi 3, Pi 4/400/CM4, Pi 5/500/CM5)
    │   └── tiny_openmsx_qemu_defconfig           # QEMU aarch64-virt + VirGL test build
    ├── board/tiny-openmsx/
    │   ├── config.txt                            # Conditional [pi02]/[pi2]/[pi3]/[pi4]/[pi5] VC4/V3D overlays
    │   ├── cmdline.txt                           # Kernel args (HDMI-A-1 & HDMI-A-2 1280x720@60, quiet boot)
    │   ├── genimage.cfg                          # MBR: boot (96M FAT32), rootfs (SquashFS), MSXDATA (256M FAT32)
    │   ├── linux.fragment                        # Fast-boot kernel config fragment on top of bcm2711_defconfig
    │   ├── post-build.sh                         # Installs splash.png, symlinks /etc/asound.conf -> /tmp/asound.conf, chmod +x
    │   ├── post-fakeroot.sh                      # Symlinks /etc/shadow -> /tmp/shadow for runtime password changes
    │   ├── post-image.sh                         # Stages config.txt, cmdline.txt, start4.elf/fixup4.dat, MSXDATA template
    │   ├── splash.png                            # 1280x720 MSX2 boot splash (C-BIOS 8x8 font, V9938 Color 4 #2424FF)
    │   └── rootfs_overlay/
    │       ├── etc/init.d/rcS                    # Single-script init: eudev, vc4/v3d, splash, expand-msxdata, ALSA, net, openMSX
    │       ├── etc/asound.conf                   # Default ALSA fallback (symlinked to /tmp/asound.conf at runtime)
    │       ├── etc/modprobe.d/alsa-order.conf    # Keeps USB audio adapters at index -2 so HDMI stays card 0
    │       ├── usr/bin/tiny-openmsx-launch       # Builds /tmp/openmsx-user symlinks (FAT32 has no symlinks), launches openMSX
    │       └── usr/libexec/
    │           ├── expand-msxdata.sh             # First-boot MSXDATA auto-expansion (sfdisk + resizepart + mkfs.vfat)
    │           ├── tiny-openmsx-net.sh           # Background eth0_watcher(), Wi-Fi, OpenSSH, ksmbd, wsdd2
    │           ├── usb-automount.sh              # USB flash drive automount under /media/usb/
    │           └── usb-audio-init.sh             # Disables AGC / sets unity gain on USB audio capture cards
    └── package/openmsx/
        ├── openmsx.mk                            # openMSX RELEASE_22_0 Meson package (GLES2, KMSDRM)
        └── 0001..0018-*.patch                    # Local openMSX patches (applied in sorted order)
```

## Current openMSX Patch Inventory

| Patch | Purpose |
| :--- | :--- |
| `0001-gles2-kmsdrm-support.patch` | OpenGL ES 2.0 + SDL2 KMSDRM renderer support |
| `0002-fast-hardware-detection.patch` | Throttles FilePool rescans and per-frame machine/extension probing |
| `0003-probe-no-persistent-disk.patch` | Avoids creating persistent disk files during hardware probing |
| `0004-live-audio-cassette.patch` | Live USB audio cassette input support |
| `0005-free-preview-setup-before-load.patch` | Frees preview setup before loading a new setup |
| `0006-autosave-startup-settings.patch` | Autosaves startup machine/setup selection |
| `0007-single-machine-only.patch` | Enforces single active MSX machine (memory savings) |
| `0008-wifi-settings-menu.patch` | Wi-Fi configuration UI in `ImGuiSettings` |
| `0009-kmsdrm-single-cursor.patch` | Disables VC4 hardware cursor so only ImGui software cursor draws |
| `0010-gpio-cassette-input.patch` | 1-bit Linux GPIO chardev cassette input (`GpioCassette`) |
| `0011-ssh-settings-menu.patch` | SSH enable/disable menu in `ImGuiSettings` |
| `0012-smb-settings-menu.patch` | Windows Share (`ksmbd` + `wsdd2`) enable/disable menu |
| `0013-wifi-scan-list.patch` | Wi-Fi AP scan list inside Configure Wi-Fi dialog |
| `0014-smxwifi-add-v14-sha1.patch` | Adds `ESPUNAPI_IO.rom` v1.4 SHA-1 (`d7531657...`) to `smxwifi.xml` |
| `0015-console-empty-history-up-arrow.patch` | Fixes empty console history up-arrow handling |
| `0015-ethernet-status-menu.patch` | Groups Ethernet (when `eth0` exists), Wi-Fi, SSH, SMB, User password under **Settings → Network** |
| `0016-gpio-cassette-autodetect-chip.patch` | Defaults `cassette-gpio-chip` to `"auto"` (`pinctrl-rp1` on Pi 5, `pinctrl-bcm*` on Pi 0–4) |
| `0017-super-key-menu-and-gamepad-nav.patch` | Super/Win key toggles & focuses `##MainMenuBar` on `ImGuiNavLayer_Menu`; enables `SDL_INIT_GAMECONTROLLER` + gamepad nav when menu is active |
| `0018-tiny-openmsx-version-and-notices.patch` | Sets `22.0-tiny-openmsx` version suffix, adds unofficial build line to About dialog, and adds GPL-2.0 headers/modification notices |

## Partition Layout (`output/images/sdcard.img`)

| Partition | Format | Image Size | Notes |
| :--- | :--- | :--- | :--- |
| `1` (`boot`) | FAT32 | 96 MB | `bootcode.bin`, `start.elf`/`fixup.dat`, `start4.elf`/`fixup4.dat`, `Image`, 18 `bcm*.dtb`, `overlays/` |
| `2` (`rootfs`) | SquashFS (LZ4) | ~58 MB | Read-only rootfs + `openMSX 22.0` + C-BIOS |
| `3` (`MSXDATA`) | FAT32 | 256 MB | Auto-expanded on first boot up to 2 TB (`roms/`, `disks/`, `systemroms/`, `saves/`, `config/`, `wifi.conf`) |

## Known Pitfalls & Design Invariants

- **Buildroot strict patching:** Buildroot rejects patches with fuzz. Always create/update patches via `diff -ruN` and check with `patch --fuzz=0 --dry-run`.
- **Unified 4KB kernel (`bcm2711_defconfig`):** Already includes BCM2710 (Zero 2 W / Pi 3), BCM2711 (Pi 4), and BCM2712/RP1 (Pi 5) support — no second kernel build is required.
- **Mesa 26 megadriver:** `VC4` + `V3D` compile into `usr/lib/libgallium-26.0.1.so` + `usr/lib/gbm/dri_gbm.so` (not separate `usr/lib/dri/*_dri.so` files).
- **Read-only SquashFS runtime files:** `/etc/shadow` → `/tmp/shadow` (`post-fakeroot.sh`) and `/etc/asound.conf` → `/tmp/asound.conf` (`post-build.sh`).
- **ImGui main menu focus:** `BeginMainMenuBar()` puts menu items on `ImGuiNavLayer_Menu` (layer 1). Focusing it programmatically requires `FocusWindow(menuWin)` + `g.NavLayer = ImGuiNavLayer_Menu` + `NavInitWindow(menuWin, true)` + `g.NavCursorVisible = true` + `SetNextFrameWantCaptureKeyboard(true)` (because `ImGuiLayer.cc` clears keyboard capture earlier in the same frame).
- **Gamepad isolation:** `ImGuiConfigFlags_NavEnableGamepad` is only enabled while `guiActive` is true, and `SDL_JOY*`/`SDL_CONTROLLER*` events are blocked from reaching the MSX while the menu is active.
- **Git SHA-256 repository:** GitHub Actions workflows must use `actions/checkout@v7` (or `>= v6.0.3`) and Node 24 actions (`actions/cache@v6`, `softprops/action-gh-release@v3`, `actions/upload-artifact@v7`).
