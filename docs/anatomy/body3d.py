"""Koach 3D body, v2: an original, anatomy-informed muscle model built from code.

How it is built
- The base body (bone, fascia and skin underneath) is a set of lofted tubes: a torso whose cross-sections are
  keyed by height, limb segments between joints, a neck, and a few ellipsoids (head, hands, feet, kneecaps).
- Every muscle head is a "patch" that sits on one of those surfaces. A patch is described by keyframes along
  its length: where it starts and ends across the surface and how thick its belly is. Edges taper into the
  surface, so neighbouring heads show the grooves between them, like an anatomy chart.
- Each patch carries its anatomical name and the training region (Muscle raw value in the app) it counts
  towards. Decorative structures (tendons, serratus, sartorius...) have no region.
- Muscles are described on the body's left side (x > 0) and mirrored in the app.

The layout follows standard human anatomy (origins, insertions and the order of the heads); no third-party
mesh, illustration or text is used. Units: about 1.85 tall, y up, z toward the viewer, x toward the body's left.

Run:  python3 docs/anatomy/body3d.py Koach/Features/Anatomy/Body3DData.swift [preview.png]
"""
import base64, math, sys
import numpy as np

# ---------------------------------------------------------------- curves

def pchip(xs, ys, x):
    """Shape-preserving cubic interpolation (no overshoot), vectorised over x."""
    xs = np.asarray(xs, float); ys = np.asarray(ys, float); x = np.clip(np.asarray(x, float), xs[0], xs[-1])
    if len(xs) == 1:
        return np.full_like(x, ys[0])
    h = np.diff(xs); d = np.diff(ys) / h
    m = np.zeros_like(ys)
    for k in range(1, len(xs) - 1):
        if d[k - 1] * d[k] > 0:
            w1, w2 = 2 * h[k] + h[k - 1], h[k] + 2 * h[k - 1]
            m[k] = (w1 + w2) / (w1 / d[k - 1] + w2 / d[k])
    m[0], m[-1] = d[0], d[-1]
    i = np.clip(np.searchsorted(xs, x) - 1, 0, len(xs) - 2)
    t = (x - xs[i]) / h[i]
    h00 = 2 * t**3 - 3 * t**2 + 1; h10 = t**3 - 2 * t**2 + t; h01 = -2 * t**3 + 3 * t**2; h11 = t**3 - t**2
    return h00 * ys[i] + h10 * h[i] * m[i] + h01 * ys[i + 1] + h11 * h[i] * m[i + 1]


def rad(deg):
    return np.radians(deg)

# ---------------------------------------------------------------- surfaces
# All surfaces share one angle convention, seen from the body's left side:
#   0 deg = lateral (+x), 90 = front (+z), 180 = medial, 270 (or -90) = back.


class Torso:
    # (y, half width a, half depth b, z centre)
    KEYS = [(0.80, 0.0, 0.0, -0.01), (0.808, 0.07, 0.05, -0.01), (0.825, 0.11, 0.072, -0.012),
            (0.86, 0.14, 0.085, -0.012), (0.93, 0.148, 0.088, -0.01), (1.00, 0.14, 0.082, -0.005),
            (1.08, 0.116, 0.078, 0.0), (1.16, 0.114, 0.08, 0.005), (1.24, 0.128, 0.088, 0.01),
            (1.32, 0.145, 0.097, 0.012), (1.40, 0.158, 0.097, 0.01), (1.46, 0.158, 0.088, 0.0),
            (1.50, 0.122, 0.074, -0.008), (1.535, 0.088, 0.06, -0.012), (1.57, 0.058, 0.048, -0.012), (1.598, 0.04, 0.038, -0.012),
            (1.612, 0.0, 0.0, -0.012)]
    lo, hi = 0.80, 1.612

    def point(self, y, th):
        k = np.array(self.KEYS)
        a = pchip(k[:, 0], k[:, 1], y); b = pchip(k[:, 0], k[:, 2], y); zc = pchip(k[:, 0], k[:, 3], y)
        th = rad(th)
        return np.stack([a * np.cos(th), np.broadcast_to(y, np.shape(a)).astype(float), zc + b * np.sin(th)], -1)

    def axis_point(self, y):
        k = np.array(self.KEYS)
        return np.stack([np.zeros_like(y), y, pchip(k[:, 0], k[:, 3], y)], -1)


