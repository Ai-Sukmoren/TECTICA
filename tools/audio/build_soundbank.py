"""Builds TECTICA's soundbank: every one-shot, footstep, ambience bed and cutscene loop.

    python tools/audio/build_soundbank.py <source dir> [family ...]

Recordings are public domain (CC0); everything else is synthesised here. <source dir> holds one folder per pack, as
listed in PACKS (download pages in soundbank/CREDITS.md). Needs NumPy, SciPy and FFmpeg (libvorbis).

Each cue is layered (transient, body, weight, detail), brought to one loudness per family and written as 48 kHz Ogg
Vorbis: soundbank/<cue>_<take>.ogg. The build also writes
  scripts/audio/bank.gd        cue -> number of takes (what the game picks from)
  soundbank/PROVENANCE.csv     cue -> the recordings it was made from
Levels in the mix are set in scripts/fx/sfx.gd, not here.
"""
import csv
import re
import subprocess
import sys
import zlib
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

import numpy as np
from scipy import signal

R = 48000
TAU = 2 * np.pi
ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "soundbank"
SRC = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(".")
PACKS = ["firearm", "reload", "metalwood", "sfx1", "sfx2", "bang", "loops", "water", "breaking", "creature1",
         "creature2", "rpg", "steps1", "steps2", "monsters", "swishes", "zombies", "forest"]
# family loudness: loudest 80 ms, K-weighted, dB below full scale (peaks are held at -1.2 dB)
SHOT, HIT, VOX, LOW = -9.0, -14.0, -15.0, -20.0

rng = np.random.default_rng(0)
_used, _files, _cache = [], {}, {}


# ---------------------------------------------------------------- sources

def index():
    if not _files:
        for pack in PACKS:
            for p in sorted((SRC / pack).rglob("*")):
                if p.suffix.lower() in (".ogg", ".wav", ".flac", ".mp3") and "__MACOSX" not in p.parts:
                    _files.setdefault((pack, re.sub(r"^(sfx100v2_|bfh1_|Fantozzi-)", "", p.stem).lower()), p)
    return _files


def raw(pack, name, channels=1):
    path = index()[(pack, name.lower())]
    _used.append(f"{pack}/{path.name}")
    key = (path, channels)
    if key not in _cache:
        pcm = subprocess.run(["ffmpeg", "-v", "error", "-i", str(path), "-ac", str(channels), "-ar", str(R), "-f",
                              "f32le", "-"], capture_output=True, check=True).stdout
        x = np.frombuffer(pcm, "<f4").astype(float)
        _cache[key] = x if channels == 1 else x.reshape(-1, channels)
    return _cache[key]


def rec(ref, pitch=1.0, cut=None):
    """One recording ("pack/name"), trimmed to its onset, repitched, peak 1. cut = (from s, to s) in the file."""
    x = raw(*ref.split("/"))
    if cut:
        x = x[N(cut[0]):N(cut[1])]
    x = x - x.mean()
    x = x / max(abs(x).max(), 1e-6)
    x = x[max(0, int(np.argmax(abs(x) > 0.05)) - 96):]
    if abs(pitch - 1.0) > 1e-3:
        x = np.interp(np.arange(0, len(x) - 1, pitch), np.arange(len(x)), x)
    k = min(48, len(x))
    x = x.copy()
    x[:k] *= np.linspace(0, 1, k)
    return x


# ---------------------------------------------------------------- synthesis

def N(sec):
    return int(round(sec * R))


def t_(sec):
    return np.arange(N(sec)) / R


def filt(x, lo=None, hi=None, order=2):
    if lo:
        x = signal.sosfilt(signal.butter(order, lo, "highpass", fs=R, output="sos"), x, axis=0)
    if hi and hi < R * 0.48:
        x = signal.sosfilt(signal.butter(order, hi, "lowpass", fs=R, output="sos"), x, axis=0)
    return x


def noise(sec, lo=None, hi=None):
    n = filt(rng.standard_normal(N(sec) + 480), lo, hi)[480:]
    return n / max(n.std(), 1e-9) * 0.3


def decay(x, tau, attack=0.0):
    t = np.arange(len(x)) / R
    return x * np.exp(-t / tau) * (np.minimum(1, t / attack) if attack else 1.0)


def thump(f0, f1, tau, sec=0.35):
    """Weight: a sine that drops from f0 to f1 Hz."""
    t = t_(sec)
    f0, f1, tau = f0 * v(0.07), f1 * v(0.07), tau * v(0.12)
    return decay(np.sin(TAU * (f1 * t + (f0 - f1) * 0.022 * (1 - np.exp(-t / 0.022)))), tau, 0.0015)


def modal(freqs, tau, sec=0.6, spread=0.02):
    """A struck object: decaying partials, the higher the shorter."""
    t = t_(sec)
    return sum(np.sin(TAU * f * rng.uniform(1 - spread, 1 + spread) * t + rng.uniform(0, 1)) * np.exp(-t / (tau / (1 + i * 0.5)))
               / (1 + i * 0.6) for i, f in enumerate(freqs)) * np.minimum(1, t * 2500) * 0.5


def grains(sec, count, lo, hi, tau=0.004):
    """Sparse crackle: grit, splinters, debris, cloth."""
    out = np.zeros(N(sec))
    for _ in range(count):
        g = decay(noise(tau * 6, lo, hi), tau) * rng.uniform(0.2, 1.0)
        at = int(rng.beta(1.1, 2.4) * (len(out) - len(g)))
        out[at:at + len(g)] += g
    return out


def cloth(sec, lo=350, hi=3200):
    env = filt(abs(rng.standard_normal(N(sec))), None, 16)
    return noise(sec, lo, hi) * (env / env.max()) ** 1.6 * np.sin(np.pi * np.linspace(0, 1, N(sec))) ** 0.7


def sweep(sec, f0, f1, curve=1.0):
    u = np.linspace(0, 1, N(sec)) ** curve
    return np.sin(TAU * np.cumsum(f0 * (f1 / f0) ** u) / R)


def mix(*layers):
    """Layers are (samples, gain[, start s])."""
    n = max(len(l[0]) + int((l[2] if len(l) > 2 else 0) * R) for l in layers)
    out = np.zeros(n)
    for l in layers:
        s = int((l[2] if len(l) > 2 else 0) * R)
        out[s:s + len(l[0])] += l[0] * l[1]
    return out


def unit(x):
    return x / max(abs(x).max(), 1e-9)


def drive(x, amount):
    x = x / max(abs(x).max(), 1e-9)
    return np.tanh(x * amount) / np.tanh(amount)


def room(space, width=0.0):
    """Impulse response of a place, direct sound not included."""
    sec, tau, hi, taps = {
        "open": (2.0, 0.42, 2600, [(0.09, 0.5), (0.17, 0.6), (0.29, 0.42), (0.46, 0.3), (0.71, 0.2)]),
        "town": (1.7, 0.30, 4200, [(0.045, 0.7), (0.083, 0.8), (0.142, 0.55), (0.236, 0.45), (0.39, 0.25)]),
        "hall": (1.5, 0.27, 3800, [(0.014, 0.9), (0.027, 0.8), (0.041, 0.7), (0.068, 0.5)]),
        "cell": (0.6, 0.09, 2300, [(0.006, 0.9), (0.011, 0.8), (0.019, 0.5)]),
    }[space]
    t = t_(sec)
    ir = rng.standard_normal(len(t)) * np.exp(-t / tau) * 0.05
    ir *= np.minimum(1, t / (0.09 if space == "open" else 0.012))
    for at, g in taps:
        at *= 1 + rng.uniform(-0.09, 0.09) * (1 + width)
        n = N((0.028 if space == "open" else 0.006))   # tree lines scatter, walls slap
        ir[N(at):N(at) + n] += rng.standard_normal(n) * np.hanning(n) * g * (0.28 if space == "open" else 0.5)
    return filt(ir, 90, hi)


# ---------------------------------------------------------------- output

def loudness(x):
    """Loudest 80 ms, K-weighted (the ear hears a cue, not its average)."""
    y = x if x.ndim > 1 else x[:, None]
    y = signal.sosfilt(signal.butter(1, 70, "highpass", fs=R, output="sos"), y, axis=0)
    y = y + 0.55 * signal.sosfilt(signal.butter(1, 1700, "highpass", fs=R, output="sos"), y, axis=0)
    p = np.convolve((y ** 2).mean(axis=1), np.ones(3840) / 3840)
    return 10 * np.log10(p.max() + 1e-12)


