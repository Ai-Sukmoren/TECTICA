"""Closes the first-person glove's fingers round each weapon's real surface.

    godot --headless --path . -s res://tools/probe_glove_fingers.gd -- glove.json
    python -I tools/fit_glove_fingers.py glove.json

For every gun / attachment variant and knife the probe exports the weapon's
triangles in each hand's own space and the glove's joint chains
(scripts/characters/glove_fingers.gd). Per hand this script:
  1. closes every digit the way a hand grips: all its joints bend together until
     one segment touches the weapon (or the palm); the joints before that segment
     stop there and the rest keep closing, until every joint touches or hits its limit;
  2. for a gun's firing hand, also lays the index along the frame (straight, off the
     trigger) and keeps the closed index as the trigger pose;
  3. for a pistol, closes the support hand round the weapon and the firing hand.
It writes scripts/characters/glove_finger_fit.gd, which the rig reads.
"""
import json
import sys
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
from fit_hand_contacts import point_tri_dist  # noqa: E402

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "scripts/characters/glove_finger_fit.gd"
STEP = 0.03                     # rad per closing step
RATE = [1.0, 1.0, 0.8]          # knuckle, middle and tip joints close together, the tip a little slower
FINGER_MIN = [-0.35, 0.0, 0.0]
FINGER_MAX = [1.45, 1.75, 1.3]
THUMB_MIN = [-0.4, 0.0]
THUMB_MAX = [1.2, 1.3]
START = [0.08, 0.14, 0.08]
THUMB_START = [-0.15, 0.05]
SAMPLES = (0.0, 0.33, 0.66, 1.0)
PALM_PRESS = 0.0015                          # the palm's skin may sink this far
HOLD_DY = (-0.03, -0.02, -0.01, 0.0, 0.01)         # palm down / up the grip
HOLD_DZ = (-0.02, -0.01, 0.0, 0.01, 0.02)          # palm toward the heel / the fingertips
MOVE_COST = 8.0                              # per metre a hold moves off the grip marker
MAX_SHIFT = 0.05                             # a larger slide means the hold itself is wrong: capped
PRESS = 0.002                                # skin may sink this far: no visible air on faceted models
PALM_C = np.array([0.006, 0.0, -0.004])      # x is multiplied by the side
PALM_R = np.array([0.025, 0.045, 0.052])
FRAME = [0.08, 0.06]                         # index along the frame: middle and tip joints


def rot_y(a):
    c, s = np.cos(a), np.sin(a)
    return np.array([[c, 0, s], [0, 1, 0], [-s, 0, c]])


def to_m(x):
    """[x, y, z, origin] columns from the probe -> (3x3, origin)."""
    return np.array(x[:3]).T, np.array(x[3])


def links(chain, angles):
    """Sample points (n,3) and their radii (n,) along every segment, plus the segment index of each."""
    basis, pos = to_m(chain["root"])
    pts, rad, seg = [], [], []
    for j, length in enumerate(chain["len"]):
        basis = basis @ rot_y(-angles[j])
        end = pos + basis @ np.array([0.0, 0.0, -length])
        for t in SAMPLES:
            pts.append(pos + (end - pos) * t)
            rad.append(chain["r"][j])
            seg.append(j)
        pos = end
    return np.array(pts), np.array(rad), np.array(seg)