class Limb:
    """A tube from p0 (top joint) to p1 (bottom joint). keys: (t, radius lateral, radius front-back)."""

    def __init__(self, p0, p1, keys):
        self.p0, self.p1 = np.array(p0, float), np.array(p1, float)
        v = self.p1 - self.p0
        self.L = np.linalg.norm(v); self.A = v / self.L
        lat = np.array([1.0, 0, 0]); lat = lat - lat.dot(self.A) * self.A
        self.X = lat / np.linalg.norm(lat)
        self.Z = np.cross(self.A, self.X)
        if self.Z[2] < 0:
            self.Z = -self.Z
        self.keys = np.array(keys, float)
        self.c0 = self.keys[0, 1:].mean() / self.L
        self.c1 = self.keys[-1, 1:].mean() / self.L
        self.lo, self.hi = -self.c0, 1 + self.c1

    def radii(self, t):
        k = self.keys
        rx = pchip(k[:, 0], k[:, 1], t); rz = pchip(k[:, 0], k[:, 2], t)
        cap = np.ones_like(np.asarray(t, float))
        cap = np.where(t < 0, np.sqrt(np.clip(1 - (t / self.c0) ** 2, 0, 1)), cap)
        cap = np.where(t > 1, np.sqrt(np.clip(1 - ((t - 1) / self.c1) ** 2, 0, 1)), cap)
        return rx * cap, rz * cap

    def point(self, t, th):
        t = np.asarray(t, float)
        rx, rz = self.radii(t)
        th = rad(th)
        c = self.p0 + t[..., None] * self.L * self.A
        return c + (rx * np.cos(th))[..., None] * self.X + (rz * np.sin(th))[..., None] * self.Z

    def axis_point(self, t):
        return self.p0 + np.asarray(t, float)[..., None] * self.L * self.A


class Blob:
    """An ellipsoid. t runs 0 (top) to 1 (bottom); rotation in degrees about x, y, z."""

    def __init__(self, c, r, rot=(0, 0, 0)):
        self.c, self.r = np.array(c, float), np.array(r, float)
        rx, ry, rz = map(math.radians, rot)
        X = np.array([[1, 0, 0], [0, math.cos(rx), -math.sin(rx)], [0, math.sin(rx), math.cos(rx)]])
        Y = np.array([[math.cos(ry), 0, math.sin(ry)], [0, 1, 0], [-math.sin(ry), 0, math.cos(ry)]])
        Z = np.array([[math.cos(rz), -math.sin(rz), 0], [math.sin(rz), math.cos(rz), 0], [0, 0, 1]])
        self.R = Z @ Y @ X
        self.lo, self.hi = 0.0, 1.0

    def point(self, t, th):
        phi = np.pi * np.asarray(t, float); th = rad(th)
        local = np.stack([self.r[0] * np.sin(phi) * np.cos(th), self.r[1] * np.cos(phi),
                          self.r[2] * np.sin(phi) * np.sin(th)], -1)
        return self.c + local @ self.R.T

    def axis_point(self, t):
        return np.broadcast_to(self.c, np.shape(t) + (3,))


def normals(surf, t, th):
    e = 1e-4
    dt = surf.point(t + e, th) - surf.point(t - e, th)
    dth = surf.point(t, th + 0.05) - surf.point(t, th - 0.05)
    n = np.cross(dth, dt)
    out = surf.point(t, th) - surf.axis_point(t)
    n = np.where((n * out).sum(-1, keepdims=True) < 0, -n, n)
    ln = np.linalg.norm(n, axis=-1, keepdims=True)
    bad = ln[..., 0] < 1e-9
    n = np.where(bad[..., None], out, n)
    return n / (np.linalg.norm(n, axis=-1, keepdims=True) + 1e-12)

# ---------------------------------------------------------------- body

TORSO = Torso()
NECK = Limb((0, 1.70, 0.0), (0, 1.50, -0.006), [(0, 0.046, 0.048), (0.5, 0.05, 0.05), (1, 0.06, 0.056)])
UPPER_ARM = Limb((0.205, 1.49, -0.008), (0.268, 1.195, -0.022),
                 [(0, 0.042, 0.044), (0.15, 0.04, 0.042), (0.5, 0.034, 0.036), (1, 0.028, 0.028)])
FOREARM = Limb((0.268, 1.195, -0.022), (0.328, 0.955, 0.018),
               [(0, 0.029, 0.026), (0.3, 0.028, 0.024), (0.65, 0.021, 0.018), (1, 0.019, 0.013)])
THIGH = Limb((0.088, 0.93, 0.0), (0.098, 0.50, 0.008),
             [(0, 0.066, 0.068), (0.3, 0.06, 0.062), (0.7, 0.048, 0.048), (1, 0.04, 0.042)])
SHIN = Limb((0.098, 0.50, 0.008), (0.098, 0.085, -0.012),
            [(0, 0.042, 0.042), (0.25, 0.044, 0.046), (0.6, 0.033, 0.033), (1, 0.022, 0.022)])
