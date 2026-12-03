# MSX Tape Format & Live Audio Cassette Loading in openMSX (Tiny-openMSX)

## 1. Overview

Tiny-openMSX aims to load **real external MSX cassette tapes**—played from physical cassette decks, phones, PCs, or tools such as `msx2cas`—into **openMSX 22.0** running on a **Raspberry Pi Zero 2W** via a USB audio capture interface.

Unlike pre-recorded `.cas` or `.wav` files mounted in openMSX's virtual `cassetteplayer`, live audio capture must bridge real-time analog audio from Linux/ALSA into openMSX's deterministic emulated-time (`EmuTime`) cassette port without distorting pulse widths or dropping samples.

---

## 2. MSX Cassette Tape Format

### 2.1 Physical Modulation (FSK)

Standard MSX cassette encoding uses **Frequency Shift Keying (FSK)** at two standard baud rates:

| Mode | `0` bit | `1` bit | Cycles per bit |
| :--- | :--- | :--- | :--- |
| **1200 baud** (`SCREEN` / `CLOAD` default) | 1 full cycle @ **1200 Hz** (~833 µs) | 2 full cycles @ **2400 Hz** (~417 µs/cycle) | 1 cycle (`0`) vs 2 cycles (`1`) |
| **2400 baud** (`CSAVE "NAME",2` / `SAVE "CAS:",2` / turbo) | 1 full cycle @ **2400 Hz** (~417 µs) | 2 full cycles @ **4800 Hz** (~208 µs/cycle) | 1 cycle (`0`) vs 2 cycles (`1`) |

Key physical characteristics:
- **Zero-crossing polarity**: The MSX hardware cassette port (`PPI` port C bit 7 / PSG/ear-in comparator) detects transitions across a threshold. Clean square or sine waves rely on accurate zero-crossings.
- **Bit duration**: At 1200 baud, each bit takes `1 / 1200 ≈ 833.3 µs`; at 2400 baud, `1 / 2400 ≈ 416.7 µs`.

### 2.2 Byte Framing

Every byte is transmitted asynchronously in **11 bits** (`1-8-2` framing):
1. **1 start bit**: `0` (one 1200 Hz or 2400 Hz cycle)
2. **8 data bits**: **LSB first** (`bit 0` → `bit 7`)
3. **2 stop bits**: `1, 1` (two `1` bits = four 2400 Hz or 4800 Hz cycles)

Effective throughput is `1200 / 11 ≈ 109 bytes/s` (1200 baud) or `2400 / 11 ≈ 218 bytes/s` (2400 baud).

### 2.3 Block & File Structure

A standard MSX tape file consists of:
1. **Long Leader Tone**: Continuous `1` bits (2400 Hz for 1200 baud, or 4800 Hz for 2400 baud), typically ~3–7 seconds (`~4000–16000` half-cycles), allowing the cassette motor to reach steady speed and the MSX BIOS to calibrate timing.
2. **16-byte Header Block**:
   - **10-byte file type signature**:
     - `0xD3` × 10 → Tokenized **BASIC** program (`CLOAD` / `RUN "CAS:"`)
     - `0xEA` × 10 → **ASCII** file (`LOAD "CAS:"` / `RUN "CAS:"`)
     - `0xD0` × 10 → **Binary** (`BSAVE`/`BLOAD`) file (`BLOAD "CAS:",R`)
   - **6-byte filename** (ASCII, space-padded)
3. **Inter-block Silence / Gap**: Typically 1–2 seconds of silence while the MSX stops or parses the header, followed by a **Short Leader Tone** (~1–2 seconds).
4. **Data Block**:
   - For BASIC: tokenized program bytes terminated by `0x00`s.
   - For ASCII: text bytes in 256-byte chunks ending with `0x1A` (EOF).
   - For Binary: `start_addr` (2 bytes LE), `end_addr` (2 bytes LE), `exec_addr` (2 bytes LE), followed by raw payload bytes.

### 2.4 MSX BIOS Calibration (`TAPION`, `TAPIN`, `TAPIOF`)

The MSX BIOS cassette routines (`TAPION` at `0x00E1`, `TAPIN` at `0x00E4`, `TAPIOF` at `0x00E7`) do **not** hardcode fixed microsecond thresholds. Instead:
- During `TAPION`, the BIOS measures half-period / full-period lengths of the **leader tone** (`1` bits) and computes a dynamic threshold between a `1` pulse and a `0` pulse.
- During `TAPIN`, every incoming bit is compared against that calibrated threshold.
- **Implication**: Once `TAPION` finishes calibrating on the leader tone, **any mid-load speed drift, sample rate mismatch, dropped audio callback, or buffer re-centering corrupts pulse widths and causes `Device I/O Error`**.