class Obstacles:
    def __init__(self, faces, side, spheres=None, other_palm=None):
        f = np.array(faces, dtype=float).reshape(-1, 3, 3) if faces else np.zeros((0, 3, 3))
        self.a, self.b, self.c = f[:, 0], f[:, 1], f[:, 2]
        self.side = side
        self.spheres = spheres          # (centres (m,3), radii (m,)) in this hand's space
        self.other_palm = other_palm    # (3x3, origin, side): the other hand's palm, as seen from this one

    def near(self, centre, reach):
        """Only triangles a digit can reach."""
        if len(self.a) == 0:
            return self
        m = np.minimum(np.minimum(np.linalg.norm(self.a - centre, axis=1), np.linalg.norm(self.b - centre, axis=1)),
                       np.linalg.norm(self.c - centre, axis=1))
        cen = (self.a + self.b + self.c) / 3
        span = np.maximum(np.maximum(np.linalg.norm(self.a - cen, axis=1), np.linalg.norm(self.b - cen, axis=1)),
                          np.linalg.norm(self.c - cen, axis=1))
        keep = (m < reach) | (np.linalg.norm(cen - centre, axis=1) < reach + span)
        o = Obstacles([], self.side, self.spheres, self.other_palm)
        o.a, o.b, o.c = self.a[keep], self.b[keep], self.c[keep]
        return o

    def hit(self, pts, rad, palm_mask, allow=None):
        """Per sample point: does it touch anything? `allow` (per point) is how deep it may already sit."""
        out = np.zeros(len(pts), dtype=bool)
        if len(self.a):
            depth = rad - point_tri_dist(pts, self.a, self.b, self.c)
            out |= depth > (PRESS if allow is None else np.maximum(allow, PRESS))
        # own palm (a digit folding into it), only for segments that can reach it
        c = PALM_C * np.array([self.side, 1, 1])
        q = (pts - c) / (PALM_R + rad[:, None])
        out |= palm_mask & ((q * q).sum(1) < 1.0)
        if self.spheres is not None and len(self.spheres[0]):
            d = np.linalg.norm(pts[:, None, :] - self.spheres[0][None], axis=2)
            out |= (d < rad[:, None] + self.spheres[1][None]).any(1)
        if self.other_palm is not None:
            basis, origin, side = self.other_palm
            local = (pts - origin) @ basis          # into the other hand's space (basis is orthonormal)
            c2 = PALM_C * np.array([side, 1, 1])
            q2 = (local - c2) / (PALM_R + rad[:, None])
            out |= (q2 * q2).sum(1) < 1.0
        return out


def depth(chain, angles, obs):
    """How deep each sample point sits in the weapon (negative = clear)."""
    pts, rad, _ = links(chain, angles)
    if not len(obs.a):
        return np.full(len(pts), -1.0)
    return rad - point_tri_dist(pts, obs.a, obs.b, obs.c)


def collides(chain, angles, obs, first_seg, palm_from, allow=None):
    pts, rad, seg = links(chain, angles)
    use = seg >= first_seg
    hit = obs.hit(pts[use], rad[use], seg[use] >= palm_from, None if allow is None else allow[use])
    return seg[use][hit].min() if hit.any() else None


def close(chain, obs, start, lo, hi, palm_from):
    """Grasp closing: every free joint bends; a touching segment freezes the joints up to it."""
    a = list(start)
    n = len(a)
    # The first bone lies along the side of a grip and may already rest a little into a
    # faceted model there: it may stay that deep, never go deeper. Later bones must not sink.
    _, _, seg = links(chain, a)
    allow = np.where(seg == 0, np.maximum(depth(chain, a, obs), 0.0) + 0.001, 0.0)
    active = [True] * n
    touched = False
    for _ in range(200):
        if not any(active):
            break
        before = list(a)
        for j in range(n):
            if active[j]:
                a[j] = min(hi[j], a[j] + STEP * RATE[min(j, 2)])
        first = next(j for j in range(n) if active[j])
        touch = collides(chain, a, obs, first, palm_from, allow)
        if touch is not None:
            touched = True
            for j in range(touch + 1):
                a[j] = before[j]
                active[j] = False
        for j in range(n):
            if active[j] and a[j] >= hi[j]:
                active[j] = False
    return [round(float(x), 3) for x in a], touched