HEAD = Blob((0, 1.775, -0.004), (0.078, 0.1, 0.092))
JAW = Blob((0, 1.708, 0.03), (0.056, 0.05, 0.062), (14, 0, 0))
SHOULDER = Blob((0.19, 1.472, -0.006), (0.046, 0.046, 0.046))
HAND = Blob((0.341, 0.905, 0.024), (0.016, 0.048, 0.036), (0, 0, 14))
FOOT = Blob((0.1, 0.04, 0.035), (0.038, 0.035, 0.11), (0, -4, 0))
HEEL = Blob((0.098, 0.055, -0.03), (0.03, 0.04, 0.035))
FACE = Blob((0, 1.75, 0.045), (0.06, 0.075, 0.052))
BROW = Blob((0, 1.788, 0.062), (0.05, 0.014, 0.024))
NOSE = Blob((0, 1.752, 0.1), (0.012, 0.026, 0.016), (-18, 0, 0))
CHIN = Blob((0, 1.682, 0.074), (0.026, 0.02, 0.02))
CHEEK = Blob((0.036, 1.738, 0.066), (0.018, 0.016, 0.014))
EAR = Blob((0.078, 1.758, -0.01), (0.008, 0.03, 0.018), (0, 0, 8))
PATELLA = Blob((0.099, 0.505, 0.05), (0.026, 0.032, 0.014))



def _hand_point(local):
    return HAND.c + HAND.R @ np.array(local, float)


FINGERS = []
for k, (zf, length) in enumerate(((0.024, 0.075), (0.008, 0.085), (-0.008, 0.08), (-0.023, 0.065))):
    base = _hand_point((0.0, -0.042, zf))
    tip = _hand_point((-0.004, -0.042 - length, zf * 1.05 + 0.006))
    FINGERS.append(Limb(tuple(base), tuple(tip), [(0, 0.0085, 0.0085), (1, 0.0065, 0.0065)]))
THUMB = Limb(tuple(_hand_point((0.004, 0.0, 0.03))), tuple(_hand_point((0.0, -0.05, 0.058))),
             [(0, 0.011, 0.011), (1, 0.0075, 0.0075)])

BASES = [  # name, surface, mirror, rows, cols
    ("torso", TORSO, False, 72, 48), ("neck", NECK, False, 14, 28), ("head", HEAD, False, 22, 32),
    ("jaw", JAW, False, 14, 24), ("face", FACE, False, 16, 22), ("brow", BROW, False, 8, 16),
    ("nose", NOSE, False, 10, 12), ("chin", CHIN, False, 8, 12), ("ear", EAR, True, 8, 12), ("shoulder", SHOULDER, True, 12, 18), ("upperArm", UPPER_ARM, True, 32, 24),
    ("forearm", FOREARM, True, 28, 22), ("hand", HAND, True, 14, 18), ("thigh", THIGH, True, 40, 32),
    ("shin", SHIN, True, 40, 28), ("foot", FOOT, True, 14, 20), ("heel", HEEL, True, 10, 14),
] + [(f"finger{i}", f, True, 8, 8) for i, f in enumerate(FINGERS)] + [("thumb", THUMB, True, 8, 8)]

# ---------------------------------------------------------------- muscles
# patch(name, region, surface, orient, keys, ...)
#   orient "t":  keys are (position along the surface, angle from, angle to, belly thickness)
#   orient "th": keys are (angle, position from, position to, belly thickness) for fan-shaped muscles
#   For the torso the position is the height y; for limbs it is 0 (top joint) to 1 (bottom joint).

PATCHES = []


def patch(name, region, surf, orient, keys, lift=0.0, grooves=(), kind="muscle", n=(20, 12), soft=0.42):
    PATCHES.append(dict(name=name, region=region, surf=surf, orient=orient, keys=keys, lift=lift,
                        grooves=grooves, kind=kind, n=n, soft=soft))


T, U, F, TH, SH, NK = TORSO, UPPER_ARM, FOREARM, THIGH, SHIN, NECK

# Chest
patch("Pectoralis major, clavicular head", "chestUpper", T, "th",
      [(88, 1.425, 1.50, .018), (60, 1.43, 1.505, .024), (35, 1.437, 1.497, .022), (15, 1.447, 1.477, .014), (4, 1.452, 1.468, .006)], soft=0.18, n=(20, 14))
patch("Pectoralis major, sternal head", "chestMid", T, "th",
      [(88, 1.335, 1.42, .024), (62, 1.336, 1.425, .03), (36, 1.365, 1.43, .026), (15, 1.414, 1.441, .015), (4, 1.432, 1.449, .006)], soft=0.18, n=(20, 14))
patch("Pectoralis major, abdominal head", "chestLower", T, "th",
      [(84, 1.298, 1.33, .01), (56, 1.302, 1.333, .014), (30, 1.344, 1.362, .01), (12, 1.398, 1.41, .005)])
for k, yc in enumerate((1.215, 1.25, 1.285)):
    patch("Serratus anterior", None, T, "th", [(40, yc - .012, yc + .01, .008), (24, yc + .006, yc + .028, .011),
                                                (9, yc + .028, yc + .046, .006)], n=(10, 6))

# Abdomen
patch("Rectus abdominis", "absRectus", T, "t",
      [(0.92, 79, 87, .004), (0.98, 74, 87.3, .012), (1.06, 69, 87.6, .018), (1.16, 67, 87.6, .021),
       (1.25, 66, 87.6, .021), (1.315, 68, 87.2, .012)], grooves=(1.105, 1.178, 1.247), n=(30, 8))
