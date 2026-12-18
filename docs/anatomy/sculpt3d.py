"""Koach 3D body, v5: a sculpted écorché built from code.

Technique (the way a digital sculptor blocks out a flayed figure):
1. A deep layer (skull, ribcage, pelvis, bones, joints, hands, feet) made of ellipsoids and rounded cones,
   fused with a smooth union so it reads as one organic body.
2. Every muscle is a bundle of fibres. Each fibre is a spindle that runs from origin to insertion, with a
   belly that swells and tapers into tendon. Fibres of one muscle fuse softly (so a fan like the pectoral
   shows its fibre ridges); different muscles meet with a tight blend, which leaves the crease between them.
   Control points are snapped onto the deep layer, so a muscle always sits on the body.
3. The combined signed-distance field is meshed (marching cubes), simplified for iPhone, and every triangle
   is labelled with the muscle (or body part) it belongs to, giving separate, named, tappable meshes.

Everything here is original: positions come from standard anatomical landmarks (origins and insertions).
No third-party mesh, scan, image or text is used.

Units: metres, about 1.80 tall, y up, z toward the viewer (front), x toward the body's left.
Run:  python3 docs/anatomy/sculpt3d.py Koach/Features/Anatomy/Body3DData.swift [preview-prefix]
Needs numpy, scipy, scikit-image and pyfqmr (pip install scikit-image pyfqmr).
"""
import base64, math, sys, time
import numpy as np

VOX = 0.004
LO = np.array([-0.40, -0.01, -0.17])
HI = np.array([0.40, 1.83, 0.21])
TARGET_TRIS = 110_000

# ---------------------------------------------------------------- field helpers


def smin(a, b, k):
    h = np.clip(0.5 + 0.5 * (b - a) / k, 0.0, 1.0)
    return b * (1 - h) + a * h - k * h * (1 - h)


def smax(a, b, k):
    return -smin(-a, -b, k)


def rot_from_axes(x, y):
    x = np.asarray(x, float); x /= np.linalg.norm(x)
    y = np.asarray(y, float); y = y - y.dot(x) * x; y /= np.linalg.norm(y)
    z = np.cross(x, y)
    return np.stack([x, y, z], 1)  # columns are local axes


def euler(rx=0, ry=0, rz=0):
    rx, ry, rz = map(math.radians, (rx, ry, rz))
    X = np.array([[1, 0, 0], [0, math.cos(rx), -math.sin(rx)], [0, math.sin(rx), math.cos(rx)]])
    Y = np.array([[math.cos(ry), 0, math.sin(ry)], [0, 1, 0], [-math.sin(ry), 0, math.cos(ry)]])
    Z = np.array([[math.cos(rz), -math.sin(rz), 0], [math.sin(rz), math.cos(rz), 0], [0, 0, 1]])
    return Z @ Y @ X


class Ellipsoid:
    def __init__(self, c, r, R=None):
        self.c, self.r = np.array(c, float), np.array(r, float)
        self.R = np.eye(3) if R is None else np.asarray(R, float)
        ext = np.abs(self.R) @ self.r
        self.lo, self.hi = self.c - ext, self.c + ext

    def sdf(self, P):
        q = (P - self.c) @ self.R
        k0 = np.linalg.norm(q / self.r, axis=-1)
        k1 = np.linalg.norm(q / (self.r * self.r), axis=-1)
        return k0 * (k0 - 1.0) / np.maximum(k1, 1e-9)

    def mirrored(self):
        M = np.diag([-1.0, 1, 1])
        return Ellipsoid(self.c * [-1, 1, 1], self.r, M @ self.R @ M)


class Cone:
    """Rounded cone (capsule with different end radii)."""

    def __init__(self, a, b, r1, r2):
        self.a, self.b, self.r1, self.r2 = np.array(a, float), np.array(b, float), float(r1), float(r2)
        m = max(r1, r2)
        self.lo = np.minimum(self.a, self.b) - m
        self.hi = np.maximum(self.a, self.b) + m

    def sdf(self, P):
        a, b, r1, r2 = self.a, self.b, self.r1, self.r2
        ba = b - a; l2 = ba @ ba; rr = r1 - r2; a2 = l2 - rr * rr; il2 = 1.0 / l2
        pa = P - a; y = pa @ ba; z = y - l2
        x2 = ((pa * l2 - y[:, None] * ba) ** 2).sum(1)
        y2 = y * y * l2; z2 = z * z * l2
        k = np.sign(rr) * rr * rr * x2
        d1 = np.sqrt(x2 + z2) * il2 - r2
        d2 = np.sqrt(x2 + y2) * il2 - r1
        d3 = (np.sqrt(np.maximum(x2 * a2 * il2, 0)) + y * rr) * il2 - r1
        return np.where(np.sign(z) * a2 * z2 > k, d1, np.where(np.sign(y) * a2 * y2 < k, d2, d3))

    def mirrored(self):
        return Cone(self.a * [-1, 1, 1], self.b * [-1, 1, 1], self.r1, self.r2)


class Group:
    """Primitives fused with a smooth union (k), optionally carved by subtracted primitives."""

    def __init__(self, prims, k=0.02, carve=(), carve_k=0.008):
        self.prims, self.k, self.carve, self.carve_k = list(prims), k, list(carve), carve_k
        self.lo = np.min([p.lo for p in self.prims], 0)
        self.hi = np.max([p.hi for p in self.prims], 0)

    def sdf(self, P):
        d = None
        for p in self.prims:
            v = p.sdf(P)
            d = v if d is None else smin(d, v, self.k)
        for c in self.carve:
            d = smax(d, -c.sdf(P), self.carve_k)
        return d

    def mirrored(self):
        return Group([p.mirrored() for p in self.prims], self.k, [c.mirrored() for c in self.carve], self.carve_k)

# ---------------------------------------------------------------- deep layer (left side; mirrored)

L, R_ = 1, -1


def m(p):
    return np.array(p, float) * [-1, 1, 1]


HEAD = Group([
    Ellipsoid((0, 1.712, -0.012), (0.072, 0.086, 0.088)),           # cranium
    Ellipsoid((0, 1.668, 0.038), (0.056, 0.07, 0.056)),              # face mass
    Ellipsoid((0, 1.702, 0.072), (0.05, 0.013, 0.02)),               # brow ridge
    Ellipsoid((0.042, 1.666, 0.06), (0.016, 0.01, 0.014)), Ellipsoid((-0.042, 1.666, 0.06), (0.016, 0.01, 0.014)),
    Cone((0.05, 1.64, -0.004), (0.024, 1.6, 0.055), 0.016, 0.013),  # jaw
    Cone((-0.05, 1.64, -0.004), (-0.024, 1.6, 0.055), 0.016, 0.013),
    Ellipsoid((0, 1.595, 0.066), (0.024, 0.018, 0.018)),             # chin
    Cone((0, 1.688, 0.088), (0, 1.652, 0.106), 0.006, 0.012),        # nose
    Ellipsoid((0, 1.627, 0.074), (0.018, 0.008, 0.01)),              # lips
    Ellipsoid((0.073, 1.665, -0.008), (0.007, 0.027, 0.016)), Ellipsoid((-0.073, 1.665, -0.008), (0.007, 0.027, 0.016)),
], k=0.022, carve=[Ellipsoid((0.029, 1.684, 0.084), (0.013, 0.008, 0.009)),
                   Ellipsoid((-0.029, 1.684, 0.084), (0.013, 0.008, 0.009))], carve_k=0.008)

TORSO_DEEP = Group([
    Cone((0, 1.60, -0.012), (0, 1.47, -0.012), 0.043, 0.05),          # neck
    Ellipsoid((0, 1.325, 0.004), (0.122, 0.165, 0.104)),               # ribcage
    Ellipsoid((0, 1.105, 0.01), (0.108, 0.14, 0.086)),              # abdomen
    Ellipsoid((0, 0.945, -0.012), (0.128, 0.085, 0.088)),            # pelvis
    Cone((0, 0.90, 0.005), (0, 0.845, 0.0), 0.055, 0.035),           # perineum
], k=0.04)

