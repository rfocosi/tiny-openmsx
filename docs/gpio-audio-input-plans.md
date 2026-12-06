# GPIO Cassette Audio Input Plans for Raspberry Pi Zero 2W (Tiny-openMSX)

This document outlines two hardware + software plans for replacing the USB audio dongle with Raspberry Pi Zero 2W GPIO-based cassette audio input in **Tiny-openMSX**.

Because the Raspberry Pi Zero 2W has **no built-in ADC** (all 40 header pins are strictly 3.3V digital), analog tape audio must either be digitized by an external **I2S ADC** (**Plan A**) or squared into a 3.3V **1-bit digital signal** by a comparator / Schmitt trigger (**Plan B**).

---

## 1. Side-by-Side Comparison

| Criterion | Plan A: I2S Line-In ADC (`PCM1808` / Codec HAT) | Plan B: Single GPIO + 3.3V Comparator / Schmitt Trigger |
| :--- | :--- | :--- |
| **Hardware Cost** | ~$2–$5 (PCM1808 module) or ~$10–$15 (WM8960 HAT) | ~$0.50–$2 (LM393 or 74HC14 + resistors/caps) |
| **Wiring Complexity** | 6–7 wires (3.3V/5V, GND, BCLK, LRCLK, DIN, optional MCLK) | 3 wires to Pi (`3.3V`, `GND`, 1× GPIO) + small breadboard circuit |
| **Signal Quality** | True 24-bit line-level ADC (~99 dB SNR); no mic-bias clipping | Clean 1-bit square wave at zero-crossings (authentic MSX style) |
| **ALSA Compatibility** | **Yes** — appears as a standard ALSA capture device | **No** — bypasses ALSA completely |
| **Turbo Loader Support** | **Full** (analog waveform preserved for Stage-2 DSP/slope modes) | **Good** for standard FSK & square-wave turbo; no amplitude info |
| **Software Effort** | **Low** — kernel I2S config + `AudioInCassette` device selection | **Medium** — new `GpioCassette` pluggable using Linux GPIO chardev v2 |
| **USB OTG Port Usage** | Freed (0 USB ports used) | Freed (0 USB ports used) |

---

## 2. Plan A: I2S Line-In ADC on GPIO (PCM1808 / I2S Codec HAT)

### 2.1 Overview
Use the Raspberry Pi Zero 2W's hardware **I2S** peripheral (`GPIO 18`, `19`, `20`) with a line-level I2S ADC so Linux exposes it as a standard ALSA capture card (`card 1`). openMSX's existing [`AudioInCassette`](../external/package/openmsx/0004-live-audio-cassette.patch) pluggable then captures audio with minimal code changes.

### 2.2 Hardware & Wiring

#### Raspberry Pi Zero 2W I2S Header Pinout
| Signal | BCM GPIO | Physical Pin | Direction | Notes |
| :--- | :--- | :--- | :--- | :--- |
| **BCLK** (Bit Clock) | `GPIO 18` | Pin 12 | Pi ↔ ADC | `PCM_CLK` |
| **LRCLK / WCLK** (Word/Frame Clock) | `GPIO 19` | Pin 35 | Pi ↔ ADC | `PCM_FS` |
| **DIN** (Data In to Pi) | `GPIO 20` | Pin 38 | ADC → Pi | `PCM_DIN` (`DOUT` on PCM1808) |
| **DOUT** (Data Out, codec HATs only) | `GPIO 21` | Pin 40 | Pi → Codec | Not needed for input-only PCM1808 |
| **3.3V** | — | Pin 1 or 17 | Power | Digital I/O logic (`3.3V`) |
| **5V** | — | Pin 2 or 4 | Power | Analog supply on PCM1808 boards w/ onboard 3.3V/5V LDO |
| **GND** | — | Pin 6 / 9 / 14 / 39 | Ground | Common ground |

