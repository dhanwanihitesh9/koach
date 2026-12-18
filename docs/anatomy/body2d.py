"""Koach 2D muscle map: source of truth for the front and back body outlines and muscle regions.

Coordinates: 200 x 440 box, x to the right, y down. Each shape is drawn on the image-left half and
mirrored across x = 100 unless it is marked `center`. Shapes are smoothed with closed Catmull-Rom curves.

Run:  python3 docs/anatomy/body2d.py Koach/Features/Anatomy/BodyMap2DData.swift [preview.png]
"""
import sys

def mirror(pts):
    return [(200 - x, y) for x, y in pts]

# Silhouette, image-left half, from top of neck down the outside, back up the inside of the arm,
# down the torso and leg, ending at the crotch on the centre line.
SIL_FRONT = [(92, 54), (90, 66), (76, 72), (58, 78), (44, 84), (36, 98), (32, 120), (31, 150), (28, 174),
             (20, 198), (14, 226), (10, 252), (8, 270), (13, 284), (22, 280), (26, 262), (34, 226), (42, 198),
             (48, 178), (52, 152), (56, 132), (62, 128), (64, 152), (66, 180), (64, 204), (60, 222), (57, 246),
             (57, 278), (60, 306), (63, 328), (63, 350), (61, 376), (64, 404), (63, 418), (56, 430), (58, 436),
             (84, 436), (86, 420), (86, 404), (89, 374), (90, 344), (92, 326), (95, 292), (98, 258), (100, 250)]
SIL_BACK = SIL_FRONT
HEAD = (100, 31, 19, 25)   # cx, cy, rx, ry

FRONT = [
    # muscle, points, center?
    ("neck", [(92, 56), (88, 70), (94, 76), (97, 66)], False),
    ("trapsUpper", [(88, 64), (76, 72), (62, 79), (72, 82), (88, 76)], False),
    ("deltsSide", [(57, 80), (44, 86), (37, 100), (34, 118), (41, 116), (46, 100), (54, 88)], False),
    ("deltsFront", [(62, 80), (54, 88), (46, 100), (42, 117), (51, 119), (57, 105), (65, 94), (70, 85)], False),
    ("chestUpper", [(72, 84), (66, 94), (63, 102), (98, 102), (98, 88), (86, 84)], False),
    ("chestMid", [(63, 104), (60, 114), (63, 124), (98, 122), (98, 104)], False),
    ("chestLower", [(63, 126), (68, 135), (84, 141), (98, 139), (98, 124)], False),
    ("biceps", [(46, 121), (40, 136), (40, 156), (45, 169), (52, 160), (54, 140), (52, 123)], False),
    ("brachialis", [(37, 140), (34, 158), (37, 173), (41, 167), (39, 150)], False),
    ("forearmFlexors", [(38, 177), (31, 192), (25, 216), (21, 244), (29, 247), (36, 222), (43, 197), (47, 180)], False),
    ("forearmExtensors", [(33, 176), (26, 192), (19, 218), (15, 244), (20, 245), (24, 216), (30, 192), (36, 177)], False),
    ("absRectus", [(87, 146), (85, 170), (87, 200), (91, 224), (99, 230), (99, 144)], False),
    ("obliques", [(68, 142), (66, 162), (67, 188), (72, 206), (85, 212), (85, 198), (83, 170), (85, 146), (77, 143)], False),
    ("transverseAbdominis", [(86, 204), (88, 222), (95, 232), (88, 214)], False),
    ("hipFlexors", [(74, 212), (71, 223), (80, 238), (90, 241), (88, 228), (86, 217)], False),
    ("abductorsTfl", [(66, 210), (60, 226), (60, 250), (67, 246), (71, 228)], False),
    ("quads", [(70, 236), (61, 254), (60, 284), (65, 312), (75, 326), (87, 319), (91, 292), (89, 260), (83, 244)], False),
    ("adductors", [(85, 244), (90, 258), (92, 290), (96, 282), (98, 256), (95, 244)], False),
    ("tibialis", [(67, 342), (65, 370), (68, 400), (74, 404), (76, 372), (75, 346)], False),
    ("calvesGastrocnemius", [(80, 340), (84, 368), (83, 398), (87, 400), (90, 370), (89, 342)], False),
]