ARM = Group([
    Ellipsoid((0.095, 1.39, -0.088), (0.05, 0.068, 0.013), euler(0, 18, 0)),   # scapula
    Cone((0.015, 1.455, 0.058), (0.165, 1.475, 0.004), 0.009, 0.01),           # clavicle
    Ellipsoid((0.178, 1.432, -0.005), (0.036, 0.036, 0.036)),                  # shoulder joint
    Cone((0.178, 1.432, -0.005), (0.226, 1.128, -0.022), 0.023, 0.019),        # humerus
    Ellipsoid((0.228, 1.126, -0.024), (0.032, 0.018, 0.02)),                   # epicondyles
    Cone((0.228, 1.126, -0.022), (0.282, 0.872, 0.012), 0.022, 0.016),         # radius and ulna
], k=0.02)

THIGH_LEG = Group([
    Cone((0.088, 0.895, 0.0), (0.1, 0.525, -0.004), 0.04, 0.03),               # femur
    Ellipsoid((0.152, 0.888, -0.012), (0.028, 0.03, 0.03)),                    # greater trochanter
    Ellipsoid((0.1, 0.503, -0.004), (0.048, 0.034, 0.044)),                    # condyles
    Cone((0.1, 0.49, 0.0), (0.1, 0.092, -0.012), 0.034, 0.021),                # tibia
    Ellipsoid((0.1, 0.452, 0.034), (0.014, 0.018, 0.01)),                      # tibial tuberosity
    Ellipsoid((0.121, 0.086, -0.012), (0.013, 0.016, 0.013)),                  # lateral malleolus
    Ellipsoid((0.079, 0.096, -0.008), (0.013, 0.016, 0.013)),                  # medial malleolus
], k=0.022)

PATELLA = Ellipsoid((0.1, 0.512, 0.046), (0.023, 0.028, 0.012))


def hand_group():
    wrist = np.array([0.284, 0.868, 0.013])
    D = np.array([0.054, -0.254, 0.034]); D /= np.linalg.norm(D)
    Z = np.array([0, 0, 1.0]); Z = Z - Z.dot(D) * D; Z /= np.linalg.norm(Z)
    X = np.cross(D, Z)  # palm normal-ish (points medial/lateral)
    Rm = np.stack([X, -D, Z], 1)
    palm_c = wrist + D * 0.048
    prims = [Ellipsoid(wrist + D * 0.006, (0.017, 0.012, 0.026), Rm),
             Ellipsoid(palm_c, (0.014, 0.045, 0.038), Rm)]
    for z, ln in ((0.026, 0.084), (0.009, 0.094), (-0.008, 0.089), (-0.024, 0.07)):
        p0 = palm_c + D * 0.042 + Z * z
        segs = (0.45, 0.32, 0.23)
        p = p0; r = 0.0085
        for s in segs:
            q = p + D * ln * s - X * 0.006 * s + Z * 0.0
            prims.append(Cone(p, q, r, r * 0.86)); p = q; r *= 0.86
    t0 = wrist + D * 0.02 + Z * 0.028
    t1 = t0 + D * 0.035 + Z * 0.02 - X * 0.008
    t2 = t1 + D * 0.03 + Z * 0.012 - X * 0.006
    prims += [Cone(t0, t1, 0.012, 0.01), Cone(t1, t2, 0.01, 0.008)]
    return Group(prims, k=0.006)


def foot_group():
    prims = [Ellipsoid((0.1, 0.038, -0.035), (0.029, 0.036, 0.036)),               # heel
             Ellipsoid((0.106, 0.032, 0.045), (0.038, 0.028, 0.085), euler(4, -6, 0)),
             Cone((0.1, 0.085, -0.01), (0.104, 0.05, 0.03), 0.026, 0.028)]
    for i, (x, ln) in enumerate(((0.085, 0.05), (0.102, 0.042), (0.116, 0.038), (0.128, 0.034), (0.138, 0.028))):
        z0 = 0.118 - i * 0.008
        r = 0.011 if i == 0 else 0.0075
        prims.append(Cone((x, 0.018, z0), (x + 0.002 * i, 0.012, z0 + ln), r, r * 0.85))
    return Group(prims, k=0.008)


HAND = hand_group()
FOOT = foot_group()

# ---------------------------------------------------------------- deep layer field (for snapping muscles)

DEEP = [HEAD, TORSO_DEEP, ARM, ARM.mirrored(), THIGH_LEG, THIGH_LEG.mirrored(), PATELLA, PATELLA.mirrored()]


def deep_sdf(P):
    d = None
    for g in DEEP:
        v = g.sdf(P)
        d = v if d is None else smin(d, v, 0.02)
    return d


def snap(p, offset):
    p = np.array(p, float)[None]
    for _ in range(8):
        d = deep_sdf(p)
        e = 1e-4
        g = np.array([(deep_sdf(p + [e * (i == 0), e * (i == 1), e * (i == 2)]) - d) / e for i in range(3)]).T
        g /= np.linalg.norm(g, axis=1, keepdims=True) + 1e-12
        p = p - g * (d - offset)[:, None]
    return p[0]

# ---------------------------------------------------------------- muscles


class Fibre:
    """A spindle along a smooth path; width w and thickness t at the belly, tapering to tendon ends."""

    def __init__(self, pts, w, t, e0=0.25, e1=0.25, peak=0.5, M=22):
        P = np.array(pts, float)
        self.ctrl = P
        self.e0, self.e1 = e0, e1
        s = np.linspace(0, 1, M)
        self.C = catmull(P, s)
        g = math.log(0.5) / math.log(min(max(peak, 0.05), 0.95))
        prof = np.sin(np.pi * s ** g) ** 0.75
        end = e0 + (e1 - e0) * s
        r = end + (1 - end) * prof
        self.a = np.maximum(w * r, 0.002)
        self.b = np.maximum(t * r, 0.0015)
        T = np.gradient(self.C, axis=0); T /= np.linalg.norm(T, axis=1, keepdims=True)
        out = outward(self.C)
        # smooth the outward direction along the fibre so the frame never flips
        for _ in range(3):
            out = np.concatenate([out[:1], (out[:-2] + 2 * out[1:-1] + out[2:]) / 4, out[-1:]])
        O = out - (out * T).sum(1, keepdims=True) * T; O /= np.linalg.norm(O, axis=1, keepdims=True) + 1e-12
        for j in range(1, len(O)):
            if O[j] @ O[j - 1] < 0:
                O[j] = -O[j]
        self.T, self.O, self.B = T, O, np.cross(T, O)
        m = max(self.a.max(), self.b.max()) + 0.004
        self.lo = self.C.min(0) - m
        self.hi = self.C.max(0) + m

    def sdf(self, P):
        C = self.C
        A = C[:-1]; Bv = C[1:] - C[:-1]
        l2 = (Bv * Bv).sum(1)
        PA = P[:, None, :] - A[None]
        t = np.clip((PA * Bv[None]).sum(2) / l2[None], 0, 1)
        Q = A[None] + t[..., None] * Bv[None]
        d2 = ((P[:, None, :] - Q) ** 2).sum(2)
        i = np.argmin(d2, 1)
        n = np.arange(len(P))
        tt = t[n, i]
        lerp = lambda X: X[i] * (1 - tt)[:, None] + X[i + 1] * tt[:, None] if X.ndim == 2 else X[i] * (1 - tt) + X[i + 1] * tt
        c = Q[n, i]
        a, b = lerp(self.a), lerp(self.b)
        nz = lambda X: X / (np.linalg.norm(X, axis=1, keepdims=True) + 1e-12)
        To, Oo = nz(lerp(self.T)), nz(lerp(self.O))
        Bo = nz(np.cross(To, Oo))
        d = P - c
        u = (d * Bo).sum(1); v = (d * Oo).sum(1); l = (d * To).sum(1)
        k = np.sqrt((u / a) ** 2 + (v / b) ** 2 + (l / b) ** 2)
        # never report "inside" further than the widest radius from the core
        return np.maximum((k - 1.0) * np.minimum(a, b), np.linalg.norm(d, axis=1) - np.maximum(a, b))

    def locate(self, P):
        """Distance to the core path, position along it (0..1) and the local fibre direction."""
        C = self.C
        A = C[:-1]; Bv = C[1:] - C[:-1]
        l2 = (Bv * Bv).sum(1)
        PA = P[:, None, :] - A[None]
        t = np.clip((PA * Bv[None]).sum(2) / l2[None], 0, 1)
        Q = A[None] + t[..., None] * Bv[None]
        d2 = ((P[:, None, :] - Q) ** 2).sum(2)
        i = np.argmin(d2, 1)
        n = np.arange(len(P))
        tt = t[n, i]
        T = self.T[i] * (1 - tt)[:, None] + self.T[i + 1] * tt[:, None]
        T /= np.linalg.norm(T, axis=1, keepdims=True) + 1e-12
        return self.sdf(P), (i + tt) / (len(C) - 1), T

    def mirrored(self):
        f = Fibre.__new__(Fibre)
        M = np.array([-1.0, 1, 1])
        f.ctrl = self.ctrl * M; f.C = self.C * M; f.a, f.b = self.a, self.b
        f.e0, f.e1 = self.e0, self.e1
        f.T, f.O = self.T * M, self.O * M
        f.B = np.cross(f.T, f.O)
        lo, hi = self.lo * M, self.hi * M
        f.lo, f.hi = np.minimum(lo, hi), np.maximum(lo, hi)
        return f


