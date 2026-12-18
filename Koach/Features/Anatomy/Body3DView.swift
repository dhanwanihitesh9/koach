import SwiftUI
import RealityKit
import UIKit

/// Koach's own stylised 3D body. Each muscle region is its own shape (generated in docs/anatomy/body3d.py),
/// so it can be coloured and tapped on its own. Drag to rotate 360 degrees, pinch to zoom.
struct Body3DView: View {
    var highlights: [Muscle: MuscleHighlight]
    @Binding var selected: Muscle?
    @State private var root = Entity()

    var body: some View {
        RealityView { content in
            content.camera = .virtual
            root.name = "koach-body"
            root.position = [0, -0.95, 0]
            for (i, part) in Body3DData.parts.enumerated() {
                let entity = ModelEntity(mesh: .generateSphere(radius: 1), materials: [Self.material(base: part.muscle == nil)])
                entity.name = part.muscle.map { "m:\($0):\(i)" } ?? "base:\(i)"
                entity.position = part.center
                entity.scale = part.radii
                let r = part.rotation * (.pi / 180)
                entity.orientation = simd_quatf(angle: r.z, axis: [0, 0, 1])
                    * simd_quatf(angle: r.y, axis: [0, 1, 0])
                    * simd_quatf(angle: r.x, axis: [1, 0, 0])
                if part.muscle != nil {
                    entity.components.set(CollisionComponent(shapes: [.generateSphere(radius: 1)]))
                    entity.components.set(InputTargetComponent())
                }
                root.addChild(entity)
            }
            content.add(root)

            let light = DirectionalLight()
            light.light.intensity = 2500
            light.look(at: [0, 0, 0], from: [0.6, 1.2, 1.5], relativeTo: nil)
            content.add(light)
            let back = DirectionalLight()
            back.light.intensity = 900
            back.look(at: [0, 0, 0], from: [-0.6, 0.6, -1.5], relativeTo: nil)
            content.add(back)

            let camera = PerspectiveCamera()
            camera.look(at: [0, 0, 0], from: [0, 0.05, 2.6], relativeTo: nil)
            content.add(camera)
            apply(highlights, selected: selected)
        } update: { _ in
            apply(highlights, selected: selected)
        }
        .realityViewCameraControls(.orbit)
        .gesture(SpatialTapGesture().targetedToAnyEntity().onEnded { value in
            let parts = value.entity.name.split(separator: ":")
            guard parts.count >= 2, parts[0] == "m", let m = Muscle(rawValue: String(parts[1])) else { return }
            Haptics.tap()
            selected = selected == m ? nil : m
        })
        .overlay(alignment: .bottomTrailing) {
            Label("Drag to rotate", systemImage: "rotate.3d").font(.caption2).foregroundStyle(.secondary).padding(8)
        }
    }

    private static func material(base: Bool, color: UIColor? = nil) -> SimpleMaterial {
        let c = color ?? (base ? UIColor(white: 0.78, alpha: 1) : UIColor(white: 0.86, alpha: 1))
        return SimpleMaterial(color: c, roughness: .float(base ? 0.7 : 0.45), isMetallic: false)
    }

    private func apply(_ highlights: [Muscle: MuscleHighlight], selected: Muscle?) {
        for child in root.children {
            guard let model = child as? ModelEntity else { continue }
            let parts = child.name.split(separator: ":")
            guard parts.count >= 2, parts[0] == "m", let m = Muscle(rawValue: String(parts[1])) else { continue }
            var color: UIColor?
            if let h = highlights[m], h.intensity > 0 {
                let mix = 0.25 + 0.75 * min(h.intensity, 1)
                color = Self.blend(UIColor(white: 0.86, alpha: 1), UIColor(h.color), amount: mix)
            }
            if m == selected { color = UIColor(Theme.accent2) }
            model.model?.materials = [Self.material(base: false, color: color)]
        }
    }

    private static func blend(_ a: UIColor, _ b: UIColor, amount t: Double) -> UIColor {
        var (r1, g1, b1, a1): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        var (r2, g2, b2, a2): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        a.getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
        b.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        let k = CGFloat(t)
        return UIColor(red: r1 + (r2 - r1) * k, green: g1 + (g2 - g1) * k, blue: b1 + (b2 - b1) * k, alpha: 1)
    }
}
