"""Build the 360° photo layer (Assets.xcassets/Turntable) from reference renders.

The renders are AI-generated turntable shots of the muscle figure on a grey studio background,
supplied by the project owner. For each shot this script:
  1. cuts the figure out (warm-colour key, largest component, enclosed grey gaps kept open),
  2. bleeds the figure colour into the background so the JPEG has no grey halo,
  3. scales and aligns it (head top to sole = 1000 px, torso centred) on a 640x1040 canvas,
  4. writes turntable-NN.jpg plus turntable-NN-mask.png (alpha only).
Frame order for the viewer lives in PhotoTurntableView.frames; it was chosen by sorting the
shots for the smallest frame-to-frame change, then checked by eye.

Usage: python3 docs/anatomy/turntable.py <dir with NN.jpg sources, 00..15>
Needs numpy, scipy, Pillow.
"""
import json, os, sys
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


def write_set(name, filename, image):
    folder = os.path.join(OUT, name + ".imageset")
    os.makedirs(folder, exist_ok=True)
    image.save(os.path.join(folder, filename), **({"quality": 82} if filename.endswith(".jpg") else {"optimize": True}))
    json.dump({"images": [{"filename": filename, "idiom": "universal"}], "info": {"author": "xcode", "version": 1}},
              open(os.path.join(folder, "Contents.json"), "w"), indent=2)


def main(src):
    os.makedirs(OUT, exist_ok=True)
    json.dump({"info": {"author": "xcode", "version": 1}, "properties": {"provides-namespace": False}},
              open(os.path.join(OUT, "Contents.json"), "w"), indent=2)
    for i in range(16):
        a, m = cutout(os.path.join(src, f"{i:02d}.jpg"))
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
        name = f"turntable-{i:02d}"
        write_set(name, name + ".jpg", canvas)
        write_set(name + "-mask", name + "-mask.png", Image.merge("LA", (Image.new("L", (W, HC), 255), mask)))
        print(name)


if __name__ == "__main__":
    main(sys.argv[1])