#### Critical Pitfall: `SCKI` / `MCLK` (System Master Clock)
The Raspberry Pi BCM2835/2837 I2S peripheral **does not output a dedicated `MCLK` (`256×fs` = 12.288 MHz) pin by default**. A bare `PCM1808` chip requires `SCKI` to run. Choose one of these three hardware/clocking options:
1. **Recommended — I2S ADC/Codec board with an onboard crystal oscillator** (e.g., a PCM1808 module with an onboard 12.288 MHz / 24.576 MHz crystal configured as **I2S Master**, or a **WM8960 / WM8731 HAT** with an onboard oscillator). In Master mode, the ADC drives `BCLK` and `LRCLK` cleanly with zero Pi clock-tree jitter.
2. **PCM1808 in Slave mode clocked by Pi `GPCLK0` (`GPIO 4`, Pin 7)**: Route `GPCLK0` at `12.288 MHz` (or `24.576 MHz`) to `SCKI` via a custom Device Tree overlay, and tie `MD0=GND`, `MD1=GND` (Slave), `FMT=GND` (I2S 24-bit).
3. **PCM1808 in Master mode**: Tie `MD0=3.3V`, `MD1=GND` (Master, `256×fs` or `512×fs`), `FMT=GND` (I2S). Only works if `SCKI` is supplied by an onboard oscillator or `GPCLK0`.

### 2.3 Kernel & Boot Configuration Changes

1. **Kernel Config ([`external/board/tiny-openmsx/linux.fragment`](../external/board/tiny-openmsx/linux.fragment))**
   Enable ASoC and the BCM2835 I2S controller + generic card/codec drivers:
   ```ini
   # I2S Audio Capture (GPIO 18/19/20)
   CONFIG_SND_SOC=y
   CONFIG_SND_BCM2835_SOC_I2S=m
   CONFIG_SND_SOC_GENERIC_DMAENGINE_PCM=y
   CONFIG_SND_SIMPLE_CARD=m
   CONFIG_SND_AUDIO_GRAPH_CARD=m
   # Pick the codec driver matching your hardware:
   CONFIG_SND_SOC_PCM1808=m
   CONFIG_SND_SOC_SPDIF=m
   # CONFIG_SND_SOC_WM8960=m
   ```

2. **Boot Config ([`external/board/tiny-openmsx/config.txt`](../external/board/tiny-openmsx/config.txt))**
   Enable the I2S bus and the matching Device Tree overlay:
   ```ini
   dtparam=i2s=on
   # Example for generic I2S / PCM1808 or WM8960 HAT:
   # dtoverlay=googlevoicehat-soundcard
   # dtoverlay=wm8960-soundcard
   # (Or a custom tiny-openmsx-pcm1808.dtbo overlay in external/board/tiny-openmsx/)
   ```

3. **ALSA Card Ordering ([`external/board/tiny-openmsx/rootfs_overlay/etc/modprobe.d/alsa-order.conf`](../external/board/tiny-openmsx/rootfs_overlay/etc/modprobe.d/alsa-order.conf))**
   Keep `vc4-hdmi` as `card 0` for HDMI audio output, and ensure the I2S card is registered at `card 1+` (verify with `aplay -l` and `arecord -l`). Note that unlike USB audio, I2S `BCLK`/`LRCLK` devices do not have an ALSA mic-AGC mixer, so `usb-audio-init.sh` does not need to touch them.

### 2.4 openMSX Changes

Update [`external/package/openmsx/0004-live-audio-cassette.patch`](../external/package/openmsx/0004-live-audio-cassette.patch):
- In `AudioInCassette::selectDeviceName()`:
  - Currently auto-selects the first capture device whose name contains `"usb"`.
  - Extend the heuristic to prefer `"usb"`, then any I2S / soundcard capture device (e.g., `"i2s"`, `"pcm1808"`, `"wm8960"`, `"snd_rpi"`), or fall back to the first non-HDMI capture device when `cassette-audioin-device` is `"auto"`.