def catmull(P, s):
    if len(P) == 2:
        return P[0] + (P[1] - P[0]) * s[:, None]
    n = len(P) - 1
    x = s * n
    i = np.clip(x.astype(int), 0, n - 1)
    t = (x - i)[:, None]
    P0 = P[np.clip(i - 1, 0, n)]; P1 = P[i]; P2 = P[i + 1]; P3 = P[np.clip(i + 2, 0, n)]
    P0 = np.where((i == 0)[:, None], 2 * P1 - P2, P0)
    P3 = np.where((i + 1 == n)[:, None], 2 * P2 - P1, P3)
    return 0.5 * ((2 * P1) + (-P0 + P2) * t + (2 * P0 - 5 * P1 + 4 * P2 - P3) * t ** 2 + (-P0 + 3 * P1 - 3 * P2 + P3) * t ** 3)


def outward(C):
    e = 1e-4
    d = deep_sdf(C)
    g = np.stack([(deep_sdf(C + np.eye(3)[i] * e) - d) / e for i in range(3)], 1)
    return g / (np.linalg.norm(g, axis=1, keepdims=True) + 1e-12)


MUSCLES = []  # dicts: name, region, kind, fibres, k


def muscle(name, region, fibres, k=0.008, kind="muscle"):
    MUSCLES.append(dict(name=name, region=region, kind=kind, fibres=fibres, k=k))


def fibre(pts, w, t, e0=0.25, e1=0.25, peak=0.5, lift=0.0, snap_pts=True):
    """Path points are snapped onto the deep layer, sitting half the local thickness above it."""
    pts = [np.array(p, float) for p in pts]
    if snap_pts:
        n = len(pts)
        out = []
        for j, p in enumerate(pts):
            s = j / max(n - 1, 1)
            end = e0 + (e1 - e0) * s
            g = math.log(0.5) / math.log(min(max(peak, 0.05), 0.95))
            r = end + (1 - end) * math.sin(math.pi * s ** g) ** 0.75
            out.append(snap(p, t * r * 0.55 + lift))
        pts = out
    return Fibre(pts, w, t, e0, e1, peak)


def fan(o0, o1, ins, n, w, t, bulge=0.0, e0=0.3, e1=0.15, peak=0.45, lift=0.0, ins_spread=None):
    o0, o1, ins = map(lambda v: np.array(v, float), (o0, o1, ins))
    out = []
    for i in range(n):
        f = i / max(n - 1, 1)
        o = o0 + (o1 - o0) * f
        e = ins if ins_spread is None else ins + (np.array(ins_spread, float)) * (f - 0.5)
        mid = o + (e - o) * 0.5
        out.append(fibre([o, mid, e], w, t, e0, e1, peak, lift))
    return out


def sheet(o0, o1, i0, i1, n, w, t, e0=0.3, e1=0.3, peak=0.5, lift=0.0, mids=None):
    out = []
    for i in range(n):
        f = i / max(n - 1, 1)
        o = np.array(o0) + (np.array(o1) - np.array(o0)) * f
        e = np.array(i0) + (np.array(i1) - np.array(i0)) * f
        pts = [o, (o + e) / 2, e]
        out.append(fibre(pts, w, t, e0, e1, peak, lift))
    return out