patch("External oblique", "obliques", T, "th",
      [(66, 0.95, 1.27, .016), (40, 1.0, 1.205, .022), (15, 1.04, 1.21, .026), (-10, 1.05, 1.20, .022), (-28, 1.06, 1.15, .01)])
patch("Transversus abdominis (deep)", "transverseAbdominis", T, "th",
      [(66, 0.99, 1.2, .006), (20, 1.06, 1.19, .008), (-20, 1.08, 1.17, .004)], lift=-0.004)

# Back
patch("Trapezius, upper fibres", "trapsUpper", T, "t",
      [(1.475, -88, 14, .006), (1.50, -90, 26, .02), (1.535, -90, 32, .022), (1.57, -90, 22, .018), (1.60, -90, -40, .005)])
patch("Trapezius, middle and lower fibres", "trapsMidLower", T, "t",
      [(1.17, -90, -86.5, .003), (1.24, -90, -78, .009), (1.30, -90, -66, .012), (1.37, -90, -57, .013),
       (1.43, -90, -60, .013), (1.47, -90, -54, .012), (1.49, -90, -45, .008)])
patch("Rhomboid major and minor (deep)", "rhomboids", T, "t",
      [(1.36, -88, -74, .006), (1.41, -88, -68, .01), (1.47, -88, -66, .008)], lift=-0.003)
patch("Infraspinatus and teres minor", "rotatorCuff", T, "t",
      [(1.395, -55, -40, .006), (1.42, -58, -24, .015), (1.46, -56, -18, .015), (1.48, -50, -24, .006)])
patch("Teres major", "teresMajor", T, "th",
      [(-50, 1.385, 1.405, .01), (-30, 1.393, 1.422, .017), (-8, 1.412, 1.44, .012)])
patch("Latissimus dorsi", "lats", T, "t",
      [(1.10, -72, -62, .003), (1.16, -74, -45, .008), (1.22, -79, -22, .014), (1.29, -66, 0, .02),
       (1.35, -54, 10, .022), (1.395, -22, 12, .018), (1.43, -8, 10, .01)], n=(24, 14))
patch("Erector spinae", "erectors", T, "t",
      [(0.96, -88.5, -77, .008), (1.02, -88.7, -71, .024), (1.10, -88.7, -70, .026), (1.18, -88.7, -73, .018),
       (1.28, -88.7, -78, .01), (1.36, -88.7, -82, .004)], n=(22, 8))

# Hips
patch("Gluteus maximus", "gluteMax", T, "t",
      [(0.815, -80, -40, .012), (0.86, -88, -26, .034), (0.92, -88.5, -22, .036), (0.98, -84, -26, .022), (1.02, -72, -44, .006)],
      n=(20, 16))
patch("Gluteus medius and minimus", "gluteMedMin", T, "t",
      [(0.95, -20, 18, .008), (0.99, -40, 24, .02), (1.03, -48, 14, .018), (1.058, -38, 0, .005)], lift=-0.002)
patch("Tensor fasciae latae", "abductorsTfl", TH, "t",
      [(-0.03, 18, 48, .006), (0.08, 12, 50, .018), (0.2, 10, 40, .014), (0.3, 14, 28, .004)], lift=0.002)
patch("Iliopsoas", "hipFlexors", TH, "t",
      [(-0.02, 74, 116, .006), (0.08, 80, 124, .016), (0.18, 108, 134, .012), (0.26, 118, 136, .003)])

# Thigh
patch("Sartorius", None, TH, "t",
      [(-0.02, 40, 56, .006), (0.12, 62, 80, .01), (0.28, 102, 120, .011), (0.5, 140, 156, .011),
       (0.75, 163, 179, .01), (0.97, 182, 198, .004)], lift=0.004, n=(26, 6))
patch("Rectus femoris", "quads", TH, "t",
      [(0.1, 52, 76, .006), (0.3, 72, 108, .026), (0.55, 80, 118, .032), (0.8, 82, 112, .022), (0.9, 88, 104, .006)])
patch("Vastus lateralis", "quads", TH, "t",
      [(0.15, -20, 48, .01), (0.35, -30, 70, .03), (0.6, -28, 78, .032), (0.82, 0, 80, .024), (0.93, 30, 82, .006)], n=(22, 14))
patch("Vastus medialis", "quads", TH, "t",
      [(0.45, 120, 142, .004), (0.6, 116, 148, .016), (0.78, 108, 160, .034), (0.88, 104, 160, .03), (0.96, 106, 150, .006)])
patch("Adductor longus and brevis", "adductors", TH, "t",
      [(0.0, 122, 158, .01), (0.2, 135, 166, .02), (0.45, 155, 171, .006)])
patch("Gracilis", "adductors", TH, "t",
      [(0.0, 160, 180, .008), (0.45, 172, 190, .012), (0.75, 183, 197, .01), (0.97, 195, 208, .004)], n=(22, 6))
patch("Adductor magnus", "adductors", TH, "t",
      [(0.05, 184, 228, .014), (0.45, 194, 226, .02), (0.72, 200, 214, .006)])