def fit_hand(chains, obs, side, firing, melee, score=None):
    out, trigger = [], []
    for k in range(5):
        chain = chains[k]
        thumb = k == 4
        lo, hi = (THUMB_MIN, THUMB_MAX) if thumb else (FINGER_MIN, FINGER_MAX)
        start = THUMB_START if thumb else START
        reach = sum(chain["len"]) + 0.03
        o = obs.near(to_m(chain["root"])[1], reach)
        closed, touched = close(chain, o, start, lo, hi, 1)
        if score is not None and k in (1, 2, 3):
            # a finger wrapped round something scores its closure; one that closed on air scores little
            score.append((min(sum(closed), 3.4) if touched else 0.8) * (1.0, 1.0, 0.6)[k - 1])
        if k == 0 and firing and not melee:
            trigger = closed
            # along the frame: straight middle and tip, the knuckle as low as it goes without touching
            closed = [0.1, FRAME[0], FRAME[1]]
        out.append(closed)
    return out, trigger


def world_samples(chains, fit):
    pts, rad = [], []
    for k in range(5):
        p, r, _ = links(chains[k], fit[k])
        pts.append(p)
        rad.append(r)
    return np.concatenate(pts), np.concatenate(rad)


def surface_points(faces, step=0.002):
    """Weapon surface as points: every triangle cut by planes across the palm (hand Y), sampled along each cut."""
    f = np.array(faces, dtype=float).reshape(-1, 3, 3) if faces else np.zeros((0, 3, 3))
    out = []
    for y in np.arange(-0.048, 0.0481, 0.003):
        for i in range(3):
            a, b = f[:, i], f[:, (i + 1) % 3]
            ya, yb = a[:, 1] - y, b[:, 1] - y
            cut = (ya <= 0) != (yb <= 0)
            if not cut.any():
                continue
            u = (ya[cut] / (ya[cut] - yb[cut]))[:, None]
            out.append(a[cut] + (b[cut] - a[cut]) * u)
    if not out:
        return np.zeros((0, 3))
    p = np.concatenate(out)
    # the cut points pair up into segments per triangle; sampling the corners of each cut is dense
    # enough at 3 mm plane spacing for the palm's 5 cm curvature
    return p


def ellipsoid_points(side, n=12):
    c = PALM_C * np.array([side, 1, 1])
    out = []
    for i in range(1, n):
        th = np.pi * i / n
        for j in range(2 * n):
            ph = np.pi * j / n
            out.append(c + PALM_R * np.array([np.sin(th) * np.cos(ph), np.cos(th), np.sin(th) * np.sin(ph)]))
    return np.array(out)


def palm_shift(points, side):
    """How far the palm must slide toward its back (+side * X) so no weapon point is inside it."""
    if len(points) == 0:
        return 0.0
    c = PALM_C * np.array([side, 1, 1])
    q = (points - c) / PALM_R
    rest = 1.0 - q[:, 1] ** 2 - q[:, 2] ** 2
    inside = rest > 0
    if not inside.any():
        return 0.0
    w = PALM_R[0] * np.sqrt(rest[inside]) - PALM_PRESS
    u = side * (points[inside, 0] - c[0]) + w
    return float(min(MAX_SHIFT, max(0.0, u.max())))


def best_hold(faces, chains, side, firing, melee, extra=None):
    """Try palm positions round the grip marker: down / up the grip (hand Y) and along it (hand Z).
    For each, the palm slides out along X onto the surface; keep the hold whose fingers wrap best.
    Returns (offset vector in hand space, fit, trigger)."""
    f = np.array(faces, dtype=float).reshape(-1, 3) if faces else np.zeros((0, 3))
    pts = surface_points(faces)
    if extra is not None:
        pts = np.concatenate([pts, extra])
    best = None
    for dy in HOLD_DY:
        for dz in HOLD_DZ:
            shift = np.array([0.0, dy, dz])
            d = palm_shift(pts - shift, side)
            v = shift + np.array([side * d, 0.0, 0.0])
            obs = Obstacles((f - v).reshape(-1).tolist(), side)
            sc = []
            fit, trig = fit_hand(chains, obs, side, firing, melee, sc)
            total = sum(sc) - MOVE_COST * float(np.linalg.norm(shift))
            if best is None or total > best[0]:
                best = (total, v, fit, trig)
    return best[1], best[2], best[3]