### 2.5 Turbo Loaders & `.cas` Container vs Raw Audio

- **Turbo loaders** (such as `msx2cas` and `otla`):
  - Load a **Stage-1** standard 1200/2400 baud bootstrap loader.
  - Pause briefly (often **0.25 s – 1.0 s** — shorter than standard BIOS gaps) while the Stage-1 code initializes.
  - Stream **Stage-2** high-speed data using non-standard encodings (tighter pulse widths, phase-sensitive edges, or custom baud rates up to 3600–9600+ bps) where waveform phase inversion and DC droop matter strongly.
- **`.cas` container format**:
  - `.cas` files are **byte-level** containers (not audio), marking each leader/block boundary with the 8-byte header `1F A6 DE BA CC 13 7D 74` (padded to 8-byte alignment).
  - Real audio input cannot be treated as `.cas` directly without full FSK demodulation (and custom turbo loaders cannot be represented as standard `.cas` at all).

### 2.6 How openMSX Emulates Cassette Input

In openMSX:
- `CassettePort` connects to a `CassetteDevice` pluggable.
- The emulator calls `CassetteDevice::readSample(EmuTime time)` at the emulated machine's audio/cassette polling rate and `setMotor(bool status, EmuTime time)` when the MSX toggles the cassette motor relay (PPI port C bit 4).
- Standard file-based playback (`cassetteplayer` / `WavImage`) uses **4-point cubic Hermite interpolation** (`Math::cubicHermite`) over PCM samples to preserve sub-sample zero-crossing accuracy.

---

## 3. What We Implemented and Tried in Tiny-openMSX

### 3.1 `AudioInCassette` Pluggable in openMSX 22.0

Implemented in [`external/package/openmsx/0004-live-audio-cassette.patch`](../external/package/openmsx/0004-live-audio-cassette.patch) (`AudioInCassette.hh`, `AudioInCassette.cc`, registered as `"audioin-cassette"` / `"Audio input (tape)"` in `PluggableFactory.cc` and `ImGuiConnector.cc`):

1. **SDL2 / ALSA Capture Setup**:
   - Captures mono PCM via `SDL_OpenAudioDevice(..., SDL_TRUE, ...)` at **48 kHz** (`AUDIO_S16SYS`, `desired.samples = 1024`, ~21.3 ms/period), allowing `SDL_AUDIO_ALLOW_FREQUENCY_CHANGE`.
   - `selectDeviceName()` auto-selects the first capture device containing `"usb"` (case-insensitive) unless overridden by `cassette-audioin-device`.
2. **DC-Blocking High-Pass Filter**:
   - Real USB sound cards and tape decks often have a DC offset. `captureCallback()` applies a 1st-order high-pass filter:
     `y[n] = x[n] - x[n-1] + 0.9985 * y[n-1]`
   - At 48 kHz, `R = 0.9985` gives a ~11.5 Hz cutoff with `< 2.7%` droop on 1200 Hz square-wave half-cycles, avoiding false zero-crossing shifts.
3. **Lock-Free SPSC Ring Buffer**:
   - Capacity: `RING_CAPACITY = 1,048,576` samples (~21.8 s at 48 kHz), with `TARGET_FILL = 24,000` samples (~500 ms cushion).
   - Capture thread writes `writePos` (`std::memory_order_release`); emulation thread reads `readPos`.
4. **Exact 1:1 `EmuTime` Consumption (0.000% Speed Warp)**:
   - Early designs that dynamically sped up/slowed down playback to chase a target buffer fill shifted FSK pulse widths mid-load after `TAPION` calibrated.
   - Current `readSample(EmuTime time)` advances `readPos` by exact `dt * sampleRate + sampleFrac` so pulse timing stays locked 1:1 to the real audio clock, relying on the 21.8 s ring buffer to absorb Raspberry Pi jitter.
5. **No `readPos` Jump on `setMotor(true)`**:
   - External players (phones/PCs) do not pause when the MSX drops the motor relay between blocks. `setMotor()` records `motorOn` without jumping `readPos`, avoiding skipping `msx2cas` Stage-1 → Stage-2 pauses (0.25 s).