def define_muscles():
    # ---- neck
    muscle("Sternocleidomastoid", "neck", [
        fibre([(0.058, 1.648, -0.022), (0.04, 1.56, 0.03), (0.014, 1.47, 0.062)], 0.018, 0.016, 0.5, 0.4),
        fibre([(0.056, 1.645, -0.018), (0.045, 1.55, 0.035), (0.04, 1.47, 0.062)], 0.014, 0.01, 0.5, 0.3)], k=0.006)
    muscle("Trapezius, upper fibres", "trapsUpper",
           fan((0.0, 1.655, -0.07), (0.0, 1.49, -0.07), (0.165, 1.478, -0.008), 5, 0.03, 0.02, e0=0.35, e1=0.25, peak=0.4,
               ins_spread=(-0.07, 0.0, 0.04)))
    # ---- chest
    muscle("Pectoralis major, clavicular head", "chestUpper",
           fan((0.018, 1.452, 0.07), (0.11, 1.462, 0.07), (0.182, 1.39, 0.03), 4, 0.03, 0.024, e0=0.55, e1=0.12, peak=0.4))
    muscle("Pectoralis major, sternal head", "chestMid",
           fan((0.012, 1.44, 0.1), (0.014, 1.31, 0.105), (0.182, 1.397, 0.026), 6, 0.032, 0.034, e0=0.6, e1=0.12, peak=0.42))
    muscle("Pectoralis major, abdominal head", "chestLower",
           fan((0.03, 1.29, 0.1), (0.085, 1.275, 0.09), (0.178, 1.404, 0.022), 3, 0.024, 0.016, e0=0.4, e1=0.1, peak=0.45))
    muscle("Serratus anterior", None, [
        fibre([(0.112, 1.345 - 0.032 * i, 0.068), (0.128, 1.36 - 0.025 * i, 0.02), (0.13, 1.38 - 0.018 * i, -0.03)],
              0.017, 0.012, 0.5, 0.2, 0.35) for i in range(5)], k=0.004)
    # ---- abdomen
    abs_f = []
    for y0, y1, w in ((1.305, 1.238, 0.038), (1.232, 1.168, 0.038), (1.162, 1.098, 0.037), (1.092, 0.9, 0.034)):
        if y1 > 1:
            abs_f.append(fibre([(0.034, y0, 0.1), (0.034, (y0 + y1) / 2, 0.1), (0.033, y1, 0.098)], w, 0.018, 0.8, 0.8, 0.5))
        else:
            abs_f.append(fibre([(0.034, y0, 0.098), (0.03, 1.0, 0.095), (0.014, y1, 0.085)], 0.036, 0.013, 0.85, 0.35, 0.3))
    muscle("Rectus abdominis", "absRectus", abs_f, k=0.002)
    muscle("External oblique", "obliques",
           sheet((0.118, 1.3, 0.055), (0.135, 1.1, -0.045), (0.072, 1.14, 0.09), (0.13, 1.0, 0.035), 6, 0.03, 0.02, 0.5, 0.5)
           + [fibre([(0.125, 1.1, -0.035), (0.14, 1.04, 0.0), (0.13, 0.99, 0.04)], 0.035, 0.026, 0.5, 0.5)], k=0.012)
    muscle("Transversus abdominis (deep)", "transverseAbdominis",
           [fibre([(0.11, 1.15, 0.03), (0.08, 1.0, 0.07)], 0.03, 0.006, 0.6, 0.6, lift=-0.004)])
    muscle("Linea semilunaris (rectus sheath edge)", None, [
        fibre([(0.075, 1.3, 0.09), (0.076, 1.15, 0.096), (0.062, 1.0, 0.092), (0.03, 0.885, 0.082)], 0.008, 0.004, 0.8, 0.8,
              lift=0.006)], kind="tendon")
    muscle("Inguinal ligament", None, [
        fibre([(0.128, 0.985, 0.062), (0.08, 0.93, 0.08), (0.02, 0.88, 0.082)], 0.011, 0.004, 0.8, 0.8, lift=0.006)],
           kind="tendon")
    # ---- back
    muscle("Thoracolumbar fascia", None,
           sheet((0.0, 1.16, -0.092), (0.0, 0.93, -0.088), (0.082, 1.06, -0.082), (0.062, 0.96, -0.08), 5, 0.03, 0.006,
                 0.8, 0.8, lift=0.012), kind="tendon", k=0.01)
    muscle("Supraspinous ligament line", None, [
        fibre([(0.0, 1.6, -0.06), (0.0, 1.45, -0.085), (0.0, 1.25, -0.095), (0.0, 1.05, -0.095)], 0.009, 0.004, 0.8, 0.8,
              lift=0.008)], kind="tendon")
    muscle("Trapezius, middle and lower fibres", "trapsMidLower",
           sheet((0.0, 1.49, -0.072), (0.0, 1.40, -0.088), (0.168, 1.468, -0.03), (0.075, 1.43, -0.1), 4, 0.03, 0.016, 0.4, 0.3)
           + fan((0.0, 1.38, -0.092), (0.0, 1.18, -0.088), (0.075, 1.418, -0.1), 4, 0.028, 0.012, e0=0.3, e1=0.3, peak=0.6),
           k=0.01)
    muscle("Rhomboid major and minor (deep)", "rhomboids",
           sheet((0.004, 1.47, -0.075), (0.004, 1.36, -0.092), (0.065, 1.43, -0.098), (0.07, 1.31, -0.1), 3, 0.03, 0.01, 0.6, 0.6,
                 lift=-0.003))
    muscle("Infraspinatus and teres minor", "rotatorCuff",
           fan((0.075, 1.405, -0.1), (0.1, 1.33, -0.1), (0.172, 1.428, -0.035), 3, 0.03, 0.018, e0=0.5, e1=0.2, peak=0.45))
    muscle("Teres major", "teresMajor", [
        fibre([(0.105, 1.315, -0.095), (0.14, 1.35, -0.07), (0.172, 1.385, -0.02)], 0.028, 0.024, 0.5, 0.2, 0.45)])
    muscle("Latissimus dorsi", "lats",
           fan((0.006, 1.30, -0.098), (0.1, 1.03, -0.06), (0.176, 1.39, -0.006), 7, 0.05, 0.028, e0=0.2, e1=0.15, peak=0.62,
               ins_spread=(0.0, -0.02, 0.0)), k=0.006)
    muscle("Erector spinae", "erectors", [
        fibre([(0.024, 0.95, -0.08), (0.03, 1.12, -0.09), (0.026, 1.38, -0.082)], 0.034, 0.015, 0.5, 0.3, 0.35),
        fibre([(0.05, 0.97, -0.075), (0.058, 1.13, -0.08), (0.06, 1.3, -0.085)], 0.02, 0.018, 0.5, 0.2, 0.35)], k=0.01)
    # ---- hips
    muscle("Gluteus maximus", "gluteMax",
           fan((0.085, 1.02, -0.09), (0.012, 0.86, -0.085), (0.165, 0.845, -0.035), 6, 0.04, 0.028, e0=0.45, e1=0.2, peak=0.42),
           k=0.016)
    muscle("Gluteus medius and minimus", "gluteMedMin",
           fan((0.07, 1.03, -0.075), (0.148, 1.012, 0.035), (0.168, 0.9, -0.01), 4, 0.04, 0.026, e0=0.5, e1=0.2), k=0.012)
    muscle("Tensor fasciae latae", "abductorsTfl", [
        fibre([(0.12, 0.985, 0.06), (0.15, 0.92, 0.05), (0.168, 0.85, 0.025)], 0.028, 0.022, 0.4, 0.3, 0.45)])
    muscle("Iliopsoas and pectineus", "hipFlexors", [
        fibre([(0.075, 0.935, 0.072), (0.07, 0.88, 0.065), (0.055, 0.82, 0.045)], 0.03, 0.022, 0.5, 0.3)])
    # ---- thigh
    muscle("Rectus femoris", "quads", [
        fibre([(0.11, 0.95, 0.068), (0.105, 0.82, 0.085), (0.1, 0.68, 0.085), (0.1, 0.545, 0.06)], 0.044, 0.036, 0.25, 0.3, 0.55)])
    muscle("Vastus lateralis", "quads", [
        fibre([(0.155, 0.875, 0.0), (0.168, 0.74, 0.02), (0.155, 0.62, 0.04), (0.125, 0.545, 0.05)], 0.056, 0.042, 0.3, 0.3, 0.45)])
    muscle("Vastus medialis", "quads", [
        fibre([(0.065, 0.76, 0.045), (0.058, 0.64, 0.05), (0.07, 0.56, 0.05), (0.085, 0.525, 0.05)], 0.044, 0.038, 0.2, 0.35, 0.68)])
    muscle("Sartorius", None, [
        fibre([(0.122, 0.972, 0.07), (0.09, 0.82, 0.072), (0.055, 0.66, 0.03), (0.062, 0.54, -0.015), (0.075, 0.45, -0.01)],
              0.02, 0.013, 0.6, 0.5, 0.5, lift=0.004)], k=0.004)
    muscle("Adductor longus and brevis", "adductors", [
        fibre([(0.03, 0.88, 0.06), (0.045, 0.79, 0.045), (0.065, 0.7, 0.03)], 0.04, 0.028, 0.4, 0.2, 0.4)])
    muscle("Gracilis", "adductors", [
        fibre([(0.022, 0.87, 0.03), (0.035, 0.72, 0.0), (0.06, 0.55, -0.025), (0.075, 0.47, -0.02)], 0.024, 0.016, 0.5, 0.3, 0.4)])
    muscle("Adductor magnus", "adductors", [
        fibre([(0.03, 0.86, -0.03), (0.04, 0.74, -0.035), (0.055, 0.62, -0.03)], 0.05, 0.032, 0.5, 0.3, 0.45)])
    muscle("Biceps femoris", "hamstrings", [
        fibre([(0.075, 0.85, -0.072), (0.11, 0.72, -0.068), (0.135, 0.6, -0.05), (0.14, 0.5, -0.03)], 0.042, 0.034, 0.35, 0.3, 0.45)])
    muscle("Semitendinosus", "hamstrings", [
        fibre([(0.068, 0.85, -0.072), (0.075, 0.72, -0.07), (0.068, 0.6, -0.06), (0.06, 0.5, -0.04)], 0.036, 0.032, 0.35, 0.25, 0.4)])
    muscle("Semimembranosus", "hamstrings", [
        fibre([(0.05, 0.78, -0.055), (0.048, 0.66, -0.055), (0.055, 0.54, -0.045)], 0.042, 0.026, 0.4, 0.4, 0.6)])
    muscle("Iliotibial band", None, [
        fibre([(0.168, 0.84, 0.0), (0.17, 0.7, 0.0), (0.145, 0.53, 0.0)], 0.026, 0.005, 0.8, 0.6, lift=0.026)],
           kind="tendon")
    # ---- lower leg
    muscle("Gastrocnemius, medial head", "calvesGastrocnemius", [
        fibre([(0.078, 0.5, -0.04), (0.068, 0.4, -0.07), (0.08, 0.33, -0.06), (0.095, 0.28, -0.05)], 0.05, 0.042, 0.35, 0.15, 0.36)])
    muscle("Gastrocnemius, lateral head", "calvesGastrocnemius", [
        fibre([(0.124, 0.5, -0.04), (0.132, 0.41, -0.062), (0.12, 0.35, -0.055), (0.105, 0.31, -0.05)], 0.044, 0.034, 0.35, 0.15, 0.34)])
    muscle("Soleus", "calvesSoleus", [
        fibre([(0.1, 0.38, -0.045), (0.1, 0.28, -0.058), (0.1, 0.2, -0.05), (0.1, 0.14, -0.04)], 0.05, 0.018, 0.4, 0.3, 0.5)])
    muscle("Achilles tendon", None, [
        fibre([(0.1, 0.22, -0.05), (0.1, 0.14, -0.045), (0.1, 0.06, -0.045)], 0.018, 0.009, 0.8, 0.8)], kind="tendon")
    muscle("Tibialis anterior", "tibialis", [
        fibre([(0.122, 0.46, 0.035), (0.122, 0.34, 0.042), (0.11, 0.2, 0.04), (0.09, 0.09, 0.045), (0.08, 0.04, 0.07)],
              0.03, 0.024, 0.4, 0.2, 0.3)])
    muscle("Extensor digitorum longus", None, [
        fibre([(0.135, 0.45, 0.02), (0.138, 0.3, 0.025), (0.12, 0.13, 0.035), (0.115, 0.05, 0.08)], 0.02, 0.015, 0.4, 0.3, 0.35)])
    muscle("Fibularis (peroneus) longus", None, [
        fibre([(0.146, 0.47, -0.005), (0.148, 0.34, -0.01), (0.135, 0.18, -0.02), (0.125, 0.09, -0.025)], 0.024, 0.018, 0.4, 0.2, 0.35)])
    muscle("Tibia, bare shin surface", None, [
        fibre([(0.083, 0.46, 0.045), (0.08, 0.3, 0.045), (0.078, 0.14, 0.048), (0.08, 0.075, 0.05)], 0.013, 0.004, 0.7, 0.8,
              lift=0.003)], kind="tendon")
    muscle("Ankle retinaculum", None, [
        fibre([(0.07, 0.085, 0.05), (0.1, 0.09, 0.07), (0.135, 0.085, 0.045)], 0.012, 0.004, 0.8, 0.8, lift=0.004)],
           kind="tendon")
    muscle("Patellar tendon", None, [fibre([(0.1, 0.49, 0.05), (0.1, 0.45, 0.04)], 0.018, 0.007, 0.9, 0.9)], kind="tendon")
    # ---- shoulder and arm
    muscle("Deltoid, anterior head", "deltsFront",
           fan((0.115, 1.47, 0.064), (0.168, 1.482, 0.035), (0.218, 1.31, 0.012), 3, 0.03, 0.034, e0=0.5, e1=0.15, peak=0.4),
           k=0.012)
    muscle("Deltoid, lateral head", "deltsSide",
           fan((0.172, 1.488, 0.018), (0.19, 1.484, -0.03), (0.222, 1.31, 0.0), 3, 0.03, 0.038, e0=0.5, e1=0.15, peak=0.38),
           k=0.012)
    muscle("Deltoid, posterior head", "deltsRear",
           fan((0.115, 1.452, -0.088), (0.175, 1.475, -0.05), (0.218, 1.31, -0.012), 3, 0.03, 0.03, e0=0.5, e1=0.15, peak=0.42),
           k=0.012)
    muscle("Biceps brachii, long head", "biceps", [
        fibre([(0.2, 1.4, 0.03), (0.215, 1.29, 0.045), (0.225, 1.2, 0.04), (0.228, 1.14, 0.02)], 0.03, 0.03, 0.3, 0.25, 0.6)])
    muscle("Biceps brachii, short head", "biceps", [
        fibre([(0.17, 1.4, 0.03), (0.188, 1.29, 0.04), (0.205, 1.2, 0.035), (0.222, 1.14, 0.015)], 0.028, 0.028, 0.3, 0.25, 0.6)])
    muscle("Brachialis", "brachialis", [
        fibre([(0.232, 1.28, 0.0), (0.245, 1.2, 0.008), (0.24, 1.13, 0.005)], 0.03, 0.02, 0.4, 0.3, 0.55),
        fibre([(0.198, 1.25, 0.0), (0.2, 1.17, -0.005), (0.215, 1.12, 0.0)], 0.022, 0.014, 0.4, 0.3, 0.55)])
    muscle("Triceps brachii, long head", "tricepsLong", [
        fibre([(0.16, 1.39, -0.04), (0.188, 1.28, -0.055), (0.205, 1.19, -0.05), (0.218, 1.15, -0.045)], 0.035, 0.032, 0.35, 0.25, 0.45)])
    muscle("Triceps brachii, lateral head", "tricepsLateralMedial", [
        fibre([(0.208, 1.38, -0.028), (0.232, 1.29, -0.04), (0.232, 1.21, -0.045), (0.224, 1.17, -0.045)], 0.03, 0.03, 0.35, 0.2, 0.42)])
    muscle("Triceps brachii, medial head", "tricepsLateralMedial", [
        fibre([(0.198, 1.23, -0.035), (0.205, 1.17, -0.042), (0.215, 1.14, -0.04)], 0.024, 0.016, 0.4, 0.3)])
    muscle("Triceps tendon", None, [fibre([(0.214, 1.21, -0.052), (0.222, 1.15, -0.05), (0.226, 1.12, -0.045)], 0.03, 0.006,
                                          0.9, 0.7, lift=0.008)], kind="tendon")
    # ---- forearm
    muscle("Brachioradialis", "forearmFlexors", [
        fibre([(0.244, 1.2, 0.0), (0.255, 1.1, 0.02), (0.268, 0.98, 0.022), (0.28, 0.89, 0.024)], 0.028, 0.024, 0.4, 0.15, 0.3)])
    muscle("Wrist flexors (flexor carpi radialis, palmaris longus, flexor carpi ulnaris)", "forearmFlexors", [
        fibre([(0.206, 1.118, -0.015), (0.235, 1.02, 0.005), (0.258, 0.94, 0.015), (0.274, 0.885, 0.02)], 0.034, 0.024, 0.4, 0.15, 0.3),
        fibre([(0.206, 1.112, -0.04), (0.232, 1.01, -0.03), (0.258, 0.93, -0.015), (0.276, 0.88, -0.004)], 0.024, 0.018, 0.4, 0.15, 0.3)])
    muscle("Wrist extensors (extensor carpi radialis, extensor digitorum, extensor carpi ulnaris)", "forearmExtensors", [
        fibre([(0.256, 1.16, -0.01), (0.268, 1.04, 0.002), (0.28, 0.93, 0.006), (0.29, 0.88, 0.008)], 0.022, 0.018, 0.4, 0.15, 0.3),
        fibre([(0.25, 1.11, -0.036), (0.268, 1.0, -0.028), (0.283, 0.91, -0.012), (0.29, 0.88, -0.004)], 0.03, 0.02, 0.4, 0.15, 0.3)])