patch("Biceps femoris", "hamstrings", TH, "t",
      [(0.06, 278, 334, .008), (0.3, 276, 338, .024), (0.6, 280, 340, .026), (0.85, 298, 334, .014), (0.97, 312, 330, .004)])
patch("Semitendinosus", "hamstrings", TH, "t",
      [(0.06, 236, 274, .01), (0.35, 244, 276, .024), (0.6, 248, 276, .02), (0.85, 238, 258, .008), (0.95, 224, 240, .003)])
patch("Semimembranosus", "hamstrings", TH, "t",
      [(0.32, 226, 244, .004), (0.5, 216, 247, .018), (0.75, 212, 246, .022), (0.92, 212, 236, .006)])
patch("Iliotibial band", None, TH, "t",
      [(0.3, -8, 12, .002), (0.6, -6, 10, .003), (0.95, -4, 8, .002)], lift=0.026, kind="tendon", n=(16, 4))

# Lower leg
patch("Gastrocnemius, medial head", "calvesGastrocnemius", SH, "t",
      [(-0.02, 205, 266, .008), (0.12, 196, 272, .036), (0.32, 200, 272, .04), (0.5, 224, 268, .01), (0.56, 238, 262, .002)])
patch("Gastrocnemius, lateral head", "calvesGastrocnemius", SH, "t",
      [(-0.02, 276, 330, .008), (0.12, 274, 334, .032), (0.3, 274, 330, .032), (0.44, 278, 304, .006)])
patch("Soleus", "calvesSoleus", SH, "t",
      [(0.25, 190, 350, .006), (0.45, 182, 356, .02), (0.65, 196, 344, .016), (0.82, 232, 308, .004)], lift=-0.002)
patch("Achilles tendon", None, SH, "t", [(0.6, 255, 285, .002), (0.85, 258, 282, .006), (1.04, 256, 284, .006)],
      kind="tendon", n=(14, 5))
patch("Tibialis anterior", "tibialis", SH, "t",
      [(0.05, 64, 110, .01), (0.3, 64, 106, .022), (0.55, 70, 104, .016), (0.75, 86, 104, .006), (0.98, 100, 112, .003)])
patch("Extensor digitorum longus", None, SH, "t",
      [(0.08, 36, 62, .008), (0.45, 36, 63, .012), (0.85, 48, 64, .004)], n=(16, 6))
patch("Fibularis (peroneus) longus", None, SH, "t",
      [(0.03, -6, 34, .008), (0.35, -6, 34, .016), (0.7, 0, 28, .006)], n=(16, 6))
patch("Patellar tendon", None, SH, "t", [(-0.04, 75, 105, .004), (0.1, 78, 102, .006), (0.15, 80, 100, .003)],
      kind="tendon", n=(6, 5))

# Shoulder and upper arm
patch("Deltoid, anterior head", "deltsFront", U, "t",
      [(-0.07, 55, 128, .012), (0.05, 50, 135, .024), (0.2, 40, 120, .024), (0.35, 30, 80, .016), (0.45, 25, 45, .004)])
patch("Deltoid, lateral head", "deltsSide", U, "t",
      [(-0.09, -22, 55, .014), (0.05, -22, 50, .028), (0.2, -15, 40, .028), (0.35, -5, 30, .018), (0.48, 5, 22, .004)])
patch("Deltoid, posterior head", "deltsRear", U, "t",
      [(-0.07, -112, -22, .012), (0.05, -120, -22, .022), (0.2, -100, -15, .022), (0.35, -50, -5, .014), (0.45, -20, 3, .004)])
patch("Biceps brachii, long head", "biceps", U, "t",
      [(0.28, 75, 100, .004), (0.4, 70, 105, .022), (0.6, 68, 107, .03), (0.8, 78, 105, .02), (0.95, 85, 100, .004)])
patch("Biceps brachii, short head", "biceps", U, "t",
      [(0.26, 106, 126, .004), (0.4, 105, 140, .02), (0.6, 107, 145, .028), (0.8, 106, 130, .018), (0.93, 99, 112, .004)])
patch("Brachialis", "brachialis", U, "t",
      [(0.45, 35, 62, .004), (0.65, 25, 66, .014), (0.85, 30, 74, .014), (0.99, 50, 80, .004)])
patch("Brachialis", "brachialis", U, "t", [(0.55, 146, 172, .004), (0.75, 138, 168, .01), (0.95, 128, 150, .004)])
patch("Triceps brachii, long head", "tricepsLong", U, "t",
      [(0.15, 190, 245, .006), (0.3, 185, 250, .022), (0.55, 190, 250, .026), (0.75, 205, 245, .016), (0.85, 215, 240, .004)])
patch("Triceps brachii, lateral head", "tricepsLateralMedial", U, "t",
      [(0.28, 252, 292, .006), (0.38, 252, 320, .022), (0.5, 252, 340, .026), (0.68, 262, 330, .012), (0.76, 270, 300, .003)])
