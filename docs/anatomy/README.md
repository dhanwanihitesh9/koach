# Koach anatomy models

Both body models are Koach's own: drawn in code from general anatomy knowledge, with no third-party
artwork or 3D meshes. Each of the 33 muscle regions in `Koach/Models/Muscles.swift` is its own shape,
so it can be coloured and tapped on its own.

| File | What it makes | Regenerate |
| --- | --- | --- |
| `body2d.py` | Front and back muscle map (`Koach/Features/Anatomy/BodyMap2DData.swift`) | `python3 docs/anatomy/body2d.py Koach/Features/Anatomy/BodyMap2DData.swift preview.png` |
| `sculpt3d.py` | Sculpted 3D écorché, one mesh per named muscle (`Koach/Features/Anatomy/Body3DData.swift`) | `pip install scikit-image pyfqmr` then `python3 docs/anatomy/sculpt3d.py Koach/Features/Anatomy/Body3DData.swift preview` (about 2.5 minutes) |

The optional second argument writes a preview image (the 3D preview needs numpy). Shapes on the body's
left are mirrored to the right automatically.

## 3D body (v5, sculpted)

Built the way a sculptor blocks out an écorché, but in code:
1. A deep layer (skull and face, ribcage, pelvis, scapula, clavicle, bones, joints, hands with fingers, feet
   with toes) made of ellipsoids and rounded cones fused with a smooth union.
2. Every muscle is a bundle of fibres; each fibre is a spindle from origin to insertion that swells into a
   belly and tapers into tendon. Fibres of one muscle fuse softly; different muscles meet with a tight blend,
   leaving the crease between them. Fibre paths are snapped onto the deep layer.
3. The combined signed-distance field is meshed with marching cubes (4 mm), simplified to about 110k
   triangles, and each triangle is labelled with the muscle or body part it belongs to (114 pieces, left
   and right separate). Normals come from the field gradient, so shading is smooth across piece borders.

Each piece carries its anatomical name and the training region it counts toward. Tendons and muscles Koach
does not track on their own (serratus anterior, sartorius, fibularis longus, Achilles tendon) are named but
have no region. Deep muscles (rhomboids, transversus abdominis) show up with Isolate.

The preview renderer culls back faces, so broken triangle winding would show up as holes in the preview.

In the app: drag in any direction to rotate, pinch to zoom, tap for the name, Front/Back/Left/Right
presets, Spin, Isolate, Anatomy colours, and a searchable list of every muscle.

## Training load colours

`MuscleStats.load` sums completed working sets (primary 1.0, secondary 0.5) and fades each set with a 4-day
half-life. At a steady weekly volume the load settles near 0.9 x weekly sets, so it is read against the top
of each muscle's weekly target: pale = barely trained or fading, deep red = fully trained, near-black =
overreaching (above 1.2). A balanced body is one even dark shade; the Evenness score measures that.
