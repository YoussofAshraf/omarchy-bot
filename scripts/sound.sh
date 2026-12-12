#!/usr/bin/env bash
# Generates and plays a gentle vacuum swoosh + ascending sparkle chime via PipeWire (pw-play).
# Supports optional combo multiplier (1..5) for escalating arcade chime pitch!
# Usage: sound.sh [combo_level]

set -u
COMBO="${1:-1}"
[[ "$COMBO" =~ ^[1-5]$ ]] || COMBO=1

CACHE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/omarchy/stale-bot"
WAV="$CACHE_DIR/clean-chime-c${COMBO}.wav"
mkdir -p "$CACHE_DIR"

if [[ ! -f "$WAV" ]]; then
  python3 - "$WAV" "$COMBO" <<'PYEOF'
import math, random, struct, sys, wave

out_path = sys.argv[1]
combo = max(1, min(5, int(sys.argv[2])))
pitch_mul = 1.0 + (combo - 1) * 0.11

sr = 22050
dur = 0.44
n = int(sr * dur)
rng = random.Random(42 + combo)

samples = []
lp = 0.0
for i in range(n):
    t = i / sr
    # Part 1 (0..0.24s): soft filtered vacuum swoosh
    swoosh = 0.0
    if t < 0.24:
        env = math.sin(math.pi * (t / 0.24)) ** 1.3
        noise = rng.uniform(-1.0, 1.0)
        alpha = 0.08 + 0.25 * (t / 0.24)
        lp = lp + alpha * (noise - lp)
        hum = 0.35 * math.sin(2.0 * math.pi * (145.0 + 180.0 * (t / 0.24)) * pitch_mul * t)
        swoosh = (0.55 * lp + hum) * env * 0.36

    # Part 2 (0.16..0.44s): bright 2-note ascending sparkle chime (escalates with combo!)
    chime = 0.0
    if t >= 0.16:
        ct = t - 0.16
        cenv = math.exp(-ct * 10.5)
        f1 = 880.0 * pitch_mul
        f2 = 1318.5 * pitch_mul
        chime = (0.5 * math.sin(2.0 * math.pi * f1 * ct)
                 + 0.45 * math.sin(2.0 * math.pi * f2 * ct) * (1.0 if ct > 0.06 else 0.25)) * cenv * 0.34

    v = max(-0.95, min(0.95, swoosh + chime))
    samples.append(int(v * 32767))

with wave.open(out_path, "wb") as w:
    w.setnchannels(1)
    w.setsampwidth(2)
    w.setframerate(sr)
    w.writeframes(struct.pack("<" + "h" * len(samples), *samples))
PYEOF
fi

if command -v pw-play >/dev/null 2>&1; then
  pw-play --volume=0.45 "$WAV" >/dev/null 2>&1 &
elif command -v paplay >/dev/null 2>&1; then
  paplay "$WAV" >/dev/null 2>&1 &
fi
