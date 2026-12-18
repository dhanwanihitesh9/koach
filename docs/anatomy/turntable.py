"""Build the 360° photo layer (Assets.xcassets/Turntable) from reference renders.

The renders are AI-generated turntable shots of the muscle figure on a grey studio background,
supplied by the project owner. For each shot this script:
  1. cuts the figure out (warm-colour key, largest component, enclosed grey gaps kept open),
  2. bleeds the figure colour into the background so the JPEG has no grey halo,
  3. scales and aligns it (head top to sole the same height, torso centred),
  4. puts the shots in turning order (ORDER), mirroring some to fill the other side,
  5. adds in-between frames: an optical-flow morph between neighbouring views, a cross-fade across the
     front/back jump (the shots have no side views),
  6. writes turntable-NNN.jpg plus turntable-NNN-mask.png (alpha only), in order.

Usage: python3 docs/anatomy/turntable.py <dir with NN.jpg sources, 00..15>
Needs numpy, scipy, Pillow, opencv-python-headless.
"""
import json, math, os, sys
import numpy as np
from PIL import Image
from scipy import ndimage as ndi

OUT = os.path.join(os.path.dirname(__file__), "../../Koach/Assets.xcassets/Turntable")
W, HC, FIG, TOP = 640, 1040, 1000, 20


def cutout(path):
    a = np.asarray(Image.open(path).convert("RGB")).astype(np.int16)
    r, g, b = a[..., 0], a[..., 1], a[..., 2]
    m = ndi.binary_opening((r - b) > 14, iterations=1)
    lab, n = ndi.label(m)
    m = lab == (np.argmax(ndi.sum(m, lab, range(1, n + 1))) + 1)
    m = ndi.binary_closing(m, iterations=3)
    holes = ndi.binary_fill_holes(m) & ~m
    hl, hn = ndi.label(holes)
    for k in range(1, hn + 1):
        h = hl == k
        # small holes and warm (tendon-coloured) holes are part of the body; big grey ones are background
        if h.sum() < 1500 or ((r[h] - b[h]).mean() > 10 and (np.abs(r[h] - g[h]) < 10).mean() < 0.6):
            m |= h
    return a.astype(np.uint8), m


# Turning order (source shot, mirrored), chosen by sorting the shots for the smallest frame-to-frame change and
# checked by eye: front from slightly left through to the right three-quarter, back from right to left, then mirrored
# shots to close the circle. Mirroring a shot gives the matching view from the other side.
ORDER = [(10, 0), (9, 0), (3, 0), (0, 0), (2, 0), (6, 0), (1, 0), (5, 0), (4, 0), (8, 0), (7, 0),
         (14, 0), (11, 0), (13, 0), (15, 0), (12, 0), (14, 1), (7, 1), (8, 1)]
BACK = {11, 12, 13, 14, 15}
STEPS = 4          # frames per gap between two shots (1 shot + 3 in-betweens)
OUT_W, OUT_H = 480, 780


def write_set(name, filename, image):
    folder = os.path.join(OUT, name + ".imageset")
    os.makedirs(folder, exist_ok=True)
    image.save(os.path.join(folder, filename), **({"quality": 80} if filename.endswith(".jpg") else {"optimize": True}))
    json.dump({"images": [{"filename": filename, "idiom": "universal"}], "info": {"author": "xcode", "version": 1}},
              open(os.path.join(folder, "Contents.json"), "w"), indent=2)


