# Koach anatomy models

Both body models are Koach's own: drawn in code from general anatomy knowledge, with no third-party
artwork or 3D meshes. Each of the 33 muscle regions in `Koach/Models/Muscles.swift` is its own shape,
so it can be coloured and tapped on its own.

| File | What it makes | Regenerate |
| --- | --- | --- |
| `body2d.py` | Front and back muscle map (`Koach/Features/Anatomy/BodyMap2DData.swift`) | `python3 docs/anatomy/body2d.py Koach/Features/Anatomy/BodyMap2DData.swift preview.png` |
| `body3d.py` | Stylised 3D body of ellipsoids (`Koach/Features/Anatomy/Body3DData.swift`) | `python3 docs/anatomy/body3d.py Koach/Features/Anatomy/Body3DData.swift preview.png` |

The optional second argument writes a preview image (the 3D preview needs numpy). Shapes on the body's
left are mirrored to the right automatically.