6. **Silence-Only Recentering**:
   - `readPos` only recenters toward `TARGET_FILL` (~500 ms) after **>= 1.5 s of genuine silence** (`|s| < 512`), or on a `> 5.0 s` idle gap between `readSample()` calls.
7. **4-Point Cubic Hermite Interpolation**:
   - Uses `Math::cubicHermite` across 4 ring samples (`readPos - 1 .. readPos + 2`) with `sampleFrac` for sub-sample zero-crossing accuracy on 2400 baud and Stage-2 turbo signals.
8. **Schmitt Trigger, Phase Inversion & Live ImGui Diagnostics**:
   - `cassette-audioin-threshold` (`0`–`8000` setting, `0`–`4000` ImGui slider; default `0` = pure zero-crossing) adds hysteresis to reject line noise.
   - `cassette-audioin-invert` flips signal polarity for inverted decks/turbo loaders.
   - ImGui connector panel shows active device & sample rate, live VU progress bar with `CLIP!` warning (flagging `|raw| >= 32000`), and counters for **Underruns**, **Overruns**, **ALSA Drops** (callback gaps `> 2.5x` expected period), and **Buffer ms**.

### 3.2 Linux, ALSA, udev & Non-Root Permissions

1. **ALSA Card Ordering** ([`alsa-order.conf`](../external/board/tiny-openmsx/rootfs_overlay/etc/modprobe.d/alsa-order.conf)):
   - `options snd-usb-audio index=-2` keeps HDMI (`vc4-hdmi`) at card 0 and places USB audio capture devices at card 1+.
2. **USB Audio Mixer Initialization** ([`99-usb-audio.rules`](../external/board/tiny-openmsx/rootfs_overlay/etc/udev/rules.d/99-usb-audio.rules) + [`usb-audio-init.sh`](../external/board/tiny-openmsx/rootfs_overlay/usr/libexec/usb-audio-init.sh)):
   - On C-Media USB PnP Sound Devices (`8086:0808`), **Auto Gain Control** defaults to ON (+20 dB boost), causing severe clipping and gain pumping on cassette leader tones.
   - `usb-audio-init.sh` automatically turns `Auto Gain Control` **off**, sets `Mic Capture Switch` **on**, sets `Mic Capture Volume` to **`0%`** (0.00 dB unity gain), mutes `Mic Playback` loopback, and applies fallbacks for `Line Capture` / `Capture`.
3. **Non-Root `tiny` User Access** ([`90-tiny-openmsx-perms.rules`](../external/board/tiny-openmsx/rootfs_overlay/etc/udev/rules.d/90-tiny-openmsx-perms.rules) + [`rcS`](../external/board/tiny-openmsx/rootfs_overlay/etc/init.d/rcS)):
   - User `tiny` belongs to `audio`, `video`, `input`.
   - `/dev/shm` is mounted as `tmpfs` (`1777`) for ALSA shared memory, and `/dev/snd/*` nodes have `root:audio` `0660` permissions.

---

## 4. Why Live Audio Cassette Loading Can Still Fail

Even with the above in place, several real-world factors can break `CLOAD` / `BLOAD "CAS:",R` or turbo loaders:

1. **USB Mic-In vs Line-Out Electrical Mismatch**:
   - Most cheap USB dongles (`8086:0808`) only have a **mono electret microphone input** with ~2–5 V plug-in bias voltage and high analog sensitivity, whereas a phone/PC/tape-deck headphone out outputs line-level (~0.3–1.0 Vrms).
   - Even at `0%` mixer gain, hot input signals can clip the ADC before digital scaling, or bias voltage can interact with DC-coupled outputs.
2. **SDL2 + ALSA `dsnoop` Resampling & Callback Jitter**:
   - SDL2 opens ALSA via its default/plug/dsnoop layer rather than raw `hw:1,0`. On a single-core/constrained 512 MB Raspberry Pi Zero 2W, SDL2 audio thread scheduling + ALSA period jitter can trigger `alsaDropCount` gaps—even a single dropped 21 ms buffer mid-block corrupts ~25–50 bytes and fails loading.
3. **Crystal Clock Drift on Long Tapes**:
   - Real audio hardware crystal (`48000 Hz` ± 50–100 ppm) and openMSX `EmuTime` (host wall clock / VSync) are not phase-locked. On very long multi-minute loads, drift accumulates (~3–6 ms/min), and if `openMSX` runs slightly slower than real-time on Pi Zero 2W, `available` grows toward overrun; if faster, it drains toward underrun.
