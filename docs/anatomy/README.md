# Koach anatomy models

Both body models are Koach's own: drawn in code from general anatomy knowledge, with no third-party
artwork or 3D meshes. Each of the 33 muscle regions in `Koach/Models/Muscles.swift` is its own shape,
so it can be coloured and tapped on its own.

| File | What it makes | Regenerate |
| --- | --- | --- |
| `body2d.py` | Front and back muscle map (`Koach/Features/Anatomy/BodyMap2DData.swift`) | `python3 docs/anatomy/body2d.py Koach/Features/Anatomy/BodyMap2DData.swift preview.png` |
| `body3d.py` | Anatomical 3D body: lofted base body plus one mesh per muscle head (`Koach/Features/Anatomy/Body3DData.swift`) | `python3 docs/anatomy/body3d.py Koach/Features/Anatomy/Body3DData.swift preview.png [anatomy-preview.png]` |

The optional second argument writes a preview image (the 3D preview needs numpy). Shapes on the body's
left are mirrored to the right automatically.

## 3D body (v2)

Each muscle head is a patch laid on the base body and described by keyframes along its length (where it
starts and ends across the surface, and how thick its belly is). Edges taper into the surface, so neighbouring
heads read as separate muscles. Every patch carries its anatomical name (for example "Pectoralis major,
sternal head" or "Semimembranosus") and the training region it counts toward. Tendons and muscles Koach does
not track on their own (serratus anterior, sartorius, fibularis longus, Achilles tendon) are shown and
named but have no region. Deep muscles (rhomboids, transversus abdominis) sit under the superficial layer and
show up with Isolate.

The preview renderer culls back faces, so a broken triangle winding shows up as holes in the preview.

In the app: drag in any direction to rotate, pinch to zoom, tap for the name, Front/Back/Left/Right
presets, Spin, Isolate, Anatomy colours, and a searchable list of every muscle.

## Training load colours

`MuscleStats.load` sums completed working sets (primary 1.0, secondary 0.5) and fades each set with a 4-day
half-life. At a steady weekly volume the load settles near 0.9 x weekly sets, so it is read against the top
of each muscle's weekly target: pale = barely trained or fading, deep red = fully trained, near-black =
overreaching (above 1.2). A balanced body is one even dark shade; the Evenness score measures that.