def aligned(path):
    a, m = cutout(path)
    ys, xs = np.nonzero(m)
    top, bot = ys.min(), ys.max()
    torso = (ys > top + 0.2 * (bot - top)) & (ys < top + 0.45 * (bot - top))
    cx = float(np.median(xs[torso]))
    s = FIG / (bot - top)
    m = ndi.binary_erosion(m, iterations=1)
    idx = ndi.distance_transform_edt(~m, return_distances=False, return_indices=True)
    a = a[idx[0], idx[1]]
    alpha = ndi.gaussian_filter(m.astype(np.float32), 1.0)
    size = (round(a.shape[1] * s), round(a.shape[0] * s))
    im = Image.fromarray(a).resize(size, Image.LANCZOS)
    al = Image.fromarray((alpha * 255).astype(np.uint8)).resize(size, Image.LANCZOS)
    ox, oy = round(W / 2 - cx * s), round(TOP - top * s)
    canvas = Image.new("RGB", (W, HC)); canvas.paste(im, (ox, oy))
    mask = Image.new("L", (W, HC), 0); mask.paste(al, (ox, oy))
    rgb = np.asarray(canvas.resize((OUT_W, OUT_H), Image.LANCZOS), np.float32)
    alp = np.asarray(mask.resize((OUT_W, OUT_H), Image.LANCZOS), np.float32)[..., None]
    return np.concatenate([rgb, alp], 2)


def inbetweens(A, B, morph):
    """STEPS-1 frames between shots A and B: optical-flow morph for neighbouring views, cross-fade otherwise."""
    import cv2
    import cv2
    out = []
    if morph:
        grey = lambda X: cv2.cvtColor(np.clip(X[..., :3] * (X[..., 3:] / 255) + 128 * (1 - X[..., 3:] / 255), 0, 255)
                                      .astype(np.uint8), cv2.COLOR_RGB2GRAY)
        dis = cv2.DISOpticalFlow_create(cv2.DISOPTICAL_FLOW_PRESET_MEDIUM)
        gA, gB = grey(A), grey(B)
        fAB = dis.calc(gA, gB, None)
        fBA = dis.calc(gB, gA, None)
        yy, xx = np.mgrid[0:OUT_H, 0:OUT_W].astype(np.float32)
        warp = lambda X, f, t: cv2.remap(X, xx - t * f[..., 0], yy - t * f[..., 1], cv2.INTER_LINEAR,
                                         borderMode=cv2.BORDER_REPLICATE)
    for k in range(1, STEPS):
        t = k / STEPS
        if morph:
            out.append((1 - t) * warp(A, fAB, t) + t * warp(B, fBA, 1 - t))
        else:
            # Across the missing side views: narrow the figure as if it were edge-on, and swap views mid-turn.
            sx = 1 - 0.4 * math.sin(math.pi * t)
            sq = lambda X: cv2.warpAffine(X, np.float32([[sx, 0, OUT_W / 2 * (1 - sx)], [0, 1, 0]]), (OUT_W, OUT_H),
                                          flags=cv2.INTER_LINEAR, borderValue=(0, 0, 0, 0))
            w = t * t * (3 - 2 * t)
            out.append((1 - w) * sq(A) + w * sq(B))
    return out


def main(src):
    import shutil
    if os.path.isdir(OUT):
        shutil.rmtree(OUT)
    os.makedirs(OUT)
    json.dump({"info": {"author": "xcode", "version": 1}, "properties": {"provides-namespace": False}},
              open(os.path.join(OUT, "Contents.json"), "w"), indent=2)
    shots = {i: aligned(os.path.join(src, f"{i:02d}.jpg")) for i in range(16)}
    keys = [shots[i][:, ::-1] if mir else shots[i] for i, mir in ORDER]
    frames = []
    for j, (i, mir) in enumerate(ORDER):
        n, _ = ORDER[(j + 1) % len(ORDER)]
        frames.append(keys[j])
        frames += inbetweens(keys[j], keys[(j + 1) % len(keys)], morph=(i in BACK) == (n in BACK))
    for f, X in enumerate(frames):
        X = np.clip(X, 0, 255).astype(np.uint8)
        name = f"turntable-{f:03d}"
        write_set(name, name + ".jpg", Image.fromarray(np.ascontiguousarray(X[..., :3])))
        write_set(name + "-mask", name + "-mask.png",
                  Image.merge("LA", (Image.new("L", (OUT_W, OUT_H), 255), Image.fromarray(np.ascontiguousarray(X[..., 3])))))
    print(len(frames), "frames")


if __name__ == "__main__":
    main(sys.argv[1])