def gd_list(v):
    if isinstance(v, list):
        return "[" + ", ".join(gd_list(x) for x in v) + "]"
    return "%.4f" % v


def moved(faces, v):
    f = np.array(faces, dtype=float).reshape(-1, 3) if faces else np.zeros((0, 3))
    return (f - v).reshape(-1).tolist()


def fit_one(job):
    key, w, chains = job
    X = np.array([1.0, 0.0, 0.0])
    # firing hand: the best hold round the grip marker, palm on the surface, fingers closed
    v_r, r, trigger = best_hold(w["faces"][1], chains[1], 1.0, True, w["melee"])
    basis, origin = to_m(w["l_in_r"])               # x_right = basis @ x_left + origin
    if w["pistol"]:
        # the support hand wraps the firing hand: its fingers and palm are obstacles too
        p, rad = world_samples(chains[1], r)
        p_l = (p + v_r - origin) @ basis              # right (moved) -> left (unmoved)
        palm_l = (ellipsoid_points(1.0) + v_r - origin) @ basis
        d_l = palm_shift(np.concatenate([surface_points(w["faces"][0]), p_l, palm_l]), -1.0)
        v_l = -X * d_l
        spheres = (p_l - v_l, rad)
        # left (moved) point q -> right (moved): (q + v_l) @ basis.T + origin - v_r; Obstacles maps (q - o) @ B
        other = (basis.T, -((v_l @ basis.T) + origin - v_r) @ basis, 1.0)
        left_obs = Obstacles(moved(w["faces"][0], v_l), -1.0, spheres, other)
        l, _ = fit_hand(chains[0], left_obs, -1.0, False, w["melee"])
    elif w["melee"]:
        v_l, l = np.zeros(3), [list(START)] * 4 + [list(THUMB_START)]   # the free hand stays relaxed
    else:
        v_l, l, _ = best_hold(w["faces"][0], chains[0], -1.0, False, False)
    entry = '"%s": {"shift": [%s, %s], "r": %s, "l": %s, "trigger": %s}' % (
        key, gd_list([float(x) for x in v_l]), gd_list([float(x) for x in v_r]), gd_list(r), gd_list(l), gd_list(trigger))
    return key, entry, ("FIT", key, "shift L", np.round(v_l, 3), "R", np.round(v_r, 3), "R", r, "L", l, "T", trigger)


def main():
    data = json.loads(Path(sys.argv[1]).read_text())
    chains = data["chains"]                    # [left, right]
    result = {}
    if OUT.exists():
        # keep weapons this run did not probe
        for line in OUT.read_text().splitlines():
            line = line.strip()
            if line.startswith('"'):
                key = line.split('"')[1]
                result[key] = line.rstrip(",")
    from multiprocessing import Pool
    jobs = [(key, w, chains) for key, w in data["weapons"].items()]
    with Pool() as pool:
        for key, entry, info in pool.imap_unordered(fit_one, jobs):
            result[key] = entry
            print(*info, flush=True)
    lines = ["extends RefCounted", "## Generated by tools/fit_glove_fingers.py. Do not edit by hand.",
             "## Per weapon: \"shift\" moves each palm (hand space) from the grip marker to its best hold [left, right];",
             "## joint angles (rad) for [index, middle, ring, little] x [knuckle, middle, tip] and the thumb",
             "## [base, tip], right hand \"r\" and left hand \"l\"; \"trigger\" is the firing index on the trigger.",
             "const DATA := {"]
    for key in sorted(result):
        lines.append("\t" + result[key] + ",")
    lines.append("}")
    OUT.write_text("\n".join(lines) + "\n")
    print("wrote", OUT, len(result), "weapons")


if __name__ == "__main__":
    main()