# ---------------------------------------------------------------- entities and the field


def entities():
    """Every labelled piece: (name, region, kind, side, field object, union k)."""
    out = [("Head", None, "skin", "C", HEAD, 0.016),
           ("Body", None, "base", "C", TORSO_DEEP, 0.03)]
    for side, mir in (("L", False), ("R", True)):
        for name, g, kind in (("Shoulder and arm", ARM, "base"), ("Leg", THIGH_LEG, "base"), ("Hand", HAND, "skin"),
                              ("Foot", FOOT, "skin"), ("Patella", PATELLA, "tendon")):
            out.append((name, None, kind, side, g.mirrored() if mir else g, 0.02))
        for mu in MUSCLES:
            fibres = [f.mirrored() for f in mu["fibres"]] if mir else mu["fibres"]
            out.append((mu["name"], mu["region"], mu["kind"], side, Group(fibres, k=mu["k"]), mu["k"]))
    return out


def build_field(ents):
    shape = np.ceil((HI - LO) / VOX).astype(int) + 1
    G = np.full(shape, 1.0, np.float32)
    for idx, (name, region, kind, side, g, k) in enumerate(ents):
        lo = np.maximum(((g.lo - 0.02 - LO) / VOX).astype(int), 0)
        hi = np.minimum(((g.hi + 0.02 - LO) / VOX).astype(int) + 1, shape)
        if np.any(hi <= lo):
            continue
        axes = [LO[i] + VOX * np.arange(lo[i], hi[i]) for i in range(3)]
        X, Y, Z = np.meshgrid(*axes, indexing="ij")
        P = np.stack([X.ravel(), Y.ravel(), Z.ravel()], 1)
        d = np.empty(len(P), np.float32)
        for s in range(0, len(P), 60000):
            d[s:s + 60000] = g.sdf(P[s:s + 60000])
        d = d.reshape(X.shape)
        sub = G[lo[0]:hi[0], lo[1]:hi[1], lo[2]:hi[2]]
        kk = 0.004 if kind in ("muscle", "tendon") else 0.02
        G[lo[0]:hi[0], lo[1]:hi[1], lo[2]:hi[2]] = smin(sub, d, kk)
    return G