4. **Lack of Waveform Visibility**:
   - Without saving what ALSA actually captured, it is hard to tell whether a load failure came from **analog clipping/noise**, **ALSA callback drops**, **phase inversion**, or **EmuTime timing drift**.

---

## 5. Possible Next Steps to Make It Work Reliably

### Step A: Capture-to-WAV Diagnostic + Replay Isolation (Highest Priority)
- Record 10–30 seconds of live cassette audio directly on the Pi over SSH while playing a known-good tape or `msx2cas` output:
  ```sh
  arecord -D plughw:1,0 -f S16_LE -r 48000 -c 1 -d 20 /tiny-openmsx/test-tape.wav
  ```
- Inspect `/tiny-openmsx/test-tape.wav` in Audacity (check for flat-topped clipping, DC bias recovery, 1200/2400 Hz square/sine symmetry, and dropouts) and test loading that exact `.wav` file using openMSX's built-in `cassetteplayer`.
  - If the `.wav` **fails** in `cassetteplayer` → the problem is **analog/USB capture** (level, cable, mic bias, or ALSA `arecord` drops).
  - If the `.wav` **succeeds** in `cassetteplayer` → the problem is **live streaming/jitter/drift** inside `AudioInCassette` or SDL2 audio capture.
- Optionally add a diagnostic "Dump capture to `/tmp/audioin-debug.wav`" toggle in `AudioInCassette`'s ImGui panel so you can inspect the exact post-HPF buffer openMSX sees.

### Step B: Bypass SDL2 Audio with Direct `libasound` (`plughw` / `hw`) + Real-Time Thread
- Replace SDL2 capture in `AudioInCassette` with a dedicated `libasound` (`snd_pcm_open`) capture thread running at `SCHED_FIFO` (or elevated priority via `RLIMIT_RTPRIO` / helper):
  - Opens `plughw:<card>,0` directly without `dsnoop` / Pulse / SDL2 indirection.
  - Supports **96 kHz** capture when the USB ADC allows it (halving zero-crossing timing error for 4800 Hz and turbo loaders).
  - Uses larger hardware ring buffer (e.g. 8–16 periods) with smaller period size so Pi CPU spikes do not drop frames.

### Step C: Analog Signal Conditioning (Hardware)
- If `test-tape.wav` shows clipping even with `Mic Capture Volume` at `0%`:
  - Use a simple **10:1 passive resistive voltage divider** (e.g. 10 kΩ series + 1 kΩ to ground) plus a **1–10 µF non-polarized series capacitor** to block the USB dongle's mic bias voltage.
  - Or switch to a USB audio adapter with a true **Line-In** input (e.g., Behringer UCA202/UCA222 or CM106-based card) instead of a mic-only dongle.

### Step D: DSP Improvements in `AudioInCassette`
- **Adaptive / Envelope-Relative Schmitt Trigger**: Instead of a fixed integer threshold (`0..4000`), track recent peak amplitude and set hysteresis to a percentage (e.g., ±10–15% of peak) so quiet tapes and loud tapes both get clean noise rejection.
- **Optional 12–15 kHz Low-Pass Filter**: A lightweight 1st/2nd-order LPF before zero-crossing detection attenuates USB switching noise and tape hiss without affecting 1200–4800 Hz tones.
- **Peak-Hold / Derivative Mode (for Turbo)**: Some real cassette decks round off square waves into asymmetric or differentiated pulses; an optional edge/slope detector can help Stage-2 turbo loaders.

### Step E: Gentle Clock-Drift Compensation
- Keep exact 1:1 `EmuTime` during normal operation, but add an ultra-slow drift guard when `remaining` drifts far from `TARGET_FILL` during a multi-minute load (e.g., adjusting effective `sampleRate` by at most **±0.05%** = ±24 Hz at 48 kHz, which is well inside `TAPION`'s tolerance while preventing 21 s ring underruns/overruns).

### Step F: Live FSK Demodulator / Clean Square-Wave Regenerator (Standard 1200/2400 Baud)
- For standard MSX BIOS tapes (`CLOAD`, `BLOAD "CAS:",R`, `LOAD "CAS:"`):
  - A lightweight zero-crossing FSK pulse-width regenerator can classify incoming 1200/2400/4800 Hz cycles and synthesize **jitter-free, noise-free square-wave cycles** (or decode straight to a `.cas` byte stream in RAM) for openMSX, eliminating analog noise and minor tape wow/flutter altogether (while keeping raw mode as an option for custom turbo loaders).