patch("Triceps brachii, medial head", "tricepsLateralMedial", U, "t",
      [(0.7, 196, 222, .004), (0.85, 194, 234, .014), (0.98, 204, 230, .004)])
patch("Triceps tendon", None, U, "t", [(0.72, 248, 290, .003), (0.85, 246, 292, .006), (1.0, 255, 285, .005)],
      kind="tendon", n=(10, 6))

# Forearm
patch("Brachioradialis", "forearmFlexors", F, "t",
      [(-0.06, 30, 75, .01), (0.1, 40, 100, .022), (0.3, 55, 105, .018), (0.55, 70, 100, .008), (0.75, 78, 92, .002)])
patch("Wrist flexors (flexor carpi radialis, palmaris longus, flexor carpi ulnaris)", "forearmFlexors", F, "t",
      [(0.0, 110, 200, .008), (0.12, 106, 212, .02), (0.35, 108, 206, .018), (0.6, 115, 190, .008), (0.8, 125, 175, .002)])
patch("Wrist extensors (extensor carpi radialis, extensor digitorum, extensor carpi ulnaris)", "forearmExtensors", F, "t",
      [(0.02, 222, 385, .008), (0.12, 220, 388, .018), (0.35, 224, 410, .016), (0.6, 234, 415, .008), (0.8, 250, 410, .002)],
      n=(20, 16))

# Neck
patch("Sternocleidomastoid", "neck", NK, "t",
      [(0.02, -28, 6, .006), (0.3, -6, 30, .014), (0.6, 24, 64, .016), (0.85, 54, 84, .012), (0.98, 70, 88, .004)])
patch("Trapezius, upper fibres", "trapsUpper", NK, "t",
      [(0.04, -90, -60, .006), (0.5, -90, -38, .014), (0.95, -90, -26, .016)])

# ---------------------------------------------------------------- mesh building


def base_grid(surf, rows, cols):
    t = np.linspace(surf.lo, surf.hi, rows)
    th = np.arange(cols) * 360.0 / cols
    tt, hh = np.meshgrid(t, th, indexing="ij")
    return surf.point(tt, hh), True


WIDEN_DEG = 7.0
# Fuller bellies for an athletic build (proportions studied from sculpt references; shapes are our own).
BULK = {"deltsSide": 1.45, "deltsFront": 1.35, "deltsRear": 1.35, "biceps": 1.25, "brachialis": 1.2,
        "tricepsLong": 1.3, "tricepsLateralMedial": 1.3, "chestUpper": 1.2, "chestMid": 1.25, "chestLower": 1.2,
        "lats": 1.5, "trapsUpper": 1.6, "trapsMidLower": 1.2, "quads": 1.35, "hamstrings": 1.3, "adductors": 1.2,
        "calvesGastrocnemius": 1.45, "calvesSoleus": 1.35, "forearmFlexors": 1.4, "forearmExtensors": 1.4,
        "obliques": 1.4, "absRectus": 1.15, "neck": 1.2, "rotatorCuff": 1.2, "teresMajor": 1.2}


def patch_grid(p):
    rows, cols = p["n"]
    k = sorted(p["keys"], key=lambda r: r[0])
    k = np.array(k, float)
    s = np.linspace(0, 1, rows)
    w = np.linspace(0, 1, cols)
    main = k[0, 0] + s * (k[-1, 0] - k[0, 0])
    lo = pchip(k[:, 0], k[:, 1], main); hi = pchip(k[:, 0], k[:, 2], main); thick = pchip(k[:, 0], k[:, 3], main)
    # widen a little so neighbouring heads meet in a shallow groove instead of leaving bare gaps
    if p["orient"] == "t":
        lo, hi = lo - WIDEN_DEG, hi + WIDEN_DEG
    else:
        pad = 0.004 if isinstance(p["surf"], Torso) else 0.012
        lo, hi = lo - pad, hi + pad
    S, W = np.meshgrid(s, w, indexing="ij")
    cross = lo[:, None] + W * (hi - lo)[:, None]
    M = np.broadcast_to(main[:, None], cross.shape)
    if p["orient"] == "t":
        pos, ang = M, cross
    else:
        pos, ang = cross, M
    thick = thick * BULK.get(p["region"], 1.0)
    h = thick[:, None] * np.sin(np.pi * S) ** 0.25 * np.sin(np.pi * W) ** p["soft"]
    for g in p["grooves"]:
        h = h * (1 - 0.6 * np.exp(-((M - g) / 0.007) ** 2))
    surf = p["surf"]
    pts = surf.point(pos, ang) + normals(surf, pos, ang) * (p["lift"] - 0.0025 + h)[..., None]
    return pts, False