LEAN = 0.0028  # metres taken off every muscle surface for a leaner, more defined build (not head, hands, feet)


def ramp(x, a, b):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def lean_field(shape):
    x = LO[0] + VOX * np.arange(shape[0])
    y = LO[1] + VOX * np.arange(shape[1])
    X, Y = np.meshgrid(x, y, indexing="ij")
    keep = (1 - ramp(Y, 1.54, 1.58)) * ramp(Y, 0.09, 0.13) * (1 - ramp(np.abs(X), 0.262, 0.285) * (1 - ramp(Y, 0.86, 0.9)))
    return (LEAN * keep)[:, :, None].astype(np.float32)


def mesh_field(G):
    from skimage.measure import marching_cubes
    import pyfqmr
    from scipy.ndimage import map_coordinates
    G = G + lean_field(G.shape)
    V, F, _, _ = marching_cubes(G, 0.0, spacing=(VOX, VOX, VOX))
    V = V + LO
    print("marching cubes:", len(V), "verts", len(F), "tris")
    s = pyfqmr.Simplify()
    s.setMesh(V, F)
    s.simplify_mesh(target_count=TARGET_TRIS, aggressiveness=6, preserve_border=True, verbose=0)
    V, F, _ = s.getMesh()
    print("simplified:", len(V), "verts", len(F), "tris")
    # normals from the field gradient: smooth and exact across part boundaries
    gx, gy, gz = np.gradient(G)
    idx = ((V - LO) / VOX).T
    N = np.stack([map_coordinates(g, idx, order=1) for g in (gx, gy, gz)], 1)
    N /= np.linalg.norm(N, axis=1, keepdims=True) + 1e-12
    # winding: make (b-a)x(c-a) agree with the outward normal
    fn = np.cross(V[F[:, 1]] - V[F[:, 0]], V[F[:, 2]] - V[F[:, 0]])
    if (fn * N[F[:, 0]]).sum() < 0:
        F = F[:, [0, 2, 1]]
    return V.astype(np.float64), F.astype(np.int64), N


def label(V, ents):
    best = np.full(len(V), np.inf); lab = np.full(len(V), -1)
    for idx, (name, region, kind, side, g, k) in enumerate(ents):
        inside = np.all((V > g.lo - 0.03) & (V < g.hi + 0.03), 1)
        if not inside.any():
            continue
        d = g.sdf(V[inside])
        if kind in ("base", "skin"):
            d = d + 0.003  # muscles win ties at the surface
        sel = np.where(inside)[0]
        better = d < best[sel]
        best[sel[better]] = d[better]; lab[sel[better]] = idx
    return lab


def split(V, F, N, lab, ents):
    tri_lab = lab[F]
    # majority vote per triangle
    a, b, c = tri_lab[:, 0], tri_lab[:, 1], tri_lab[:, 2]
    tl = np.where(b == c, b, a)
    parts = []
    for idx in np.unique(tl):
        if idx < 0:
            continue
        Fi = F[tl == idx]
        used, inv = np.unique(Fi.ravel(), return_inverse=True)
        name, region, kind, side, g, k = ents[idx]
        Vp = V[used]; Np = N[used]
        n = Np.mean(0)
        parts.append(dict(ent=idx, name=name, region=region, kind=kind, side=side, V=Vp, N=Np, F=inv.reshape(-1, 3),
                          facing=math.atan2(n[0], n[2]), centreY=float(Vp[:, 1].mean())))
    # merge tiny fragments into nothing (rare label noise)
    return [p for p in parts if len(p["F"]) >= 6]

def integrate(V, F, D):
    """Scalar field whose change along every mesh edge best matches direction field D (least squares)."""
    from scipy.sparse import coo_matrix
    from scipy.sparse.linalg import lsqr
    E = np.unique(np.sort(np.concatenate([F[:, [0, 1]], F[:, [1, 2]], F[:, [2, 0]]]), 1), axis=0)
    i, j = E[:, 0], E[:, 1]
    Dm = D[i] + D[j] * np.sign((D[i] * D[j]).sum(1) + 1e-9)[:, None]
    Dm /= np.linalg.norm(Dm, axis=1, keepdims=True) + 1e-12
    rhs = ((V[j] - V[i]) * Dm).sum(1)
    n = len(E)
    A = coo_matrix((np.concatenate([-np.ones(n), np.ones(n), [1.0]]),
                    (np.concatenate([np.arange(n), np.arange(n), [n]]), np.concatenate([i, j, [0]]))),
                   shape=(n + 1, len(V))).tocsr()
    return lsqr(A, np.concatenate([rhs, [0.0]]), atol=1e-8, btol=1e-8, iter_lim=4000)[0]


def neighbours(n, F):
    nb = [[] for _ in range(n)]
    for a, b, c in F:
        nb[a] += [b, c]; nb[b] += [a, c]; nb[c] += [a, b]
    return nb


def cut(V, N, UV, F, f):
    """Split triangles along the zero line of per-vertex field f. Returns new arrays and a per-triangle side (f < 0)."""
    V, N, UV, f = list(V), list(N), list(UV), list(f)
    cache = {}

    def mid(a, b):
        key = (min(a, b), max(a, b))
        if key not in cache:
            t = f[a] / (f[a] - f[b])
            V.append(V[a] + (V[b] - V[a]) * t)
            nn = N[a] + (N[b] - N[a]) * t
            N.append(nn / (np.linalg.norm(nn) + 1e-12))
            UV.append(UV[a] + (UV[b] - UV[a]) * t)
            f.append(0.0)
            cache[key] = len(V) - 1
        return cache[key]

    tris, side = [], []
    for tri in F:
        neg = [f[v] < 0 for v in tri]
        if all(neg) or not any(neg):
            tris.append(tri); side.append(neg[0]); continue
        # rotate so the lone vertex comes first
        lone = [k for k in range(3) if neg[k] != (sum(neg) == 2)][0] if sum(neg) in (1, 2) else 0
        a, b, c = tri[lone], tri[(lone + 1) % 3], tri[(lone + 2) % 3]
        ab, ac = mid(a, b), mid(a, c)
        lone_neg = f[a] < 0
        tris.append([a, ab, ac]); side.append(lone_neg)
        tris.append([ab, b, c]); side.append(not lone_neg)
        tris.append([ab, c, ac]); side.append(not lone_neg)
    return np.array(V), np.array(N), np.array(UV), np.array(tris), np.array(side)


def fibre_attrs(parts, ents):
    """Per-vertex fibre direction -> texture coordinates for the striation texture, and white tendon ends.

    u runs across the fibres and v along them (metres, integrated over the mesh so the texture flows smoothly),
    so a texture that varies along u draws lines parallel to the muscle fibres. Muscle pieces are cut along a
    smooth line into belly and tendon sub-pieces."""
    out = []
    for p in parts:
        V, N, F = p["V"], p["N"], p["F"]
        g = ents[p["ent"]][4]
        prims = getattr(g, "prims", [g])
        if p["kind"] not in ("muscle", "tendon") or not hasattr(prims[0], "locate"):
            p["UV"] = np.zeros((len(V), 2)); out.append(p); continue
        best = np.full(len(V), np.inf); T = np.zeros((len(V), 3)); TL = np.zeros(len(V))
        for fb in prims:
            d, sv, tv = fb.locate(V)
            b = d < best
            best[b] = d[b]; T[b] = tv[b]
            # tendon length at each end grows as the end tapers
            TL[b] = np.where(sv[b] < 0.5, sv[b] / (0.15 * (1 - fb.e0) + 1e-6), (1 - sv[b]) / (0.15 * (1 - fb.e1) + 1e-6))
        nb = neighbours(len(V), F)
        for _ in range(4):
            T2 = T.copy()
            for i, ns in enumerate(nb):
                if ns:
                    q = T[ns]; q = q * np.sign((q @ T[i]) + 1e-9)[:, None]
                    T2[i] = T[i] + q.mean(0)
            T = T2 - (T2 * N).sum(1, keepdims=True) * N
            T /= np.linalg.norm(T, axis=1, keepdims=True) + 1e-12
        B = np.cross(T, N); B /= np.linalg.norm(B, axis=1, keepdims=True) + 1e-12
        UV = np.stack([integrate(V, F, B), integrate(V, F, T)], 1)
        p["UV"] = UV
        if p["kind"] == "muscle":
            fld = np.minimum(TL, 2.0) - 1.0
            for _ in range(6):
                fld = np.array([0.5 * fld[i] + 0.5 * fld[ns].mean() if ns else fld[i] for i, ns in enumerate(nb)])
            fld = np.where(np.abs(fld) < 1e-4, 1e-4, fld)
            if (fld < 0).any() and (fld > 0).any():
                V2, N2, UV2, F2, side = cut(V, N, UV, F, fld)
                for sel, kind in ((~side, "muscle"), (side, "tendon")):
                    Fi = F2[sel]
                    if len(Fi) < 6:
                        continue
                    used, inv = np.unique(Fi.ravel(), return_inverse=True)
                    q = dict(p); q.update(kind=kind, V=V2[used], N=N2[used], UV=UV2[used], F=inv.reshape(-1, 3))
                    out.append(q)
                continue
        out.append(p)
    return out

