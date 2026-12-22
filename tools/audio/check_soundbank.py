"""Objective checks on soundbank/: clipping, attack delay, silence, takes that sound alike, loop seams.

    python tools/audio/check_soundbank.py [-v]
"""
import csv
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import numpy as np
from scipy import signal

ROOT = Path(__file__).resolve().parents[2] / "soundbank"
R = 48000
LOOPS = ("bed_", "cine_", "creek")
SOFT = ("tail_", "far_", "spot_", "pack_", "focus_in", "focus_out", "tinnitus", "reveal", "warning", "clear", "explosion_far",
        "call_", "bite_", "die_", "grunt", "swipe", "climb", "gear", "knife_combat", "karambit", "butterfly", "switch", "equip", "pin", "bolt_", "walk_wood", "buy", "pickup", "card_flip")


def load(p):
    pcm = subprocess.run(["ffmpeg", "-v", "error", "-i", str(p), "-ac", "2" if p.stem.startswith(("bed_", "tail_")) else "1", "-ar", str(R), "-f", "f32le", "-"], capture_output=True, check=True).stdout
    return np.frombuffer(pcm, "<f4").reshape(-1, 2 if p.stem.startswith(("bed_", "tail_")) else 1).astype(float)


def loud(m):
    y = signal.sosfilt(signal.butter(1, 70, "highpass", fs=R, output="sos"), m)
    y = y + 0.55 * signal.sosfilt(signal.butter(1, 1700, "highpass", fs=R, output="sos"), y)
    return 10 * np.log10(np.convolve(y ** 2, np.ones(3840) / 3840).max() + 1e-12)


def look(p):
    x = load(p)
    m = x.mean(axis=1)
    X = abs(np.fft.rfft(m)) ** 2
    f = np.fft.rfftfreq(len(m), 1 / R)
    e = np.sqrt(np.convolve(m ** 2, np.ones(96) / 96)[:len(m)])
    return {"x": m, "sec": len(m) / R, "peak": 20 * np.log10(abs(x).max() + 1e-9), "full": int((abs(x) >= 0.999).sum()), "loud": loud(m),
            "attack": 1000 * np.argmax(e > e.max() * 0.25) / R, "centre": (X * f).sum() / X.sum(), "end": 20 * np.log10(abs(m[-48:]).max() + 1e-9),
            "seam": abs(x[0] - x[-1]).max(), "step": np.percentile(abs(np.diff(m)), 99.9)}


def alike(a, b):
    """1 = the same recording. Compares the waveforms at their best alignment."""
    n = 1 << int(np.ceil(np.log2(len(a) + len(b))))
    c = np.fft.irfft(np.fft.rfft(a, n) * np.conj(np.fft.rfft(b, n)), n)
    return abs(c).max() / np.sqrt((a ** 2).sum() * (b ** 2).sum())


def main():
    cues = list(csv.DictReader((ROOT / "PROVENANCE.csv").open(encoding="utf8")))
    names = [f"{c['cue']}_{i}" for c in cues for i in range(int(c["takes"]))]
    with ThreadPoolExecutor(8) as pool:
        got = dict(zip(names, pool.map(lambda n: look(ROOT / (n + ".ogg")), names)))
    bad = []
    for c in cues:
        key, takes = c["cue"], [got[f"{c['cue']}_{i}"] for i in range(int(c["takes"]))]
        looped = key.startswith(LOOPS)
        same = max([alike(a["x"], b["x"]) for i, a in enumerate(takes) for b in takes[i + 1:]] or [0])
        spread = max(t["loud"] for t in takes) - min(t["loud"] for t in takes)
        if "-v" in sys.argv:
            print(f"{key:20s} x{len(takes)} {np.mean([t['sec'] for t in takes]):5.2f}s peak {max(t['peak'] for t in takes):6.1f} loud {np.mean([t['loud'] for t in takes]):6.1f} +-{spread / 2:.1f} "
                  f"attack {max(t['attack'] for t in takes):5.1f}ms centre {np.mean([t['centre'] for t in takes]):5.0f}Hz alike {same:.2f}")
        for i, t in enumerate(takes):
            if t["full"]:
                bad.append(f"{key}_{i}: {t['full']} samples at full scale")
            if not looped and not key.startswith(SOFT) and t["attack"] > 25:
                bad.append(f"{key}_{i}: starts {t['attack']:.0f} ms late")
            if not looped and t["end"] > -36:
                bad.append(f"{key}_{i}: cut off at the end ({t['end']:.0f} dB)")
            if looped and t["seam"] > max(4 * t["step"], 0.02):
                bad.append(f"{key}_{i}: click at the loop seam ({t['seam']:.3f})")
            if t["loud"] < -60:
                bad.append(f"{key}_{i}: silent")
        if same > 0.95:
            bad.append(f"{key}: two takes are nearly the same ({same:.2f})")
        if spread > 6 and not key.startswith(("spot_",)):
            bad.append(f"{key}: takes differ by {spread:.1f} dB")
    print("\n".join(bad))
    print(f"{len(cues)} cues, {len(names)} files, {len(bad)} problems")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