def orient_outward(pts, wrap, surf):
    """Make (row step) x (col step) point outward so triangles (a, b, c) wind consistently."""
    r, c = pts.shape[:2]
    i, j = r // 2, c // 2
    dr = pts[min(i + 1, r - 1), j] - pts[max(i - 1, 0), j]
    dc = pts[i, (j + 1) % c] - pts[i, j - 1]
    n = np.cross(dr, dc)
    centre = pts.reshape(-1, 3).mean(0)
    axis = surf.axis_point(np.array(0.5 if not isinstance(surf, Torso) else 1.2))
    out = pts[i, j] - (axis if isinstance(surf, (Torso, Limb)) else surf.c)
    if np.dot(n, out) < 0:
        pts = pts[:, ::-1]
    return pts


def grid_tris(rows, cols, wrap):
    tris = []
    cmax = cols if wrap else cols - 1
    for i in range(rows - 1):
        for j in range(cmax):
            a = i * cols + j; b = (i + 1) * cols + j
            c = i * cols + (j + 1) % cols; d = (i + 1) * cols + (j + 1) % cols
            tris += [(a, b, c), (c, b, d)]
    return np.array(tris, np.int64)


SKIN = {"head", "jaw", "face", "brow", "nose", "chin", "cheek", "ear", "hand", "foot", "heel", "thumb", "finger0", "finger1", "finger2", "finger3"}


def build():
    parts = []
    for name, surf, mirror, rows, cols in BASES:
        pts, wrap = base_grid(surf, rows, cols)
        pts = orient_outward(pts, wrap, surf)
        kind = "skin" if name in SKIN else "base"
        parts.append(dict(name=name, region=None, kind=kind, mirror=mirror, pts=pts, wrap=wrap))
    if True:
        pts, wrap = base_grid(PATELLA, 10, 14)
        parts.append(dict(name="Patella", region=None, kind="tendon", mirror=True, pts=orient_outward(pts, wrap, PATELLA), wrap=wrap))
    for p in PATCHES:
        pts, wrap = patch_grid(p)
        pts = orient_outward(pts, wrap, p["surf"])
        parts.append(dict(name=p["name"], region=p["region"], kind=p["kind"], mirror=True, pts=pts, wrap=wrap))
    for part in parts:
        P = part["pts"]; r, c = P.shape[:2]
        tri = grid_tris(r, c, part["wrap"])
        V = P.reshape(-1, 3)
        fn = np.cross(V[tri[:, 1]] - V[tri[:, 0]], V[tri[:, 2]] - V[tri[:, 0]])
        n = fn.sum(0)
        part["facing"] = math.atan2(n[0], n[2])
        part["centre"] = V.mean(0)
    return parts

# ---------------------------------------------------------------- Swift export

SCALE = 16000.0


def swift(path, parts):
    lines = ["// Generated by docs/anatomy/body3d.py. Edit the Python source and regenerate.", "",
             "enum Body3DData {",
             "    /// One shape of the body. Positions are Int16 triples (metres x 16000), row-major on a rows x cols grid.",
             "    struct Part {",
             "        let name: String", "        let region: String?", "        let kind: Kind",
             "        let mirror: Bool", "        let rows: Int", "        let cols: Int", "        let wrap: Bool",
             "        /// Yaw (radians) that turns this part toward the camera, and its centre height.",
             "        let facing: Float", "        let centreY: Float", "        let data: String", "    }",
             "    enum Kind { case base, skin, muscle, tendon }", "",
             f"    static let scale: Float = {SCALE:g}", "",
             "    static let parts: [Part] = ["]
    for p in parts:
        P = p["pts"]; r, c = P.shape[:2]
        q = np.round(P.reshape(-1, 3) * SCALE).astype("<i2")
        b64 = base64.b64encode(q.tobytes()).decode()
        region = f'"{p["region"]}"' if p["region"] else "nil"
        lines.append(f'        Part(name: "{p["name"]}", region: {region}, kind: .{p["kind"]}, mirror: {str(p["mirror"]).lower()}, '
                     f'rows: {r}, cols: {c}, wrap: {str(p["wrap"]).lower()}, facing: {p["facing"]:.3f}, '
                     f'centreY: {p["centre"][1]:.3f},')
        lines.append(f'             data: "{b64}"),')
    lines += ["    ]", "}"]
    open(path, "w").write("\n".join(lines) + "\n")

# ---------------------------------------------------------------- preview (z-buffered software render)

HIGHLIGHT = {"chestUpper", "chestMid", "chestLower", "deltsFront", "tricepsLong", "tricepsLateralMedial", "quads", "lats"}


def all_meshes(parts):
    out = []
    for p in parts:
        P = p["pts"]; r, c = P.shape[:2]
        V = P.reshape(-1, 3); tri = grid_tris(r, c, p["wrap"])
        out.append((p, V, tri))
        if p["mirror"]:
            out.append((p, V * np.array([-1, 1, 1]), tri[:, [0, 2, 1]]))
    return out