- Ensure `SDL_OpenAudioDevice` handles `24-bit`/`32-bit` hardware formats cleanly (SDL2 converts `S24_LE`/`S32_LE` from ALSA to `AUDIO_S16SYS` automatically when `SDL_AUDIO_ALLOW_FORMAT_CHANGE` is not set).

### 2.5 Testing & Validation (Plan A)
1. **Device Detection**: Boot and run `arecord -l` over SSH to verify the I2S capture card appears at `card 1`.
2. **Capture-to-WAV Check**:
   ```sh
   arecord -D plughw:1,0 -f S16_LE -r 48000 -c 1 -d 20 /tiny-openmsx/test-i2s.wav
   ```
   Inspect `/tiny-openmsx/test-i2s.wav` in Audacity for clean zero-crossings, absence of clipping, and no dropouts, then verify it loads in openMSX's `cassetteplayer`.
3. **Live Load Test**: Plug `"audioin-cassette"` into openMSX's cassette port (`F10 → Connectors → Cassette Port → Audio input (tape)`), and test:
   - Standard 1200 baud `CLOAD` / `BLOAD "CAS:",R`
   - 2400 baud (`CLOAD` / `BLOAD "CAS:",R` from 2400 bps source)
   - `msx2cas` Stage-1 + Stage-2 turbo loader

---

## 3. Plan B: Single GPIO Pin + 3.3V Comparator / Schmitt Trigger (1-Bit Digital)

### 3.1 Overview
Replicate how real MSX hardware reads cassette tapes: convert the analog FSK audio signal into a clean **0V / 3.3V digital square wave** in hardware using a comparator (`LM393`) or Schmitt trigger (`74HC14`), feed it into **one GPIO pin** (`GPIO 17`), and capture **kernel-timestamped edge events** (`CLOCK_MONOTONIC` nanoseconds) via Linux's GPIO character device v2 (`<linux/gpio.h>`).

Because the Linux kernel timestamps every rising and falling edge in the interrupt handler, userspace scheduling jitter on the Pi Zero 2W **does not distort pulse widths**.

### 3.2 Hardware & Circuit

> [!CAUTION]
> **3.3V GPIO Safety Warning:** Raspberry Pi GPIO pins are **strictly 3.3V-tolerant**. Never power the comparator/Schmitt trigger from `5V` without a level shifter, and never connect an AC-coupled or unclipped audio signal directly to a GPIO pin without bias + clamping protection.

#### Bill of Materials (Bare IC)
- `C1`: `1 µF – 10 µF` non-polarized (film/ceramic) AC-coupling capacitor
- `R1`, `R2`: `100 kΩ` (to `3.3V`) and `47 kΩ` (to `GND`) for `~1.05V` DC bias (stays safely below the LM393 `VCC − 2V` common-mode ceiling at `3.3V`), plus an identical `100 kΩ / 47 kΩ` divider for `Vref` (`~1.05V`) on `(-)`
- `U1`: **Option 1 (Best):** Bare `LM393` dual comparator powered from `3.3V` + `R_pullup = 10 kΩ` (to `3.3V`) + `R_hyst = 1 MΩ` (positive feedback from `OUT` to `(+)`, ~10–15 mV noise immunity)
  - **Option 2 (Simplest):** `74HC14` hex Schmitt-trigger inverter powered from `3.3V` (requires `C1` + `100 kΩ`/`100 kΩ` `1.65V` bias + `1 kΩ` series protection resistor)
- `R_prot`: `1 kΩ` series resistor between audio jack / circuit and GPIO pin (current limiting)
- `D1`, `D2` (optional): `1N4148` / Schottky clamping diodes from input node to `3.3V` and `GND`