def level(x, target, peak=0.87):
    """To `target` loudness; whatever would pass `peak` is rounded off, by at most about 5 dB."""
    g = 10 ** ((target - loudness(x)) / 20)
    g = min(g, peak * 1.8 / max(abs(x).max(), 1e-9))
    y = x * g
    knee = 0.6 * peak
    over = abs(y) > knee
    y[over] = np.sign(y[over]) * (knee + (peak - knee) * np.tanh((abs(y[over]) - knee) / (peak - knee)))
    return y


def encode(name, x, quality=6):
    ch = 1 if x.ndim == 1 else x.shape[1]
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "f32le", "-ar", str(R), "-ac", str(ch), "-i", "-",
                    "-map_metadata", "-1", "-fflags", "+bitexact", "-flags:a", "+bitexact", "-c:a", "libvorbis",
                    "-q:a", str(quality), str(OUT / (name + ".ogg"))], input=x.astype("<f4").tobytes(), check=True)


def cue(name, count, make, target=HIT, fade=0.05, lo=30):
    """Writes `count` takes of `make(i)`. Each cue has its own seed, so one can change without moving the others."""
    global rng
    rng = np.random.default_rng(zlib.crc32(name.encode()))
    _used.clear()
    for i in range(count):
        x = filt(make(i), lo)
        n = min(len(x) // 3, N(fade))
        x = level(x, target)
        ramp = np.cos(np.linspace(0, np.pi / 2, n)) ** 2
        x[-n:] *= ramp if x.ndim == 1 else ramp[:, None]
        encode(f"{name}_{i}", x)
    return name, count, sorted(set(_used))


def loop(name, x, target, seam=2.0):
    """Crossfades the tail into the head at equal power. The loop flag is set by the game."""
    n = N(seam)
    u = np.linspace(0, np.pi / 2, n)
    if x.ndim > 1:
        u = u[:, None]
    y = x[:-n].copy()
    y[:n] = y[:n] * np.sin(u) + x[-n:] * np.cos(u)
    y -= y.mean(axis=0)
    rms = 10 * np.log10(np.mean(filt(y, 60) ** 2) + 1e-12)
    y *= 10 ** ((target - rms) / 20)
    y = 0.9 * np.tanh(y / 0.9)
    encode(name + "_0", y, 5)
    return name, 1, sorted(set(_used))


def begin(name):
    global rng
    rng = np.random.default_rng(zlib.crc32(name.encode()))
    _used.clear()


def pick(items, i):
    return items[i % len(items)]


def v(amount=0.05):
    return rng.uniform(1 - amount, 1 + amount)


# ---------------------------------------------------------------- guns

# inventory id -> close recording, distant recording, pitch, weight Hz, brightness, mechanism level
GUNS = {
    "zc57": ("F_47P", "F_41P", 0.96, 92, 1.05, 0.30), "g17": ("X_39P", "X_31P", 1.03, 98, 1.0, 0.34),
    "hudson_h9": ("X_39P", "X_31P", 0.92, 84, 0.86, 0.30), "vp9": ("X_39P", "X_31P", 0.88, 80, 0.7, 0.10),
    "mgp7": ("P_30P", "P_16P", 1.14, 104, 1.2, 0.36), "gepard": ("G_31P", "G_20P", 0.97, 90, 0.9, 0.42),
    "p90": ("F_47P", "F_41P", 1.13, 112, 1.3, 0.32), "mp7_a1": ("P_30P", "P_16P", 1.05, 98, 1.08, 0.40),
    "pdr_c": ("D_32P", "D_24P", 1.08, 88, 1.12, 0.32), "aug_a1": ("D_32P", "D_24P", 0.99, 78, 1.0, 0.24),
    "aug_a4": ("D_32P", "D_24P", 0.95, 74, 1.12, 0.28), "hk33": ("D_32P", "D_24P", 0.91, 72, 0.9, 0.38),
    "akm": ("C_28P", "C_31P", 1.0, 68, 0.95, 0.40), "bren_2": ("C_28P", "D_24P", 1.09, 76, 1.05, 0.30),
    "scar_sc": ("T_27P", "T_17P", 1.07, 82, 1.1, 0.30), "honey_badger": ("T_27P", "T_17P", 0.95, 74, 0.8, 0.24),
    "as_val": ("T_27P", "T_17P", 0.86, 66, 0.7, 0.30), "uar10": ("U_14P", "U_19P", 0.95, 62, 1.0, 0.28),
    "scar_h": ("U_14P", "U_19P", 0.87, 56, 0.92, 0.34), "mcx_spear": ("E_25P", "E_18P", 1.06, 60, 1.1, 0.26),
    "marlin": ("I_22P", "I_17P", 0.96, 52, 0.92, 0.0), "l96a1": ("W_29P", "W_24P", 0.93, 46, 1.0, 0.0),
    "mosin": ("M_21P", "M_26P", 1.0, 48, 0.95, 0.0), "m700": ("B_24P", "B_16P", 1.05, 50, 1.08, 0.0),
}
SILENT = ["as_val", "honey_badger", "vp9"]   # integral suppressor: never heard without it
CLASS = {"light": ("X_31P", "G_20P", "F_41P"), "mid": ("D_24P", "C_31P", "T_17P"), "heavy": ("M_26P", "W_24P", "B_16P")}
# a cousin of each gun under it, so four takes from two or three recorded shots still differ
COUSIN = {"D_32P": "C_28P", "C_28P": "U_14P", "U_14P": "C_28P", "X_39P": "F_47P", "F_47P": "X_39P", "P_30P": "G_31P", "G_31P": "P_30P",
          "T_27P": "D_32P", "E_25P": "M_21P", "I_22P": "M_21P", "M_21P": "I_22P", "W_29P": "M_21P", "B_24P": "I_22P"}
ACTION = ["metalwood/tools_07", "metalwood/tools_11", "metalwood/misc_13", "metalwood/tools_12", "sfx2/metal_03"]


def shot_at(name, k):
    """Shot number k of a range recording, from 2 ms before it."""
    x = raw("firearm", name)
    hop = 96
    e = 20 * np.log10(abs(x[:len(x) // hop * hop]).reshape(-1, hop).max(1) + 1e-9)
    on, last = [], -10 ** 6
    for i in range(3, len(e)):
        if e[i] > e.max() - 14 and e[i] - e[i - 3] > 15 and i - last > 250:
            on.append(i * hop)
            last = i
    s = max(0, on[k % len(on)] - 96)
    return unit(filt(x[s:s + 3 * R], 45))   # some takes carry wind rumble


def gun(gid, i, soft):
    near, _, pitch, hz, bright, action = GUNS[gid]
    pitch *= v(0.03)
    x = shot_at(near, i)
    x = np.interp(np.arange(0, len(x) - 1, pitch), np.arange(len(x)), x)
    big = (80 - min(hz, 80)) / 34            # 0 for a pistol, 1 for a full rifle round
    x = x[:N((0.34 if soft else 0.42) + 0.36 * big)]
    act = unit(filt(rec(ACTION[(i + zlib.crc32(gid.encode())) % len(ACTION)], v(0.05) * 0.9), 900, 7500)[:N(0.12)])
    if soft:   # gas and mechanism: the blast stays in the can
        return mix((unit(decay(filt(x, 90, 1300, 3), 0.055 * v(0.15))), 0.75), (unit(decay(noise(0.2, 1500, 6200), 0.030 * v(0.2), 0.002)), 0.24 * v(0.2)),
                   (thump(hz * 1.7, hz, 0.04, 0.25), 0.13), (act, 0.14 + 0.45 * action, 0.022 + 0.008 * rng.random()))
    return mix((unit(decay(filt(x, 1500), 0.030 * v(0.15))), 0.60 * bright * v(0.15)), (drive(decay(filt(x, 100, 3200), 0.075 + 0.05 * big), 2.8 * v(0.1)), 0.62),
               (unit(decay(filt(shot_at(COUSIN[near], i), 80), 0.10 + 0.12 * big)), 0.12 + 0.13 * i), (thump(hz * 2.3, hz, 0.030 + 0.030 * big), 0.17 + 0.10 * big), (act, 0.36 * action, 0.026 + 0.008 * rng.random()))


def guns():
    for gid in GUNS:
        if gid not in SILENT:
            yield cue, (gid, 4, lambda i, g=gid: gun(g, i, False), SHOT)
        yield cue, (gid + "_soft", 3, lambda i, g=gid: gun(g, i, True), HIT)


def tails():
    """What the place answers: played under the shot, so a gun sounds different in the woods, a street or a hall."""
    def tail(cls, space, i):
        x = decay(shot_at(CLASS[cls][i], i), 0.16)
        out = []
        for side in range(2):
            y = signal.fftconvolve(x, room(space, side * 0.2))
            y = filt(y, 130 if space in ("hall", "cell") else 95, 5200)
            y[:N(0.02)] *= np.linspace(0, 1, N(0.02))
            out.append(y)
        n = N({"open": 2.1, "town": 1.7, "hall": 1.45, "cell": 0.6}[space] * {"light": 0.8, "mid": 0.92, "heavy": 1.0}[cls])
        y = np.stack(out, 1)[:n]
        return y * (np.cos(np.linspace(0, np.pi / 2, len(y))) ** 1.5)[:, None]

    def far(cls, i):
        x = decay(shot_at(CLASS[cls][i], i + 1), 0.22)
        ir = room("open")
        ir[:N(0.004)] += decay(noise(0.004), 0.0015) * 1.5
        return mix((filt(signal.fftconvolve(x, ir), 70, 1500), 1.0), (filt(x, 80, 900), 0.55 * np.abs(ir).sum() ** 0.5))[:N(1.7)]
    for cls in CLASS:
        for space in ("open", "town", "hall", "cell"):
            yield cue, (f"tail_{cls}_{space}", 3, lambda i, c=cls, s=space: tail(c, s, i), LOW, 0.2)
        yield cue, (f"far_{cls}", 3, lambda i, c=cls: far(c, i), HIT, 0.4)


# magazine and bolt work, by weight of gun: pitch, latch pitch, thud Hz
HANDS = {"pistol": (1.22, 1.15, 190), "smg": (1.10, 1.05, 165), "rifle": (1.0, 1.0, 140), "heavy": (0.88, 0.9, 112), "bolt": (0.94, 0.95, 125)}
OUT_CUT = [("reload/assaultriflereload1_0", (0.225, 0.50)), ("reload/gunreload1", (0.07, 0.36)), ("reload/gunreload1", (0.12, 0.40))]
IN_CUT = [("reload/assaultriflereload1_0", (1.00, 1.19)), ("reload/gunreload1", (0.64, 0.92)), ("reload/gunreload1", (0.64, 0.92))]
RACK_CUT = [("reload/assaultriflereload1_0", (1.185, 1.55)), ("reload/gunreload1", (1.25, 1.578)), ("reload/shotguncock_0", (0.0, 0.47))]
LATCH = ["sfx2/switch_01", "sfx2/switch_02", "metalwood/tools_07", "metalwood/tools_12"]


def hands():
    def work(cuts, i, p, latch, hz, latch_at, weight):
        ref, cut = cuts[i]
        body = filt(rec(ref, p * (1 + 0.035 * (i - 1)), cut), 110, 11000)
        return mix((body, 0.8), (filt(rec(LATCH[(i * 2 + int(hz)) % 4], latch * v(0.04)), 700, 8500)[:N(0.09)], 0.34, latch_at),
                   (decay(filt(rec("sfx1/door_close_03"), 60, 500), 0.05), weight, latch_at), (thump(hz * 1.6, hz, 0.03, 0.15), weight, latch_at))
    for cls, (p, latch, hz) in HANDS.items():
        yield cue, (f"mag_out_{cls}", 3, lambda i, a=(p, latch, hz): work(OUT_CUT, i, *a, 0.0, 0.10))
        yield cue, (f"mag_in_{cls}", 3, lambda i, a=(p, latch, hz): work(IN_CUT, i, *a, 0.018, 0.34))
        yield cue, (f"bolt_{cls}", 3, lambda i, a=(p, latch, hz): work(RACK_CUT, i, *a, 0.10, 0.20))
    pull = [("reload/shotguncock_0", (0.0, 0.22)), ("reload/gunreload1", (1.25, 1.42)), ("reload/assaultriflereload1_0", (1.185, 1.36))]
    push = [("reload/shotguncock_0", (0.2, 0.47)), ("reload/gunreload1", (1.40, 1.578)), ("reload/assaultriflereload1_0", (1.34, 1.55))]
    yield cue, ("bolt_open", 3, lambda i: work(pull, i, 0.96, 0.9, 130, 0.0, 0.12))
    yield cue, ("bolt_close", 3, lambda i: work(push, i, 0.92, 0.85, 115, 0.03, 0.34))
    yield cue, ("dry", 3, lambda i: mix((filt(rec(pick(LATCH, i), 1.12 * v()), 500, 9000)[:N(0.08)], 0.7), (modal([2350, 3900], 0.012, 0.08), 0.18)))
    yield cue, ("switch", 4, lambda i: mix((cloth(0.2), 0.7), (filt(rec(pick(["metalwood/keys_03", "metalwood/keys_02", "sfx1/tools_02", "metalwood/tools_05"], i), 0.9), 500, 5500), 0.22, 0.03)))
    yield cue, ("equip", 4, lambda i: mix((cloth(0.24), 0.55), (filt(rec(pick(["metalwood/tools_08", "metalwood/tools_09", "metalwood/misc_11", "metalwood/misc_14"], i), 0.84 * v()), 200, 6500), 0.42, 0.025),
                                       (thump(210, 130, 0.035, 0.18), 0.30, 0.03)))
    yield cue, ("pin", 2, lambda i: mix((filt(rec("metalwood/keys_01", 1.1 * v()), 900, 11000), 0.5), (modal([3100, 4720, 6900], 0.09, 0.4), 0.2, 0.05)))
    yield cue, ("bounce", 4, lambda i: mix((filt(rec(pick(["metalwood/metal_hit_01", "sfx1/metal_03", "breaking/metal_hit_05", "metalwood/metal_hit_03"], i), 1.15 * v()), 150, 6500), 0.7), (thump(260, 150, 0.03, 0.2), 0.35)))
    yield cue, ("mag_drop", 3, lambda i: mix((filt(rec(pick(["breaking/hit_08", "sfx2/hit_02", "breaking/misc_03"], i), 1.25 * v()), 160, 6000), 0.7), (filt(rec("metalwood/tools_05", 0.8), 400, 5000), 0.18, 0.05)))
    brass = [2870, 4310, 6120, 8050]
    yield cue, ("casing_hard", 6, lambda i: mix((modal([f * (0.9 + 0.05 * i) for f in brass], 0.05, 0.5, 0.03), 0.6), (modal([f * (0.92 + 0.05 * i) for f in brass], 0.035, 0.3, 0.03), 0.34, 0.075 + 0.018 * rng.random()),
                                             (modal([f * 0.95 for f in brass], 0.025, 0.2), 0.15, 0.15 + 0.03 * rng.random()), (decay(noise(0.02, 2500), 0.002), 0.25)))
    yield cue, ("casing_soft", 4, lambda i: mix((filt(modal(brass, 0.02, 0.2, 0.05), None, 4200), 0.5), (grains(0.16, 9, 700, 4500), 0.6)))
    yield cue, ("launcher", 2, lambda i: mix((drive(filt(rec(pick(["bang/cannon_02", "bang/bang_09"], i), 1.1), 50, 2400), 2.0), 0.75), (thump(190, 58, 0.11, 0.6), 0.8), (decay(noise(0.4, 500, 3000), 0.07, 0.004), 0.3)), SHOT - 2)


# ---------------------------------------------------------------- movement

STONE = [f"steps2/stone{s}{n}" for n in (1, 2, 3) for s in "LR"]
SAND = [f"steps2/sand{s}{n}" for n in (1, 2, 3) for s in "LR"]
LEAF = [("steps1/leaves01", (0, 0.21)), ("steps1/leaves01", (0.2, 0.39)), ("steps1/leaves02", (0, 0.3)), ("steps1/gravel", (0.05, 0.27)),
        ("steps1/gravel", (0.26, 0.6)), ("steps1/mud02", (0, 0.26))]
WOOD = ["steps1/wood01", "steps1/wood02", "steps1/wood03", "sfx2/footstep_wood_03", "sfx2/footstep_wood_04", "sfx2/footstep_wood_01"]


def step(ground, run, i):
    p = v(0.05) * (0.94 if run else 1.0)
    hard = 1.0 if run else 0.55
    sole = filt(rec(STONE[(i * 5 + run) % 6], p), 180, 6500 if run else 4200)
    heel = lambda hz, tau: decay(noise(0.2, hz * 0.5, hz * 1.6), tau, 0.003)
    if ground == "dirt":
        ref, cut = LEAF[i % 6]
        return mix((filt(rec(ref, p, cut), 160, 8500), 0.62), (filt(rec(SAND[(i + 2) % 6], p * 0.9), 220, 4200), 0.20 + 0.14 * run),
                   (heel(80, 0.045), 0.75 * hard), (grains(0.22, 10 + 8 * run, 900, 6000), 0.35))
    if ground == "stone":
        return mix((sole, 0.75), (heel(115, 0.03), 0.62 * hard), (filt(rec(SAND[i % 6], 1.1), 1800, 7000), 0.07))
    if ground == "wood":
        x = mix((filt(rec(WOOD[i % 6], p), 60, 5000), 0.85), (sole, 0.16), (modal([148, 236, 371], 0.05, 0.25, 0.08), 0.36 * hard))
        return mix((x, 1.0), (filt(rec(pick(["metalwood/wood_squeak_01", "metalwood/wood_squeak_02"], i), 0.72), 400, 2600), 0.05, 0.05)) if i % 3 == 2 else x
    if ground == "metal":
        ring = filt(rec(pick(["breaking/metal_hit_05", "sfx1/metal_03", "metalwood/metal_hit_03"], i), 0.9 * p), 120, 3600)
        return mix((sole, 0.6), (decay(ring, 0.09), 0.30 + 0.12 * run), (modal([196, 343, 611, 1040], 0.10, 0.4, 0.05), 0.26 * hard), (heel(120, 0.03), 0.4))
    # carpet over concrete
    return mix((filt(sole, None, 900), 0.8), (heel(95, 0.04), 0.8 * hard), (cloth(0.16, 700, 3600), 0.16))


def moves():
    for ground in ("dirt", "stone", "wood", "metal", "carpet"):
        yield cue, (f"walk_{ground}", 6, lambda i, g=ground: step(g, 0, i))
        yield cue, (f"run_{ground}", 6, lambda i, g=ground: step(g, 1, i))
        yield cue, (f"land_{ground}", 3, lambda i, g=ground: mix((step(g, 1, i), 0.8), (step(g, 1, i + 3), 0.6, 0.035), (thump(130, 52, 0.07), 0.62),
                                                                (cloth(0.3), 0.3), (filt(rec("metalwood/keys_03", 0.8), 500, 4500), 0.10, 0.04)))
    yield cue, ("splash_step", 6, lambda i: mix((filt(rec(pick(["sfx2/footstep_wet_01", "sfx2/footstep_wet_02", "sfx2/footstep_wet_03"], i), 0.92 * v()), 200, 9000), 0.4),
                                              (filt(rec(pick(["water/splash_02", "water/splash_10", "water/splash_09", "water/splash_13", "water/splash_08", "water/splash_14"], i), 0.85 * v()), 120, 6500)[:N(0.5)], 0.55), (thump(150, 70, 0.04), 0.25)), HIT, 0.12)
    yield cue, ("gear", 6, lambda i: mix((cloth(0.2, 450, 3000), 0.8), (filt(rec(pick(["metalwood/keys_02", "metalwood/keys_03", "metalwood/tools_05", "sfx1/tools_02"], i), 0.8 * v()), 700, 5000)[:N(0.16)], 0.12, 0.02)))
    yield cue, ("climb", 4, lambda i: mix((cloth(0.42, 300, 2600), 0.7), (decay(filt(rec(STONE[i]), 100, 1400), 0.05), 0.45, 0.03), (filt(rec("metalwood/keys_03", 0.75 * v()), 600, 4200), 0.13, 0.12)))
    yield cue, ("stomp", 4, lambda i: mix((filt(rec("creature2/stomp_01", v(0.1)), 35, 900), 0.45), (thump(105, 45, 0.07, 0.5), 0.45), (grains(0.3, 14, 400, 3500), 0.6), (filt(rec(pick(["breaking/hit_06", "breaking/hit_07"], i), 0.8), 60, 1800), 0.35)))
    yield cue, ("heartbeat", 1, lambda i: mix((thump(74, 44, 0.055), 1.0), (thump(66, 40, 0.05), 0.66, 0.19), (decay(noise(0.1, 60, 260), 0.03, 0.005), 0.3)), HIT, 0.1, 25)


# ---------------------------------------------------------------- impacts and damage

def impacts():
    rock = ["breaking/rock_hit_01", "breaking/rock_falling_04", "breaking/rock_falling_08", "rpg/item_stone_02", "breaking/rock_falling_07"]
    steel = ["metalwood/metal_hit_04", "metalwood/metal_hit_01", "breaking/metal_hit_06", "breaking/metal_hit_01", "metalwood/metal_hit_05"]
    plank = ["metalwood/wood_hit_04", "metalwood/wood_hit_03", "breaking/wood_breaking_04", "metalwood/wood_hit_06", "metalwood/wood_hit_01"]
    crack = ["metalwood/wood_cracking_04", "metalwood/wood_cracking_02", "metalwood/wood_cracking_03"]
    snap = lambda: decay(noise(0.03, 1800), 0.0025)
    yield cue, ("strike_stone", 5, lambda i: mix((filt(rec(pick(rock, i), v()), 250, 9500), 0.62), (snap(), 0.6), (thump(240, 120, 0.018, 0.12), 0.4), (grains(0.38, 22, 1500, 8000, 0.003), 0.5)))
    yield cue, ("strike_metal", 5, lambda i: mix((filt(rec(pick(steel, i), 0.92 * v()), 250, 10000), 0.6), (snap(), 0.45), (modal([620 + 70 * i, 1390, 2480, 3910], 0.12, 0.5), 0.26)))
    yield cue, ("strike_wood", 5, lambda i: mix((filt(rec(pick(plank, i), v()), 120, 7000), 0.65), (filt(rec(pick(crack, i), v()), 700, 9000), 0.30, 0.006), (snap(), 0.3), (thump(230, 140, 0.025, 0.12), 0.35)))
    yield cue, ("strike_dirt", 5, lambda i: mix((filt(rec(SAND[i], 0.82 * v()), 140, 3800), 0.45), (decay(noise(0.12, 70, 420), 0.028, 0.001), 0.9), (grains(0.4, 20, 500, 4200), 0.55)))
    yield cue, ("ricochet", 5, lambda i: mix((sweep(0.42, 3300 * v(0.15), 1250 * v(0.15), 0.7) * (0.6 + 0.4 * np.sin(TAU * 34 * v(0.2) * t_(0.42))) * np.exp(-t_(0.42) / 0.12), 0.5),
                                           (decay(noise(0.3, 2200, 7500), 0.06), 0.22), (filt(rec(pick(steel, i), 1.1), 900), 0.22)))
    yield cue, ("pass", 5, lambda i: mix((decay(noise(0.02, 1500), 0.0016), 0.9), (noise(0.24, 700, 5200) * np.exp(-((t_(0.24) - 0.055) / 0.04) ** 2), 0.55),
                                       (sweep(0.24, 1900 * v(0.1), 720, 0.6) * np.exp(-((t_(0.24) - 0.05) / 0.045) ** 2), 0.16)))
    yield cue, ("hit", 5, lambda i: mix((filt(rec(pick(["breaking/hit_07", "breaking/hit_02", "sfx2/hit_02", "breaking/hit_08", "breaking/wood_hit_02"], i), 1.15 * v()), 60, 2400)[:N(0.25)], 0.7),
                                      (filt(rec(pick(["creature2/slime_07", "creature2/slime_03", "creature2/slime_02"], i), 1.1 * v()), 250, 3200)[:N(0.22)], 0.26, 0.004), (decay(noise(0.03, 900, 6000), 0.004), 0.4)))
    yield cue, ("helmet_ping", 3, lambda i: mix((modal([1180 * v(), 1915, 3240, 4870], 0.14, 0.5), 0.55), (filt(rec(pick(steel, i), 1.2), 800, 9000), 0.35), (thump(320, 210, 0.02, 0.1), 0.3)))
    yield cue, ("knife_hit", 4, lambda i: mix((filt(rec(pick(["breaking/hit_07", "breaking/hit_08"], i), 1.3 * v()), 90, 2200)[:N(0.2)], 0.55), (filt(rec(pick(["creature2/slime_07", "creature2/slime_03", "water/slime_02", "water/slime_07"], i), v()), 300, 4500)[:N(0.3)], 0.42, 0.008), (decay(noise(0.05, 2500, 9000), 0.01), 0.22)))
    for k, (edge, whoosh, hz) in {"knife_combat": ("rpg/blade_01", 1.0, 1.0), "karambit": ("rpg/blade_02", 1.18, 1.25), "butterfly": ("rpg/blade_03", 1.34, 1.1)}.items():
        yield cue, (k, 4, lambda i, e=edge, w=whoosh, h=hz: mix((filt(rec(f"swishes/swish-{[10, 9, 11, 1][i]}", w * v()), 150), 0.6), (noise(0.2, 900 * h, 5200 * h) * np.exp(-((t_(0.2) - 0.07) / 0.035) ** 2), 0.5),
                                                             (filt(rec(e, h * v()), 2600, 11000), 0.13 if k != "butterfly" else 0.2, 0.03)))
    yield cue, ("swipe", 5, lambda i: mix((filt(rec(f"swishes/swish-{[7, 9, 3, 4, 8][i]}", 0.86 * v()), 70), 0.7), (noise(0.3, 260, 1900) * np.exp(-((t_(0.3) - 0.10) / 0.055) ** 2), 0.55)))
    # props giving way: the break, its weight, then the pieces
    yield cue, ("break_wood", 4, lambda i: mix((filt(rec(["breaking/wood_breaking_03", "metalwood/wood_breaking_01", "breaking/wood_breaking_04", "metalwood/wood_breaking_02"][i], 0.86 * v()), 90), 0.7), (filt(rec(f"metalwood/wood_falling_0{i + 1}", 0.92), 90, 7000), 0.5, 0.11), (thump(170, 80, 0.05), 0.5)), -12.0, 0.15)
    yield cue, ("break_sand", 3, lambda i: mix((decay(noise(0.6, 60, 700), 0.12, 0.004), 0.8), (filt(rec(SAND[i], 0.6), 150, 3500), 0.5), (filt(rec(f"rpg/stones_0{i + 1}", 0.75), 200, 4200)[:N(0.8)], 0.30, 0.08), (thump(120, 58, 0.09), 0.6)), -12.0, 0.2)
    yield cue, ("break_hard", 4, lambda i: mix((filt(rec(["breaking/rock_breaking_01", "breaking/rock_breaking_03", "breaking/breaking_01", "breaking/rock_breaking_02"][i], 0.85 * v()), 70), 0.7), (filt(rec(["breaking/rock_falling_01", "breaking/rock_falling_03", "breaking/falling_05", "breaking/rock_falling_09"][i], 0.9), 120, 8000), 0.45, 0.13), (thump(150, 55, 0.07), 0.34)), -11.0, 0.2)
    yield cue, ("explosion", 3, lambda i: mix((drive(filt(rec(["bang/cannon_01", "bang/bang_06", "bang/cannon_04"][i], 0.78), 35), 3.0), 0.75), (drive(thump(125, 36, 0.24, 1.6), 1.6), 0.55), (decay(noise(0.10, 1200), 0.014), 0.8),
                                            (decay(filt(raw("sfx2", "thunder_01")[N(1.1):N(3.7)], 30, 700), 0.8), 0.7), (filt(rec(["breaking/rock_falling_01", "breaking/rock_falling_03", "breaking/falling_05"][i], 0.7), 250, 6000), 0.20, 0.30), (grains(1.5, 40, 700, 5000, 0.006), 0.22, 0.25)), -7.0, 0.7, 24)
    yield cue, ("explosion_far", 2, lambda i: mix((filt(signal.fftconvolve(decay(rec(["bang/cannon_01", "bang/bang_06"][i], 0.6), 0.4), room("open")), 30, 600), 0.5), (thump(80, 30, 0.4, 1.8), 0.5), (decay(filt(raw("sfx2", "thunder_01")[N(1.0):N(4.2)], 28, 380), 1.0), 0.9)), -12.0, 0.9, 24)
    yield cue, ("flashbang", 2, lambda i: mix((drive(filt(rec(["bang/shot_01", "bang/bang_02"][i], 1.1), 90), 3.2), 0.8), (decay(noise(0.5, 1500), 0.035), 0.75), (thump(210, 70, 0.06), 0.55), (filt(signal.fftconvolve(decay(noise(0.1, 400), 0.02), room("hall")), 300, 6000)[:R], 0.5)), -7.5, 0.35)
    ring = lambda sec, tau: sum(np.sin(TAU * f * t_(sec) + 0.4 * np.sin(TAU * 0.7 * t_(sec))) * g for f, g in ((3520, 1), (3547, 0.6), (5270, 0.22))) * np.minimum(1, t_(sec) * 9) * np.exp(-t_(sec) / tau)
    yield cue, ("tinnitus", 1, lambda i: ring(3.6, 1.15), -20.0, 0.6)


# ---------------------------------------------------------------- creatures

# kind: recordings, pitch, low cut, high cut, drive, growl (sub-octave) level, length
CREATURES = {
    "walker": (["zombies/zombie-14", "zombies/zombie-20", "zombies/zombie-2", "zombies/zombie-21", "zombies/zombie-1"], 0.92, 80, 4200, 1.4, 0.10),
    "runner": (["zombies/zombie-9", "zombies/zombie-12", "zombies/zombie-19", "zombies/zombie-13", "zombies/zombie-11"], 1.16, 170, 7000, 2.0, 0.0),
    "brute": (["zombies/zombie-17", "zombies/zombie-18", "zombies/zombie-15", "zombies/zombie-4"], 0.70, 45, 3000, 2.0, 0.45),
    "armored": (["zombies/zombie-22", "zombies/zombie-6", "zombies/zombie-23", "zombies/zombie-8"], 0.86, 130, 2600, 2.2, 0.15),
    "berserker": (["creature1/scream_02", "zombies/zombie-12", "creature1/scream_01", "zombies/zombie-9"], 0.90, 130, 7500, 3.0, 0.25),
    "crawler": (["creature2/breath_02", "creature1/breath", "zombies/zombie-24", "creature2/monster_10"], 0.92, 220, 6500, 1.8, 0.0),
    "dog": (["creature1/barking_02", "creature1/barking_01", "monsters/monster-14", "monsters/monster-16"], 0.82, 100, 6500, 1.8, 0.22),
    "bat": (["creature2/alien_12", "creature1/alien_02", "creature1/alien_04", "creature2/bug_10"], 1.35, 900, 12000, 1.2, 0.0),
    "bloater": (["creature1/burble_01", "zombies/zombie-5", "creature1/burp_02", "zombies/zombie-3"], 0.72, 50, 3400, 1.5, 0.35),
    "boss": (["creature2/roar_06", "creature1/roar_02", "rpg/creature_roar_03", "zombies/zombie-18"], 0.66, 32, 3600, 2.4, 0.6),
}


def voice(kind, i, urgent):
    refs, p, lo, hi, amount, sub = CREATURES[kind]
    x = rec(refs[(i + 2 * urgent) % len(refs)], p * v(0.04) * (1.10 if urgent else 1.0))
    if urgent:
        x = x[:N(0.75)]
        x = decay(x, 0.32, 0.004)
    x = drive(filt(x, lo, hi), amount * (1.35 if urgent else 1.0))
    layers = [(x, 0.8)]
    if sub:   # same throat an octave down, plus chest
        env = filt(abs(x), None, 22)
        low = np.interp(np.arange(0, len(x) - 1, 0.5), np.arange(len(x)), x)[:len(x)]
        layers += [(filt(low, 30, 420), sub), (noise(len(x) / R, 45, 210)[:len(x)] * env[:len(x)], sub * 1.6)]
    if kind == "armored":   # through the plate
        layers.append((signal.fftconvolve(x, modal([410, 730, 1160, 1870], 0.03, 0.12))[:len(x)] * 0.02, 0.9))
    if kind in ("bloater", "crawler"):
        wet = rec(pick(["water/slime_05", "creature2/slime_04", "creature1/burble_02", "creature2/slime_08"], i), 0.8)
        layers.append((filt(wet, 200, 3800), 0.22, 0.05))
    if kind == "walker":   # breath behind the voice
        layers.append((noise(len(x) / R, 500, 2600)[:len(x)] * filt(abs(x), None, 12)[:len(x)], 0.7))
    return mix(*layers)


def creatures():
    for kind in CREATURES:
        yield cue, (f"call_{kind}", 5 if kind in ("walker", "runner") else 4, lambda i, k=kind: voice(k, i, 0), VOX, 0.12)
        yield cue, (f"bite_{kind}", 3, lambda i, k=kind: voice(k, i, 1), VOX, 0.1)
    fall = lambda refs, p, i: decay(drive(filt(np.interp(np.cumsum(np.linspace(p, p * 0.72, N(0.8))), np.arange(len(rec(pick(refs, i)))), rec(pick(refs, i)), right=0), 70, 5200), 1.6), 0.4)
    yield cue, ("die_small", 4, lambda i: fall(["creature2/die_02", "zombies/zombie-11", "zombies/zombie-13", "creature2/die_01"], 1.0, i), VOX, 0.15)
    yield cue, ("die_big", 3, lambda i: mix((fall(["zombies/zombie-17", "creature2/die_03", "zombies/zombie-18"], 0.72, i), 0.8), (thump(90, 38, 0.2, 0.7), 0.3)), VOX, 0.2)
    yield cue, ("grunt", 3, lambda i: filt(rec(pick(["creature2/human_06", "creature1/hurt_05", "creature1/cough_02"], i), 0.9), 110, 3200), VOX)


# ---------------------------------------------------------------- interface

D4, F4, A4, C5, D5, F5, A5, D6 = 293.66, 349.23, 440.0, 523.25, 587.33, 698.46, 880.0, 1174.66


def note(hz, tau, sec=None):
    """Muted mallet on metal: the voice every menu sound shares, in the key of the score (D minor)."""
    t = t_(sec or tau * 6)
    x = np.sin(TAU * hz * t + 0.9 * np.exp(-t / (tau * 0.25)) * np.sin(TAU * hz * 2.0 * t))
    return (x + 0.16 * np.sin(TAU * hz * 2.76 * t) * np.exp(-t / (tau * 0.3))) * np.exp(-t / tau) * np.minimum(1, t / 0.002)


def click(p=1.0, hi=7000):
    return filt(rec("sfx2/switch_02", p), 500, hi)[:N(0.06)]


def ui():
    air = lambda sec, tau: decay(noise(sec, 1800, 8000), tau, 0.003)
    yield cue, ("focus", 4, lambda i: mix((filt(rec(["sfx2/switch_02", "sfx2/switch_01"][i % 2], 1.35 * v(0.08)), 500, 6000)[:N(0.05)], 0.5), (note(A4 * v(0.02), 0.014 * v(0.2)), 0.2)), LOW)
    yield cue, ("accept", 1, lambda i: mix((click(1.0), 0.55), (note(D5, 0.05), 0.34, 0.006), (note(A5, 0.07), 0.24, 0.045)), LOW)
    yield cue, ("back", 1, lambda i: mix((click(0.86, 5000), 0.55), (note(A4, 0.045), 0.32, 0.004), (note(D4, 0.06), 0.3, 0.045)), LOW)
    yield cue, ("deny", 1, lambda i: mix((click(0.7, 3500), 0.5), (filt(note(F4 / 2, 0.055), None, 1500), 0.6, 0.004), (filt(note(F4 / 2 * 0.944, 0.07), None, 1500), 0.6, 0.085)), LOW)
    yield cue, ("buy", 1, lambda i: mix((filt(rec("metalwood/lock_open_01", 1.1), 400, 7500)[:N(0.35)], 0.34), (note(D5, 0.08), 0.3, 0.03), (note(F5, 0.08), 0.26, 0.09), (note(A5, 0.14), 0.28, 0.15)), LOW)
    yield cue, ("pickup", 3, lambda i: mix((cloth(0.22), 0.6), (filt(rec(["metalwood/tools_08", "metalwood/keys_02", "metalwood/tools_05"][i], 0.9), 400, 6000)[:N(0.25)], 0.34, 0.03), (note(D5, 0.05), 0.12, 0.09), (note(A5, 0.07), 0.10, 0.13)), LOW)
    # combat confirms: short, dry, above the guns' energy
    yield cue, ("hitmarker", 4, lambda i: mix((filt(rec(["metalwood/tools_07", "sfx2/metal_hit_02", "metalwood/tools_11", "sfx2/hit_03"][i], 1.25), 1800, 9500)[:N(0.045)], 0.55), (note(2350 * v(0.012), 0.011), 0.30), (decay(noise(0.02, 2500), 0.002), 0.35)), LOW, 0.012)
    yield cue, ("kill", 3, lambda i: mix((filt(rec("metalwood/tools_07", 0.85 * v(0.02)), 700, 8000)[:N(0.07)], 0.45), (thump(180, 88, 0.04, 0.2), 0.28), (note(D5, 0.085), 0.30, 0.008), (note(A5, 0.13), 0.27, 0.062)), LOW)
    yield cue, ("headshot", 3, lambda i: mix((filt(rec(["metalwood/metal_hit_05", "metalwood/metal_hit_02", "breaking/metal_hit_01"][i], 1.15), 1500, 11000)[:N(0.2)], 0.36), (decay(noise(0.03, 3000), 0.0025), 0.6), (note(D6 * 1.4983, 0.075), 0.17, 0.004), (thump(260, 140, 0.02, 0.1), 0.35)), LOW)
    # wave calls: brass-like fifths over a low drum
    def horn(notes, gap, tau, up):
        parts = [(thump(96, 47, 0.16, 0.8), 0.55), (filt(rec("sfx2/thunder_01")[:N(1.6)], 40, 260), 0.25)]
        for k, hz in enumerate(notes):
            t = t_(tau * 4)
            saw = sum(np.sin(TAU * hz * d * h * t) / h for h in range(1, 9) for d in (1.0, 1.004))
            env = np.minimum(1, t / (0.05 if up else 0.03)) * np.exp(-t / tau)
            parts.append((filt(saw * env, 90, 700 + 900 * up), 0.13, k * gap))
        return mix(*parts)
    yield cue, ("warning", 1, lambda i: horn([D4 / 2, A4 / 2, D4 / 2 * 1.0595 * 2], 0.24, 0.42, 0), LOW + 2, 0.4)
    yield cue, ("clear", 1, lambda i: mix((horn([D4 / 2, A4 / 2, D4], 0.13, 0.40, 1), 0.9), (note(D5, 0.4), 0.16, 0.39), (note(A5, 0.5), 0.12, 0.45)), LOW + 2, 0.4)
    # supply packs
    yield cue, ("card_flip", 3, lambda i: mix((filt(rec(["sfx1/paper_01", "rpg/book_01", "sfx1/paper_02"][i], 1.5), 700, 9000)[:N(0.14)], 0.5), (click(1.2), 0.4, 0.07)), LOW)
    yield cue, ("pack_tear", 2, lambda i: mix((filt(rec(["sfx1/paper_04", "sfx1/paper_03"][i], 1.1), 900), 0.5), (grains(0.55, 90, 2500, 11000, 0.002) * np.linspace(0.4, 1.2, N(0.55)), 0.8)), LOW)
    yield cue, ("pack_riser", 1, lambda i: mix((noise(1.36, 300, 6000) * np.linspace(0, 1, N(1.36)) ** 2.4, 0.7), (sweep(1.36, 146.8, 587.3, 1.6) * np.linspace(0, 1, N(1.36)) ** 2, 0.22), (sweep(1.36, 220.0, 880.0, 1.6) * np.linspace(0, 1, N(1.36)) ** 2, 0.14)), LOW, 0.02)
    yield cue, ("pack_burst", 1, lambda i: mix((thump(140, 45, 0.2, 1.0), 0.8), (decay(noise(0.9, 400, 7000), 0.12, 0.002), 0.5), *[(note(h, 0.3), 0.11, 0.03 * k) for k, h in enumerate((D5, F5, A5, D6))]), LOW + 3, 0.3)
    scale = [D4, A4, D5, F5, A5, D6]
    for r in range(6):   # rarer: more notes, longer, with a swell under them
        def reveal(i, r=r):
            parts = [(click(1.0 + 0.05 * r), 0.3)] + [(note(scale[k], 0.10 + 0.05 * r), 0.24, 0.07 * k) for k in range(r + 1)]
            if r >= 3:
                sec = 0.9 + 0.25 * r
                parts.append((sum(np.sin(TAU * h * t_(sec)) for h in (D4 / 2, A4 / 2, D4)) * np.sin(np.pi * np.linspace(0, 1, N(sec))) ** 2, 0.05 * (r - 1)))
            if r == 5:
                parts += [(air(1.2, 0.4), 0.10, 0.4), (note(D6 * 1.5, 0.5), 0.10, 0.5)]
            return mix(*parts)
        yield cue, (f"reveal_{r}", 1, reveal, LOW + 0.6 * r, 0.2)
    # bullet time: the world drops away, then rushes back
    yield cue, ("focus_in", 1, lambda i: mix((noise(0.95, 120, 3000) * np.linspace(1, 0, N(0.95)) ** 1.5 * np.minimum(1, t_(0.95) / 0.05), 0.5), (sweep(0.95, 150, 38, 0.5) * np.exp(-t_(0.95) / 0.35), 0.9), (thump(80, 40, 0.09), 0.7, 0.02)), HIT, 0.2, 24)
    yield cue, ("focus_out", 1, lambda i: mix((noise(0.45, 300, 6500) * np.linspace(0, 1, N(0.45)) ** 2, 0.6), (sweep(0.45, 48, 150) * np.linspace(0, 1, N(0.45)), 0.5), (thump(150, 80, 0.05), 0.5, 0.42)), HIT, 0.08, 24)


# ---------------------------------------------------------------- places

def swell(sec, period, depth=0.5):
    """Slow uneven movement, 1 on average."""
    n = int(sec * 20)
    x = filt(np.repeat(rng.standard_normal(n * 3), 1), None, None)
    x = signal.sosfilt(signal.butter(2, min(0.95, 0.1 * 2 / period * 5), output="sos"), x)[n * 2:]
    x = (x - x.mean()) / x.std()
    return np.interp(np.arange(N(sec)) / R * 20, np.arange(n), np.clip(1 + depth * x, 0.05, 2.5))


def stereo(make):
    return np.stack([make(), make()], 1)


def tile(pack, name, sec, lo=None, hi=None, pitch=1.0):
    """A short recorded loop made long: overlapping copies from random points, so its period is not heard."""
    x = filt(rec(f"{pack}/{name}", pitch), lo, hi)
    x /= max(x.std(), 1e-9)
    size = min(len(x) - 1, N(4))
    half = size // 2
    win = np.sin(np.pi * np.arange(half * 2) / (half * 2))
    out = np.zeros(N(sec) + size * 2)
    for s in range(0, N(sec) + size, half):
        o = rng.integers(0, max(1, len(x) - half * 2))
        out[s:s + half * 2] += x[o:o + half * 2] * win
    return out[half:half + N(sec)] * 0.2


def wind(sec, bright=1.0):
    return noise(sec, 60, 300)[:N(sec)] * swell(sec, 7) + 0.42 * bright * noise(sec, 350, 1500) * swell(sec, 5, 0.7) + 0.16 * bright * noise(sec, 2000, 6500) * swell(sec, 3.5, 0.9)


def crickets(sec):
    out = np.zeros((N(sec), 2))
    t = t_(sec)
    for k in range(7):
        hz, rate, phrase = rng.uniform(3700, 5200), rng.uniform(22, 34), rng.uniform(0.7, 1.9)
        on = signal.sosfilt(signal.butter(1, 30, fs=R, output="sos"), ((t + rng.uniform(0, 2)) % phrase < phrase * rng.uniform(0.35, 0.6)).astype(float))
        x = np.sin(TAU * hz * t) * np.maximum(np.sin(TAU * rate * t), 0) ** 1.5 * on * rng.uniform(0.2, 1.0) * swell(sec, 9, 0.3)
        pan = rng.uniform(0.1, 0.9)
        out += x[:, None] * np.sqrt([1 - pan, pan]) * 0.05
    return out


def beds(name):
    begin("bed_" + name)
    S = 46.0
    if name in ("forest", "training"):
        x = raw("forest", "Forest_Ambience", 2)
        x = filt(x[N(0.5):N(43.5)], 260, 9500)
        x = x / x.std() * (0.13 if name == "forest" else 0.07)
        return loop("bed_" + name, x + stereo(lambda: wind(43, 1.0))[:len(x)] * (0.5 if name == "forest" else 0.8), -27.0, 3.0)
    if name == "forest_night":
        return loop("bed_forest_night", crickets(S) + stereo(lambda: wind(S, 0.5)) * 0.5, -28.0, 3.0)
    if name == "tokyo":
        return loop("bed_tokyo", stereo(lambda: tile("sfx2", "loop_highway", S, 60, 850) * swell(S, 9, 0.35) + 0.35 * tile("sfx2", "loop_ambient_04", S, 150, 2200) + 0.22 * wind(S, 0.8)
                                        + 0.012 * sum(np.sin(TAU * f * t_(S)) / (1 + j) for j, f in enumerate((100, 200, 300)))), -27.0, 3.0)
    if name == "warehouse":
        return loop("bed_warehouse", stereo(lambda: tile("sfx2", "loop_machine_01", S, 40, 700) + 0.4 * tile("loops", "ambient_01", S, 60, 900, 0.8) * swell(S, 8) + 0.30 * noise(S, 150, 1800) * swell(S, 10, 0.25)), -28.0, 3.0)
    # fluorescent ballasts, slightly out of tune with each other, and ventilation
    hum = lambda: sum(np.sin(TAU * f * (1 + d) * t_(S) + rng.uniform(0, 6)) * g for f, g in ((120, 0.5), (240, 0.32), (360, 0.2), (480, 0.10), (720, 0.05)) for d in (0, 0.0009))
    return loop("bed_backrooms", stereo(lambda: 0.16 * hum() + 0.10 * noise(S, 2800, 7500) * (0.7 + 0.3 * np.sin(TAU * 120 * t_(S))) * swell(S, 6, 0.25) + 0.22 * noise(S, 80, 420) * swell(S, 9, 0.3)), -28.0, 3.0)


def bird(i):
    """A phrase of whistled notes, each with its own bend."""
    out, at = [], 0.0
    base, trill = rng.uniform(2300, 4300), rng.uniform(0, 1) < 0.4
    for _ in range(rng.integers(3, 8)):
        d = rng.uniform(0.045, 0.16) * (0.6 if trill else 1)
        f = base * rng.uniform(0.86, 1.18)
        out.append((sweep(d, f, f * rng.uniform(0.75, 1.3)) * np.sin(np.pi * np.linspace(0, 1, N(d))) ** 1.3, rng.uniform(0.4, 1.0), at))
        at += d + rng.uniform(0.02, 0.09)
    x = mix(*out)
    return mix((x, 0.7), (signal.fftconvolve(x, room("open")), 0.6))


def spots():
    """Single distant events, placed around the player at run time."""
    far = lambda x, space, wet=0.8, hi=3500: mix((filt(x, 80, hi), 0.6), (signal.fftconvolve(filt(x, 80, hi), room(space)), wet))
    owl = lambda i: mix(*[(sweep(d, 392, 370) * np.sin(np.pi * np.linspace(0, 1, N(d))), 0.7, at) for d, at in ((0.30, 0), (0.14, 0.52), (0.14, 0.72), (0.42, 1.0))])
    yield cue, ("spot_forest", 7, lambda i: bird(i) if i < 4 else far(rec(["metalwood/wood_cracking_03", "metalwood/wood_squeak_01", "metalwood/wood_hit_08"][i - 4], 0.7), "open"), LOW, 0.3)
    yield cue, ("spot_forest_night", 6, lambda i: far(owl(i) if i < 2 else rec(["metalwood/wood_cracking_02", "metalwood/wood_cracking_04", "creature1/howl", "metalwood/wood_squeak_02"][i - 2], 0.62), "open", 1.1), LOW, 0.4)
    yield cue, ("spot_tokyo", 6, lambda i: far([lambda: tile("sfx2", "loop_highway", 3.4, 90, 2200) * np.hanning(N(3.4)), lambda: rec("sfx1/door_close_02", 0.8), lambda: rec("sfx1/metal_05", 0.8),
                                                lambda: tile("sfx2", "loop_highway", 2.8, 90, 1800, 1.12) * np.hanning(N(2.8)), lambda: mix((note(C5, 0.35), 0.5), (note(A4, 0.45), 0.5, 0.4)), lambda: rec("breaking/metal_falling_03", 0.8)][i](), "town"), LOW, 0.4)
    yield cue, ("spot_warehouse", 6, lambda i: far(rec(["sfx1/metal_04", "sfx1/metal_08", "metalwood/metal_slam_01", "breaking/metal_hit_04", "sfx1/metal_10", "metalwood/metal_falling_02"][i], 0.72), "hall", 1.2, 2600), LOW, 0.4)
    yield cue, ("spot_backrooms", 6, lambda i: far(rec(["sfx1/slam_02", "breaking/hit_02", "sfx1/door_close_04", "sfx2/wood_hit_01", "sfx1/metal_07", "breaking/hit_07"][i], 0.66), "cell", 1.0, 900), LOW, 0.3)
    yield cue, ("spot_training", 4, lambda i: bird(i), LOW, 0.3)


def cine(name):
    """Cutscene beds: same names and levels as the ones the scenes were directed with."""
    begin("cine_" + name)
    t = t_(12)
    if name == "wind":
        x = wind(26)
    elif name == "birds":
        x = np.zeros(24 * R)
        at = 0.4
        while at < 21:
            b = bird(0)
            n = min(len(b), len(x) - N(at))
            x[N(at):N(at) + n] += b[:n] * rng.uniform(0.25, 1)
            at += rng.uniform(1.0, 3.0)
    elif name == "insects":
        x = crickets(20).mean(axis=1)
    elif name == "rotor":   # 11 blade passes in 2 s, whole cycles throughout: loops on its own
        t = t_(8)
        beat = (t * 5.5) % 1.0
        whop = np.exp(-beat * 8) * np.minimum(1, beat * 60)
        x = noise(8, 50, 480) * (0.25 + 1.5 * whop) + noise(8, 700, 2600) * 0.35 * whop ** 1.5 + np.sin(TAU * 66 * t) * 0.18 * (0.4 + whop) + 0.02 * np.sin(TAU * 1750 * t) + 0.012 * np.sin(TAU * 2310 * t)
        return loop("cine_rotor", np.concatenate([x, x[:N(2)]]), CINE_RMS["rotor"])
    elif name == "generator":
        x = tile("loops", "machine_08", 14, 40, 1800) + sum(np.sin(TAU * f * t_(14)) * g for f, g in ((50, 0.1), (100, 0.07), (150, 0.03)))
    elif name == "fire":
        x = noise(18, 50, 420) * swell(18, 3) * 0.6 + 0.16 * noise(18, 900, 4500) * swell(18, 2, 0.6)
        for _ in range(230):
            g = decay(noise(0.05, 700, 9000), rng.uniform(0.001, 0.007)) * rng.uniform(0.3, 2.6)
            s = rng.integers(0, len(x) - len(g))
            x[s:s + len(g)] += g
    elif name == "static":
        x = noise(8, 700, 3200) * (0.8 + 0.2 * swell(8, 0.6, 0.6)) + grains(8, 60, 900, 3400, 0.002) * 0.5
    elif name == "drone":
        S = 26
        x = sum(np.sin(TAU * f * t_(S) + rng.uniform(0, 6)) * g * swell(S, 7, 0.35) for f, g in ((55, 0.5), (55.35, 0.45), (82.4, 0.25), (110.2, 0.14), (164.8, 0.05))) + 0.15 * noise(S, 60, 260) * swell(S, 5)
    return loop("cine_" + name, x, CINE_RMS[name], 1.0)


# loudness (RMS above 60 Hz, dB) of the original cutscene loops
CINE_RMS = {"wind": -20.0, "birds": -30.0, "insects": -37.5, "rotor": -20.3, "generator": -24.5, "fire": -24.8, "static": -23.2, "drone": -22.0}


def water():
    begin("creek")
    return loop("creek", tile("sfx2", "loop_water_03", 21, 160, 7000) + 0.7 * tile("water", "loop_water_01", 21, 350, 8000) * swell(21, 4, 0.3), -22.0)


def radio():
    static = lambda sec: drive(noise(sec, 650, 3000), 2.0)
    yield cue, ("squelch", 3, lambda i: mix((static(0.12 + 0.015 * i) * np.linspace(1, 0.15, N((0.12 + 0.015 * i))), 0.6), (click(1.3, 3500), 0.6)), HIT, 0.02, 300)
    yield cue, ("squelch_out", 2, lambda i: mix((static(0.17) * np.sin(np.pi * np.linspace(0, 1, N(0.17))), 0.6), (click(1.0, 3500), 0.6, 0.15)), HIT, 0.02, 300)


# ---------------------------------------------------------------- build

FAMILIES = {"guns": guns, "tails": tails, "hands": hands, "moves": moves, "impacts": impacts, "creatures": creatures, "ui": ui, "spots": spots, "radio": radio}
LOOPS = [(beds, n) for n in ("forest", "forest_night", "tokyo", "warehouse", "backrooms", "training")] + [(cine, n) for n in CINE_RMS] + [(water, None)]


def job(spec):
    kind, a, b = spec
    if kind == "loop":
        fn, name = LOOPS[a]
        return [fn(name) if name else fn()]
    made = []
    for k, (fn, args) in enumerate(FAMILIES[a]()):
        if k % b[1] == b[0]:
            made.append(fn(*args))
    return made


def main():
    want = sys.argv[2:]
    OUT.mkdir(exist_ok=True)
    jobs = [("cues", f, (k, 4)) for f in FAMILIES for k in range(4) if not want or f in want]
    jobs += [("loop", k, None) for k in range(len(LOOPS)) if not want or "loops" in want]
    table = {}
    sheet = OUT / "PROVENANCE.csv"
    if want and sheet.exists():   # partial build: keep the rest
        table = {r["cue"]: (int(r["takes"]), r["recordings"]) for r in csv.DictReader(sheet.open(encoding="utf8"))}
    with ProcessPoolExecutor(8) as pool:
        for made in pool.map(job, jobs):
            for name, count, used in made:
                table[name] = (count, " + ".join(used) or "synthesised")
    with sheet.open("w", newline="", encoding="utf8") as f:
        w = csv.writer(f, lineterminator="\n")
        w.writerow(["cue", "takes", "recordings"])
        w.writerows([k, *table[k]] for k in sorted(table))
    rows = "".join(f'\t"{k}": {table[k][0]},\n' for k in sorted(table))
    (ROOT / "scripts/audio/bank.gd").write_text("extends RefCounted\n## Cue -> number of takes in res://soundbank/. Written by tools/audio/build_soundbank.py: do not edit.\n\n"
                                                "const TAKES := {\n" + rows + "}\n", encoding="utf8", newline="\n")
    keep = {f"{k}_{i}" for k in table for i in range(table[k][0])}
    for p in OUT.glob("*.ogg"):
        if p.stem not in keep:
            print("stale:", p.name)
    print(f"{len(table)} cues, {len(keep)} files, {sum(p.stat().st_size for p in OUT.glob('*.ogg')) / 1e6:.1f} MB")


if __name__ == "__main__":
    main()