# Arm pose: the sculpt is built with arms hanging and palms facing the thighs; posing turns it into a relaxed
# A-pose with the palms forward (like an anatomy figure). Left-side joints; the right side is mirrored.
SHOULDER = np.array([0.178, 1.432, -0.005])
ELBOW = np.array([0.228, 1.126, -0.024])
WRIST = np.array([0.284, 0.868, 0.013])
ABDUCT_DEG = 12.0
SUPINATE_DEG = 85.0
ARM_PARTS = {"Shoulder and arm", "Hand", "Deltoid, anterior head", "Deltoid, lateral head", "Deltoid, posterior head",
             "Biceps brachii, long head", "Biceps brachii, short head", "Brachialis", "Triceps brachii, long head",
             "Triceps brachii, lateral head", "Triceps brachii, medial head", "Triceps tendon", "Brachioradialis",
             "Wrist extensors (extensor carpi radialis, extensor digitorum, extensor carpi ulnaris)",
             "Wrist flexors (flexor carpi radialis, palmaris longus, flexor carpi ulnaris)"}


def rodrigues(axis, ang):
    """Rotation matrices (n,3,3) about a unit axis by angles ang (n,)."""
    k = axis / np.linalg.norm(axis)
    K = np.array([[0, -k[2], k[1]], [k[2], 0, -k[0]], [-k[1], k[0], 0]])
    c, s_ = np.cos(ang)[:, None, None], np.sin(ang)[:, None, None]
    return np.eye(3)[None] + s_ * K[None] + (1 - c) * (K @ K)[None]


def pose(parts):
    fore = WRIST - ELBOW
    u = fore / np.linalg.norm(fore)
    # supination direction: the palm (facing medial, -x) must end up facing forward (+z)
    test = rodrigues(u, np.array([math.radians(SUPINATE_DEG)]))[0] @ np.array([-1.0, 0, 0])
    sup = math.radians(SUPINATE_DEG) * (1 if test[2] > 0 else -1)
    a = (ELBOW - SHOULDER) / np.linalg.norm(ELBOW - SHOULDER)
    for p in parts:
        if p["name"] not in ARM_PARTS:
            continue
        M = np.array([1.0 if p["side"] == "L" else -1.0, 1, 1])
        V, N = p["V"] * M, p["N"] * M
        # twist the forearm progressively from elbow to wrist; the hand turns fully
        t = ((V - ELBOW) @ u) / np.linalg.norm(fore)
        ws = ramp(t, 0.0, 1.0) if p["name"] != "Hand" else np.ones(len(V))
        R = rodrigues(u, sup * ws)
        V = np.einsum("nij,nj->ni", R, V - ELBOW) + ELBOW
        N = np.einsum("nij,nj->ni", R, N)
        # raise the whole arm sideways about the shoulder; fade out toward the shoulder top and the scapula
        along = (V - SHOULDER) @ a
        wa = ramp(along, -0.03, 0.07) * ramp(V[:, 0], 0.13, 0.17)
        R = rodrigues(np.array([0, 0, 1.0]), math.radians(ABDUCT_DEG) * wa)
        V = np.einsum("nij,nj->ni", R, V - SHOULDER) + SHOULDER
        N = np.einsum("nij,nj->ni", R, N)
        N /= np.linalg.norm(N, axis=1, keepdims=True) + 1e-12
        p["V"], p["N"] = V * M, N * M
        n = p["N"].mean(0)
        p["facing"] = math.atan2(n[0], n[2]); p["centreY"] = float(p["V"][:, 1].mean())
    return parts

# ---------------------------------------------------------------- Swift export

SCALE = 16000.0


def swift(path, parts):
    lines = ["// Generated by docs/anatomy/sculpt3d.py. Edit the Python source and regenerate.", "",
             "enum Body3DData {",
             "    /// One labelled piece of the sculpted body. Positions are Int16 triples (metres x scale),",
             "    /// normals are Int8 triples (x 127), triangles are UInt16 index triples. All base64.",
             "    struct Part {",
             "        let name: String", "        let region: String?", "        let kind: Kind", "        let side: Side",
             "        /// Yaw (radians) that turns this part toward the camera, and its centre height.",
             "        let facing: Float", "        let centreY: Float",
             "        let positions: String", "        let normals: String", "        let indices: String",
             "        /// Int16 pairs (metres x scale): across and along the muscle fibres, for the striation texture.",
             "        let fibreUV: String", "    }",
             "    enum Kind { case base, skin, muscle, tendon }",
             "    enum Side: String { case left = \"L\", right = \"R\", centre = \"C\" }", "",
             f"    static let scale: Float = {SCALE:g}", "",
             "    static let parts: [Part] = ["]
    side_name = {"L": "left", "R": "right", "C": "centre"}
    for p in parts:
        q = np.round(p["V"] * SCALE).astype("<i2").tobytes()
        nq = np.round(p["N"] * 127).astype("<i1").tobytes()
        iq = p["F"].astype("<u2").tobytes()
        uq = np.round(p["UV"] * SCALE).astype("<i2").tobytes()
        region = f'"{p["region"]}"' if p["region"] else "nil"
        lines.append(f'        Part(name: "{p["name"]}", region: {region}, kind: .{p["kind"]}, side: .{side_name[p["side"]]}, '
                     f'facing: {p["facing"]:.3f}, centreY: {p["centreY"]:.3f},')
        lines.append(f'             positions: "{base64.b64encode(q).decode()}",')
        lines.append(f'             normals: "{base64.b64encode(nq).decode()}",')
        lines.append(f'             indices: "{base64.b64encode(iq).decode()}",')
        lines.append(f'             fibreUV: "{base64.b64encode(uq).decode()}"),')
    lines += ["    ]", "}"]
    open(path, "w").write("\n".join(lines) + "\n")

# ---------------------------------------------------------------- preview renderer


UV_TILE = (0.06, 0.15)  # metres covered by one texture tile across / along the fibres (Body3DView uses the same)


def fibre_texture(n=256, seed=7):
    """Tileable striation texture: fine grooves running along v (the fibre direction), gently wavy."""
    rng = np.random.default_rng(seed)
    x = np.arange(n)[None, :].astype(float); y = np.arange(n)[:, None].astype(float)
    wob = sum(rng.uniform(0.3, 1.0) * np.sin(2 * np.pi * (k * y / n + rng.uniform())) for k in (1, 2, 3))
    xs = (x + wob) % n
    val = np.zeros((n, n))
    pos = 0.0
    while pos < n - 4:
        w = rng.uniform(1.0, 2.2); depth = rng.uniform(0.5, 1.0)
        d = np.abs(((xs - pos) + n / 2) % n - n / 2)
        val = np.maximum(val, depth * np.exp(-(d / w) ** 2))
        pos += rng.uniform(5.0, 10.0)
    # occasional breaks along the fibre so lines read as bundles, not a barcode
    breaks = 0.75 + 0.25 * np.sin(2 * np.pi * (2 * y / n + 3 * x / n))
    tex = 1.0 - 0.32 * val * breaks
    return np.clip(tex * 255, 0, 255).astype(np.uint8)


