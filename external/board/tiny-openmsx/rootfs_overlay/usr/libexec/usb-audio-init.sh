#!/bin/sh
# Configure USB audio capture mixer controls for clean MSX cassette loading.
# On C-Media USB PnP Sound Devices (e.g. 8086:0808), Auto Gain Control defaults
# to ON (+20 dB boost), which causes clipping/pumping with cassette deck audio.

CARD="$1"
[ -n "${CARD}" ] || exit 0
command -v amixer >/dev/null 2>&1 || exit 0

# Disable Auto Gain Control if present (prevents FSK leader-tone gain pumping)
amixer -q -c "${CARD}" cset name='Auto Gain Control' off 2>/dev/null || \
    amixer -q -c "${CARD}" sset 'Auto Gain Control' off 2>/dev/null || true

# Enable Mic/Line capture at unity gain (0% = 0.00 dB on C-Media 8086:0808,
# preventing preamp clipping from cassette headphone-out) and mute loopback
amixer -q -c "${CARD}" cset name='Mic Capture Switch' on 2>/dev/null || true
amixer -q -c "${CARD}" cset name='Mic Capture Volume' 0% 2>/dev/null || true
amixer -q -c "${CARD}" cset name='Mic Playback Switch' off 2>/dev/null || true
amixer -q -c "${CARD}" cset name='Mic Playback Volume' 0% 2>/dev/null || true

# Fallbacks for other USB audio interfaces using Line or generic Capture controls
amixer -q -c "${CARD}" cset name='Line Capture Switch' on 2>/dev/null || true
amixer -q -c "${CARD}" cset name='Line Capture Volume' 50% 2>/dev/null || true
amixer -q -c "${CARD}" cset name='Capture Switch' on 2>/dev/null || true
amixer -q -c "${CARD}" cset name='Capture Volume' 50% 2>/dev/null || true