BACK = [
    ("neck", [(93, 52), (90, 62), (99, 64), (99, 52)], False),
    ("trapsUpper", [(99, 60), (90, 63), (78, 72), (58, 80), (74, 87), (99, 87)], False),
    ("rhomboids", [(74, 89), (80, 104), (90, 116), (99, 105), (99, 89)], False),
    ("trapsMidLower", [(99, 107), (91, 118), (95, 136), (99, 154)], False),
    ("deltsRear", [(57, 81), (44, 87), (37, 101), (39, 117), (49, 111), (56, 97), (66, 89)], False),
    ("rotatorCuff", [(68, 90), (58, 98), (61, 112), (76, 116), (81, 105), (74, 90)], False),
    ("teresMajor", [(58, 114), (54, 124), (63, 129), (73, 123), (75, 118)], False),
    ("lats", [(53, 127), (57, 152), (64, 180), (74, 200), (84, 194), (90, 168), (94, 142), (90, 120), (77, 119), (66, 131)], False),
    ("erectors", [(90, 150), (86, 188), (87, 212), (96, 216), (98, 190), (97, 156)], False),
    ("tricepsLong", [(46, 119), (42, 140), (43, 164), (49, 169), (52, 146), (53, 123)], False),
    ("tricepsLateralMedial", [(41, 117), (35, 136), (35, 158), (41, 171), (42, 150), (43, 128)], False),
    ("forearmExtensors", [(38, 177), (31, 192), (25, 216), (21, 244), (29, 247), (36, 222), (43, 197), (47, 180)], False),
    ("forearmFlexors", [(33, 176), (26, 192), (19, 218), (15, 244), (20, 245), (24, 216), (30, 192), (36, 177)], False),
    ("gluteMedMin", [(66, 206), (62, 222), (70, 227), (83, 215), (80, 204)], False),
    ("gluteMax", [(70, 229), (63, 247), (71, 263), (90, 266), (99, 254), (99, 222), (85, 216)], False),
    ("hamstrings", [(63, 268), (61, 296), (67, 320), (79, 325), (91, 315), (93, 286), (89, 268), (75, 266)], False),
    ("adductors", [(92, 272), (94, 300), (97, 296), (98, 268)], False),
    ("calvesGastrocnemius", [(68, 334), (63, 356), (69, 378), (78, 383), (87, 372), (90, 350), (84, 334)], False),
    ("calvesSoleus", [(69, 381), (71, 404), (80, 409), (85, 400), (84, 380)], False),
]


def regions(shapes):
    out = []
    for name, pts, center in shapes:
        out.append((name, pts))
        if not center:
            out.append((name, mirror(pts)))
    return out


def silhouette(half):
    return half + list(reversed(mirror(half)))[1:]


def catmull(pts, steps=6):
    n = len(pts)
    out = []
    for i in range(n):
        p0, p1, p2, p3 = pts[i - 1], pts[i], pts[(i + 1) % n], pts[(i + 2) % n]
        for s in range(steps):
            t = s / steps
            t2, t3 = t * t, t * t * t
            out.append(tuple(0.5 * ((2 * p1[k]) + (-p0[k] + p2[k]) * t + (2 * p0[k] - 5 * p1[k] + 4 * p2[k] - p3[k]) * t2
                                    + (-p0[k] + 3 * p1[k] - 3 * p2[k] + p3[k]) * t3) for k in range(2)))
    return out


def swift(path):
    def arr(pts):
        return "[" + ", ".join(f"P({x:g}, {y:g})" for x, y in pts) + "]"
    lines = ["// Generated by docs/anatomy/body2d.py. Edit the Python source and regenerate.", "",
             "import CoreGraphics", "", "enum BodyMap2DData {",
             "    private static func P(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }",
             "    static let size = CGSize(width: 200, height: 440)",
             f"    static let head = CGRect(x: {HEAD[0]-HEAD[2]}, y: {HEAD[1]-HEAD[3]}, width: {2*HEAD[2]}, height: {2*HEAD[3]})",
             f"    static let silhouetteFront: [CGPoint] = {arr(silhouette(SIL_FRONT))}",
             f"    static let silhouetteBack: [CGPoint] = {arr(silhouette(SIL_BACK))}"]
    for view, shapes in (("front", FRONT), ("back", BACK)):
        lines.append(f"    static let {view}: [(muscle: String, points: [CGPoint])] = [")
        for name, pts in regions(shapes):
            lines.append(f'        ("{name}", {arr(pts)}),')
        lines.append("    ]")
    lines.append("}")
    open(path, "w").write("\n".join(lines) + "\n")


def preview(path):
    from PIL import Image, ImageDraw
    S = 2
    img = Image.new("RGB", (2 * 200 * S + 40, 440 * S + 20), (245, 245, 247))
    for i, shapes in enumerate((FRONT, BACK)):
        ox = 10 + i * (200 * S + 20)
        d = ImageDraw.Draw(img)
        def tr(pts):
            return [(ox + x * S, 10 + y * S) for x, y in pts]
        d.polygon(tr(catmull(silhouette(SIL_FRONT))), fill=(205, 205, 212))
        cx, cy, rx, ry = HEAD
        d.ellipse([ox + (cx - rx) * S, 10 + (cy - ry) * S, ox + (cx + rx) * S, 10 + (cy + ry) * S], fill=(205, 205, 212))
        for k, (name, pts) in enumerate(regions(shapes)):
            h = (hash(name) % 200)
            col = (230, 90 + h // 3, 60 + (h * 7) % 120)
            d.polygon(tr(catmull(pts)), fill=col, outline=(255, 255, 255))
    img.save(path)


if __name__ == "__main__":
    swift(sys.argv[1])
    if len(sys.argv) > 2:
        preview(sys.argv[2])