#### ASCII Schematic (Bare `LM393` IC Powered from `3.3V`)
```text
                        +3.3V (Pin 1)                 +3.3V (Pin 1)
                          |                             |
                         [R1] 100k                     [R_pullup] 10k
                          |                             |
  Audio In ----||---------+---(+)                       |
              C1 4.7uF    |   |  LM393    OUT ----------+----[R_prot 1k]----> GPIO 17 (Pin 11)
                         [R2] |    |                    |
                         47k  |---(-)                   |
                          |   |    |                    |
                         GND  |    +-- 1.05V Vref       |
                              |    (separate 100k/47k   |
                              |     divider to +3.3V/GND)
                              |                         |
                              +------[R_hyst 1M]--------+ (positive feedback to +)
```
*(For a `74HC14`, bias the input to `~1.65V` with `R1=R2=100 kΩ`, feed through `C1`, and take the output directly through `R_prot = 1 kΩ` to `GPIO 17`.)*

> [!NOTE]
> **Using a pre-built `BUCCK_LM393_JM_V1.1` module?** Do **not** use the bare-IC `3.3V` wiring above: the module is rated for `4.5–28V` (`+5V`), already includes an onboard `10 kΩ` pull-up on `IN` (omit external `R1` and bias with `R2 = 4.7 kΩ` to `GND`), and outputs `5V` on `D` (`5.1 kΩ` pull-up). Follow [`lm393-wiring-schematic.svg`](lm393-wiring-schematic.svg) / [`lm393-wiring-schematic.png`](lm393-wiring-schematic.png) for **Option A (Schottky diode + `3.3V` pull-up)** or **Option B (resistors-only output divider)**.

#### Raspberry Pi Zero 2W GPIO Wiring
| Signal | BCM GPIO | Physical Pin |
| :--- | :--- | :--- |
| **Cassette Digital In** | `GPIO 17` | Pin 11 |
| **3.3V Power** | — | Pin 1 |
| **GND** | — | Pin 9 (or Pin 6) |

### 3.3 Kernel, Permissions & Buildroot Changes

1. **Kernel Config ([`external/board/tiny-openmsx/linux.fragment`](../external/board/tiny-openmsx/linux.fragment))**
   Verify/enable GPIO character device v2 support (provides `GPIO_V2_GET_LINE_IOCTL` with nanosecond `CLOCK_MONOTONIC` edge timestamps):
   ```ini
   # GPIO chardev v2 for 1-bit cassette edge capture
   CONFIG_GPIOLIB=y
   CONFIG_GPIO_CDEV=y
   CONFIG_GPIO_CDEV_V1=y
   ```

2. **udev & User Permissions ([`external/board/tiny-openmsx/rootfs_overlay/etc/udev/rules.d/90-tiny-openmsx-perms.rules`](../external/board/tiny-openmsx/rootfs_overlay/etc/udev/rules.d/90-tiny-openmsx-perms.rules) & [`users.txt`](../external/board/tiny-openmsx/users.txt))**
   Grant the non-root `tiny` user `0660` read/write access to `/dev/gpiochip*`:
   ```udev
   SUBSYSTEM=="gpio", KERNEL=="gpiochip*", GROUP="input", MODE="0660"
   ```
   *(Since `tiny` is already in group `input` in `users.txt`, no new group is required; alternatively, create a `gpio` group.)*

3. **Buildroot Packages ([`external/configs/tiny_openmsx_rpi02w_defconfig`](../external/configs/tiny_openmsx_rpi02w_defconfig))**
   - **Runtime**: Zero extra Buildroot packages are required if `GpioCassette` uses `<linux/gpio.h>` ioctls directly.
   - **Optional diagnostics**: Enable `BR2_PACKAGE_LIBGPIOD=y` + `BR2_PACKAGE_LIBGPIOD_TOOLS=y` temporarily during bring-up so `gpiomon` / `gpioinfo` are available over SSH.

### 3.4 openMSX Changes

Create a new patch `external/package/openmsx/0010-gpio-cassette-input.patch` implementing `GpioCassette` (registered as `"gpio-cassette"` / `"GPIO cassette input (1-bit)"` alongside `AudioInCassette`):