def colour_for(p, scheme):
    if p["kind"] == "skin" and scheme != "sculpt":
        return np.array([224, 214, 204.0])
    if scheme == "sculpt":
        return np.array([150, 150, 154.0]) if p["kind"] != "base" else np.array([132, 132, 136.0])
    if p["kind"] == "base":
        return np.array([143, 61, 54.0]) if scheme == "anatomy" else np.array([199, 191, 189.0])
    if p["kind"] == "tendon":
        return np.array([238, 232, 222.0])
    if scheme == "sculpt":
        return np.array([150, 150, 154.0]) if p["kind"] != "base" else np.array([128, 128, 132.0])
    if scheme == "anatomy":
        return np.array([196, 86, 74.0]) if p["region"] else np.array([176, 92, 82.0])
    if p["region"] in HIGHLIGHT:
        return np.array([255, 107, 54.0])
    return np.array([205, 196, 198.0])


def render(parts, yaw_deg, W=300, H=620, scheme="training", pitch_deg=0):
    from PIL import Image
    yaw, pitch = math.radians(yaw_deg), math.radians(pitch_deg)
    Ry = np.array([[math.cos(yaw), 0, math.sin(yaw)], [0, 1, 0], [-math.sin(yaw), 0, math.cos(yaw)]])
    Rx = np.array([[1, 0, 0], [0, math.cos(pitch), -math.sin(pitch)], [0, math.sin(pitch), math.cos(pitch)]])
    R = Rx @ Ry
    depth = np.full(H * W, -np.inf); img = np.full((H * W, 3), 246.0)
    light = np.array([0.35, 0.55, 0.76]); light /= np.linalg.norm(light)
    bary = []
    k = max(7, H // 70)
    for a in range(k + 1):
        for b in range(k + 1 - a):
            bary.append((a / k, b / k, 1 - a / k - b / k))
    bary = np.array(bary)
    for p, V, tri in all_meshes(parts):
        Vr = (V - np.array([0, 0.95, 0])) @ R.T + np.array([0, 0.95, 0])
        A, B, C = Vr[tri[:, 0]], Vr[tri[:, 1]], Vr[tri[:, 2]]
        n = np.cross(B - A, C - A)
        keep = n[:, 2] > 0  # back-face culling: verifies the winding
        A, B, C, n = A[keep], B[keep], C[keep], n[keep]
        n /= np.linalg.norm(n, axis=1, keepdims=True) + 1e-12
        # vertex normals for smooth shading
        vn = np.zeros_like(Vr)
        fn = np.cross(Vr[tri[:, 1]] - Vr[tri[:, 0]], Vr[tri[:, 2]] - Vr[tri[:, 0]])
        for j in range(3):
            np.add.at(vn, tri[:, j], fn)
        vn /= np.linalg.norm(vn, axis=1, keepdims=True) + 1e-12
        NA, NB, NC = vn[tri[keep, 0]], vn[tri[keep, 1]], vn[tri[keep, 2]]
        pts = bary[:, 0, None, None] * A + bary[:, 1, None, None] * B + bary[:, 2, None, None] * C
        nrm = bary[:, 0, None, None] * NA + bary[:, 1, None, None] * NB + bary[:, 2, None, None] * NC
        pts = pts.reshape(-1, 3); nrm = nrm.reshape(-1, 3)
        nrm /= np.linalg.norm(nrm, axis=1, keepdims=True) + 1e-12
        px = ((pts[:, 0] / 1.0 + 0.5) * W).astype(int)
        py = ((1.92 - pts[:, 1]) / 1.92 * H).astype(int)
        ok = (px >= 0) & (px < W) & (py >= 0) & (py < H)
        idx = py[ok] * W + px[ok]; z = pts[ok, 2]; nn = nrm[ok]
        diff = np.clip(nn @ light, 0, 1)
        spec = np.clip(nn @ (light + np.array([0, 0, 1])) / np.linalg.norm(light + np.array([0, 0, 1])), 0, 1) ** 30
        shade = 0.38 + 0.62 * diff
        col = colour_for(p, scheme)[None] * shade[:, None] + 40 * spec[:, None]
        order = np.argsort(z)
        idx, z, col = idx[order], z[order], col[order]
        better = z > depth[idx]
        idx, z, col = idx[better], z[better], col[better]
        depth[idx] = z  # later (nearer) writes win because of the sort
        img[idx] = col
    return Image.fromarray(np.clip(img, 0, 255).reshape(H, W, 3).astype("uint8"))


def preview(path, parts, scheme="training"):
    from PIL import Image
    views = [render(parts, y, W=360, H=740, scheme=scheme, pitch_deg=4) for y in (0, 30, 180, -145)]
    W, H = views[0].size
    out = Image.new("RGB", (W * len(views), H), (246, 246, 246))
    for i, v in enumerate(views):
        out.paste(v, (i * W, 0))
    out.save(path)


if __name__ == "__main__":
    parts = build()
    swift(sys.argv[1], parts)
    if len(sys.argv) > 2:
        preview(sys.argv[2], parts)
        if len(sys.argv) > 3:
            preview(sys.argv[3], parts, scheme="anatomy")
    print(len(parts), "parts,", sum(p["pts"].shape[0] * p["pts"].shape[1] * (2 if p["mirror"] else 1) for p in parts), "vertices")