FIBRE_TEX = None


def stripe(uv, kind):
    global FIBRE_TEX
    if FIBRE_TEX is None:
        FIBRE_TEX = fibre_texture()
    n = FIBRE_TEX.shape[0]
    xi = np.floor(uv[:, 0] / UV_TILE[0] * n).astype(int) % n
    yi = np.floor(uv[:, 1] / UV_TILE[1] * n).astype(int) % n
    v = FIBRE_TEX[yi, xi] / 255.0
    return 1 - (1 - v) * (0.45 if kind == "tendon" else 1.0)


def colour(p, scheme, ratios=None):
    k = p["kind"]
    if scheme == "reference":
        return np.array({"skin": (214, 152, 132), "tendon": (240, 232, 216), "base": (150, 62, 52)}.get(k, (198, 86, 68)), float)
    if scheme == "sculpt":
        return np.array([168, 168, 172.0])
    if k == "skin":
        return np.array([226, 214, 204.0])
    if k == "tendon":
        return np.array([236, 228, 214.0])
    if k == "base":
        return np.array([150, 70, 62.0]) if scheme == "anatomy" else np.array([204, 196, 194.0])
    if scheme == "anatomy":
        return np.array([190, 82, 70.0]) if p["region"] else np.array([176, 90, 78.0])
    if scheme == "load" and ratios is not None:
        return load_colour(ratios.get(p["region"], 0.0))
    return np.array([222, 214, 212.0])


def load_colour(r):
    stops = [(0, (0.99, 0.90, 0.84)), (0.35, (0.96, 0.66, 0.52)), (0.7, (0.86, 0.33, 0.24)), (1.0, (0.64, 0.10, 0.10)), (1.3, (0.36, 0.03, 0.06))]
    r = min(max(r, 0), 1.3)
    for i in range(1, len(stops)):
        if r <= stops[i][0]:
            a, b = stops[i - 1], stops[i]; t = (r - a[0]) / (b[0] - a[0])
            return np.array([a[1][j] + (b[1][j] - a[1][j]) * t for j in range(3)]) * 255
    return np.array(stops[-1][1]) * 255


def render(parts, yaw_deg, W=420, H=860, scheme="sculpt", pitch_deg=3, ratios=None, bg=(246, 246, 246)):
    from PIL import Image
    yaw, pitch = math.radians(yaw_deg), math.radians(pitch_deg)
    Ry = np.array([[math.cos(yaw), 0, math.sin(yaw)], [0, 1, 0], [-math.sin(yaw), 0, math.cos(yaw)]])
    Rx = np.array([[1, 0, 0], [0, math.cos(pitch), -math.sin(pitch)], [0, math.sin(pitch), math.cos(pitch)]])
    R = Rx @ Ry
    depth = np.full(H * W, -np.inf); img = np.tile(np.array(bg, float), (H * W, 1))
    lights = [(np.array([0.4, 0.55, 0.75]), 0.62), (np.array([-0.6, 0.2, 0.5]), 0.22), (np.array([0.0, 0.4, -1.0]), 0.18)]
    k = max(4, H // 140)
    bary = np.array([(a / k, b / k, 1 - a / k - b / k) for a in range(k + 1) for b in range(k + 1 - a)])
    for p in parts:
        V = (p["V"] - [0, 0.9, 0]) @ R.T + [0, 0.9, 0]
        N = p["N"] @ R.T
        F = p["F"]
        A, B, C = V[F[:, 0]], V[F[:, 1]], V[F[:, 2]]
        fn = np.cross(B - A, C - A)
        keep = fn[:, 2] > 0
        F = F[keep]
        A, B, C = V[F[:, 0]], V[F[:, 1]], V[F[:, 2]]
        pts = bary[:, 0, None, None] * A + bary[:, 1, None, None] * B + bary[:, 2, None, None] * C
        nrm = bary[:, 0, None, None] * N[F[:, 0]] + bary[:, 1, None, None] * N[F[:, 1]] + bary[:, 2, None, None] * N[F[:, 2]]
        UV = p.get("UV")
        if UV is not None and scheme != "sculpt" and p["kind"] in ("muscle", "tendon"):
            uvp = (bary[:, 0, None, None] * UV[F[:, 0]] + bary[:, 1, None, None] * UV[F[:, 1]]
                   + bary[:, 2, None, None] * UV[F[:, 2]]).reshape(-1, 2)
        else:
            uvp = None
        pts = pts.reshape(-1, 3); nrm = nrm.reshape(-1, 3)
        nrm /= np.linalg.norm(nrm, axis=1, keepdims=True) + 1e-12
        px = ((pts[:, 0] / 1.0 + 0.5) * W).astype(int)
        py = ((1.86 - pts[:, 1]) / 1.88 * H).astype(int)
        ok = (px >= 0) & (px < W) & (py >= 0) & (py < H)
        idx = py[ok] * W + px[ok]; z = pts[ok, 2]; nn = nrm[ok]
        st = stripe(uvp[ok], p["kind"]) if uvp is not None else np.ones(len(z))
        shade = 0.28 + sum(w * np.clip(nn @ (l / np.linalg.norm(l)), 0, 1) for l, w in lights)
        h = np.array([0.4, 0.55, 0.75]); h = h / np.linalg.norm(h) + [0, 0, 1]; h /= np.linalg.norm(h)
        spec = np.clip(nn @ h, 0, 1) ** 24 * (0.22 if scheme == "sculpt" else 0.15)
        col = colour(p, scheme, ratios)[None] * (shade * st)[:, None] + 255 * spec[:, None]
        order = np.argsort(z)
        idx, z, col = idx[order], z[order], col[order]
        better = z > depth[idx]
        depth[idx[better]] = z[better]; img[idx[better]] = col[better]
    return Image.fromarray(np.clip(img, 0, 255).reshape(H, W, 3).astype("uint8"))


def contact(parts, path, scheme="sculpt", views=((0, 3), (35, 5), (180, 3), (-145, 5), (90, 0)), W=380, H=780, ratios=None):
    from PIL import Image
    ims = [render(parts, y, W, H, scheme, pch, ratios) for y, pch in views]
    out = Image.new("RGB", (W * len(ims), H), (246, 246, 246))
    for i, im in enumerate(ims):
        out.paste(im, (i * W, 0))
    out.save(path)


def build():
    t0 = time.time()
    define_muscles()
    ents = entities()
    print(len(ents), "entities; muscles defined in", round(time.time() - t0, 1), "s")
    G = build_field(ents)
    print("field", G.shape, round(time.time() - t0, 1), "s")
    V, F, N = mesh_field(G)
    lab = label(V, ents)
    parts = split(V, F, N, lab, ents)
    parts = fibre_attrs(parts, ents)
    parts = pose(parts)
    print(len(parts), "parts", round(time.time() - t0, 1), "s")
    return parts


if __name__ == "__main__":
    parts = build()
    import pickle
    pickle.dump(parts, open("/tmp/koach_parts.pkl", "wb"))
    swift(sys.argv[1], parts)
    if len(sys.argv) > 2:
        contact(parts, sys.argv[2] + "-sculpt.png", "sculpt")
        contact(parts, sys.argv[2] + "-anatomy.png", "anatomy")
        contact(parts, sys.argv[2] + "-reference.png", "reference")
    import os
    from PIL import Image
    tex_dir = os.path.join(os.path.dirname(os.path.abspath(sys.argv[1])), "../../Assets.xcassets/MuscleFibre.imageset")
    os.makedirs(tex_dir, exist_ok=True)
    Image.fromarray(fibre_texture()).save(os.path.join(tex_dir, "MuscleFibre.png"))
    open(os.path.join(tex_dir, "Contents.json"), "w").write(
        '{\n  "images" : [ { "filename" : "MuscleFibre.png", "idiom" : "universal" } ],\n'
        '  "info" : { "author" : "xcode", "version" : 1 }\n}\n')