1. **Kernel Edge Capture Thread (`std::jthread`)**:
   - Opens `/dev/gpiochip0` and requests line `17` (configurable) via `GPIO_V2_GET_LINE_IOCTL` with:
     - `GPIO_V2_LINE_FLAG_INPUT | GPIO_V2_LINE_FLAG_EDGE_RISING | GPIO_V2_LINE_FLAG_EDGE_FALLING`
     - `GPIO_V2_LINE_FLAG_EVENT_CLOCK_MONOTONIC`
   - Polls the line FD with `poll()` (100 ms timeout for clean shutdown) and reads `struct gpio_v2_line_event` records (`timestamp_ns`, `id` = rising/falling).
   - Pushes `(uint64_t timestamp_ns, bool level)` events into a **lock-free SPSC ring buffer** (e.g., 65,536 events — ~13 seconds at 2400 Hz).

2. **Exact 1:1 `EmuTime` Playback (`readSample(EmuTime time)`)**:
   - Maps emulated time `EmuTime` 1:1 to host monotonic nanoseconds starting after an initial **~500 ms priming cushion** (absorbing Pi scheduling jitter without warping pulse widths).
   - Walks the SPSC edge ring up to the current playback timestamp and returns `+16000` or `-16000` (with optional `invert` flag).
   - Recenters the playback cursor **only during genuine idle/silence** (`>= 1.5 s` with no edges), matching `AudioInCassette`'s behavior so `msx2cas` inter-block pauses are never clipped.

3. **ImGui Connector Menu & Settings**:
   - `cassette-gpio-chip` (default `"/dev/gpiochip0"`)
   - `cassette-gpio-pin` (default `17`)
   - `cassette-gpio-invert` (boolean polarity flip)
   - Live diagnostics in `F10 → Connectors → Cassette Port`: current logic level, live edge frequency (Hz), ring buffer fill (ms), and event overrun counter.

### 3.5 Testing & Validation (Plan B)
1. **Bench Electrical Check (Before Connecting to Pi)**:
   - Measure the comparator/Schmitt output with a multimeter or oscilloscope while playing a 1 kHz/2.4 kHz test tone: confirm voltage swings strictly between `0V` and `<= 3.3V` and sits cleanly at `0V` or `3.3V` with no audio (no oscillation).
2. **Kernel Edge Event Check**:
   - Run `gpiomon -c gpiochip0 17` (or a small test binary reading `GPIO_V2_GET_LINE_IOCTL`) while playing a 2400 Hz leader tone: verify ~4,800 edges/s (`~208 µs` between edges) with no missed/spurious edges during silence.
3. **Live Load Test in openMSX**:
   - Plug `"gpio-cassette"` into openMSX's cassette port and test:
     - Standard 1200 baud `CLOAD` / `BLOAD "CAS:",R`
     - 2400 baud `CLOAD` / `BLOAD "CAS:",R`
     - `msx2cas` Stage-1 + Stage-2 turbo loader (and compare polarity with `cassette-gpio-invert` on/off).

---

## 4. Recommended Experiment Order

1. **Prototype Plan B first if you already have a `74HC14` or `LM393` on hand** (or **Plan A first if ordering a `PCM1808` / `WM8960` module**).
2. **Keep both pluggables (`"audioin-cassette"` and `"gpio-cassette"`) available in openMSX** so you can benchmark **USB dongle vs. I2S PCM1808 vs. 1-bit GPIO** back-to-back using the exact same test `.wav` / `msx2cas` playback source.
3. **Standard test suite for each method**:
   - Test 1: Short 1200 baud BASIC `CLOAD`
   - Test 2: Multi-block 1200 baud `BLOAD "CAS:",R` (~30–60 s)
   - Test 3: 2400 baud `BLOAD "CAS:",R`
   - Test 4: `msx2cas` Stage-1 + Stage-2 turbo loader
