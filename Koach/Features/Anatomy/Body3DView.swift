import SwiftUI
import RealityKit
import UIKit

/// Builds RealityKit meshes from the generated grids in Body3DData (see docs/anatomy/body3d.py). Built once and cached.
@MainActor
enum Body3DMeshes {
    enum Side: String { case left = "L", right = "R", centre = "C" }

    struct Piece {
        let partIndex: Int
        let side: Side
        let mesh: MeshResource
        var part: Body3DData.Part { Body3DData.parts[partIndex] }
        var entityName: String { "p:\(partIndex):\(side.rawValue)" }
    }

    private static var cache: [Piece]?

    static func pieces() -> [Piece] {
        if let cache { return cache }
        var out: [Piece] = []
        for (i, part) in Body3DData.parts.enumerated() {
            guard let data = Data(base64Encoded: part.data) else { continue }
            let raw: [Int16] = data.withUnsafeBytes { Array($0.bindMemory(to: Int16.self)) }
            let k = 1 / Body3DData.scale
            var points: [SIMD3<Float>] = []
            points.reserveCapacity(raw.count / 3)
            var j = 0
            while j + 2 < raw.count {
                points.append(SIMD3(Float(Int16(littleEndian: raw[j])) * k,
                                    Float(Int16(littleEndian: raw[j + 1])) * k,
                                    Float(Int16(littleEndian: raw[j + 2])) * k))
                j += 3
            }
            let tris = gridTriangles(rows: part.rows, cols: part.cols, wrap: part.wrap)
            let sides: [Side] = part.mirror ? [.left, .right] : [.centre]
            for side in sides {
                var p = points
                var t = tris
                if side == .right {
                    p = p.map { SIMD3(-$0.x, $0.y, $0.z) }
                    var m = 0
                    while m + 2 < t.count { t.swapAt(m + 1, m + 2); m += 3 }
                }
                var d = MeshDescriptor(name: "\(part.name)-\(side.rawValue)")
                d.positions = MeshBuffers.Positions(p)
                d.normals = MeshBuffers.Normals(vertexNormals(p, t))
                d.primitives = .triangles(t)
                if let mesh = try? MeshResource.generate(from: [d]) {
                    out.append(Piece(partIndex: i, side: side, mesh: mesh))
                }
            }
        }
        cache = out
        return out
    }

    /// Two triangles per grid cell, wound so the outside faces the camera.
    static func gridTriangles(rows: Int, cols: Int, wrap: Bool) -> [UInt32] {
        var out: [UInt32] = []
        let cMax = wrap ? cols : cols - 1
        out.reserveCapacity((rows - 1) * cMax * 6)
        for i in 0..<(rows - 1) {
            for j in 0..<cMax {
                let a = UInt32(i * cols + j), b = UInt32((i + 1) * cols + j)
                let c = UInt32(i * cols + (j + 1) % cols), d = UInt32((i + 1) * cols + (j + 1) % cols)
                out += [a, b, c, c, b, d]
            }
        }
        return out
    }

    static func vertexNormals(_ p: [SIMD3<Float>], _ t: [UInt32]) -> [SIMD3<Float>] {
        var n = [SIMD3<Float>](repeating: .zero, count: p.count)
        var m = 0
        while m + 2 < t.count {
            let a = Int(t[m]), b = Int(t[m + 1]), c = Int(t[m + 2])
            let f = simd_cross(p[b] - p[a], p[c] - p[a])
            n[a] += f; n[b] += f; n[c] += f
            m += 3
        }
        return n.map { simd_length($0) > 1e-12 ? simd_normalize($0) : SIMD3(0, 1, 0) }
    }
}

/// Koach's own anatomical 3D body. Every muscle head is its own mesh with its anatomical name, so it can be
/// coloured, tapped and isolated. Drag in any direction to rotate in 3D, pinch to zoom.
struct Body3DView: View {
    var highlights: [Muscle: MuscleHighlight]
    @Binding var selected: Muscle?

    @State private var pivot = Entity()
    @State private var body3D = Entity()
    @State private var camera = PerspectiveCamera()
    @State private var selectedPart: Int?
    @State private var selectedSide: Body3DMeshes.Side = .left
    @State private var yaw: Float = 0
    @State private var pitch: Float = 0.06
    @State private var zoom: Float = 1
    @State private var focusY: Float = 0.95
    @State private var dragStart: SIMD2<Float>?
    @State private var zoomStart: Float?
    @State private var spinning = false
    @State private var isolate = false
    @State private var anatomyColours = false
    @State private var showList = false

    var body: some View {
        RealityView { content in
            content.camera = .virtual
            body3D.name = "koach-body"
            for piece in Body3DMeshes.pieces() {
                let entity = ModelEntity(mesh: piece.mesh, materials: [Self.material(Self.restColour(piece.part, anatomy: false))])
                entity.name = piece.entityName
                if let shape = try? await ShapeResource.generateStaticMesh(from: piece.mesh) {
                    entity.components.set(CollisionComponent(shapes: [shape]))
                    entity.components.set(InputTargetComponent())
                }
                body3D.addChild(entity)
            }
            pivot.addChild(body3D)
            content.add(pivot)

            let key = DirectionalLight()
            key.light.intensity = 2600
            key.look(at: .zero, from: [0.7, 1.3, 1.6], relativeTo: nil)
            content.add(key)
            let fill = DirectionalLight()
            fill.light.intensity = 1100
            fill.look(at: .zero, from: [-0.9, 0.4, 0.8], relativeTo: nil)
            content.add(fill)
            let rim = DirectionalLight()
            rim.light.intensity = 1300
            rim.look(at: .zero, from: [0, 0.8, -1.8], relativeTo: nil)
            content.add(rim)

            content.add(camera)
            applyTransform(animated: false)
            applyColours()
        } update: { _ in
            applyColours()
        }
        .gesture(SpatialTapGesture().targetedToAnyEntity().onEnded { value in
            handleTap(value.entity.name)
        })
        .simultaneousGesture(DragGesture(minimumDistance: 3).onChanged { v in
            if dragStart == nil { dragStart = SIMD2(yaw, pitch); spinning = false }
            guard let start = dragStart else { return }
            yaw = start.x + Float(v.translation.width) * 0.012
            pitch = min(1.35, max(-1.35, start.y + Float(v.translation.height) * 0.009))
            applyTransform(animated: false)
        }.onEnded { _ in dragStart = nil })
        .simultaneousGesture(MagnifyGesture().onChanged { v in
            if zoomStart == nil { zoomStart = zoom }
            zoom = min(3.5, max(0.7, (zoomStart ?? 1) * Float(v.magnification)))
            applyTransform(animated: false)
        }.onEnded { _ in zoomStart = nil })
        .overlay(alignment: .top) { nameCard }
        .overlay(alignment: .bottom) { controls }
        .task(id: spinning) {
            while spinning && !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(16))
                yaw += 0.012
                applyTransform(animated: false)
            }
        }
        .onChange(of: selected) { _, new in
            if let i = selectedPart, Body3DData.parts[i].region != new?.rawValue { selectedPart = nil }
        }
        .sheet(isPresented: $showList) {
            MuscleListSheet { index in
                showList = false
                select(part: index, side: .left, focus: true)
            }
            .presentationDetents([.medium, .large])
        }
        .accessibilityLabel("3D muscle body. Drag to rotate, pinch to zoom, tap a muscle for its name.")
    }

    // MARK: Overlays

    @ViewBuilder private var nameCard: some View {
        if let i = selectedPart {
            let part = Body3DData.parts[i]
            let region = part.region.flatMap(Muscle.init(rawValue:))
            VStack(alignment: .leading, spacing: 2) {
                Text(part.name).font(.subheadline.bold()).fixedSize(horizontal: false, vertical: true)
                Text(subtitle(part, region: region))
                    .font(.caption).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.regularMaterial, in: .rect(cornerRadius: 12))
            .padding(8)
            .onTapGesture { selectedPart = nil; selected = nil }
        }
    }

    private func subtitle(_ part: Body3DData.Part, region: Muscle?) -> String {
        var bits: [String] = []
        if selectedSide == .left { bits.append("Left") } else if selectedSide == .right { bits.append("Right") }
        if let region { bits.append(region.label) } else { bits.append(part.kind == .tendon ? "Tendon or fascia" : "Not tracked separately") }
        return bits.joined(separator: " · ")
    }

    private var controls: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                viewButton("Front", yaw: 0)
                viewButton("Back", yaw: .pi)
                viewButton("Left", yaw: -.pi / 2)
                viewButton("Right", yaw: .pi / 2)
            }
            HStack(spacing: 14) {
                iconButton(spinning ? "pause.fill" : "rotate.3d", "Spin", on: spinning) { spinning.toggle() }
                iconButton("scope", "Isolate", on: isolate) { isolate.toggle() }
                iconButton("paintpalette", "Anatomy colours", on: anatomyColours) { anatomyColours.toggle() }
                iconButton("list.bullet", "All muscles", on: false) { showList = true }
                iconButton("arrow.counterclockwise", "Reset view", on: false) { reset() }
            }
        }
        .padding(8)
        .background(.ultraThinMaterial, in: .rect(cornerRadius: 14))
        .padding(8)
    }

    private func viewButton(_ title: String, yaw target: Float) -> some View {
        Button(title) {
            spinning = false
            yaw = target; pitch = 0.06
            applyTransform(animated: true)
        }
        .font(.caption.bold())
        .buttonStyle(.bordered)
        .controlSize(.small)
    }

    private func iconButton(_ icon: String, _ label: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: { Haptics.tap(); action() }) {
            Image(systemName: icon).font(.body).frame(width: 30, height: 26)
                .foregroundStyle(on ? Theme.accent : .primary)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    // MARK: Interaction

    private func handleTap(_ name: String) {
        let bits = name.split(separator: ":")
        guard bits.count == 3, bits[0] == "p", let i = Int(bits[1]), i < Body3DData.parts.count,
              Body3DData.parts[i].kind != .base, Body3DData.parts[i].kind != .skin else {
            selectedPart = nil
            return
        }
        Haptics.tap()
        if selectedPart == i && selectedSide.rawValue == bits[2] {
            selectedPart = nil
            selected = nil
        } else {
            select(part: i, side: Body3DMeshes.Side(rawValue: String(bits[2])) ?? .left, focus: false)
        }
    }

    private func select(part i: Int, side: Body3DMeshes.Side, focus: Bool) {
        let part = Body3DData.parts[i]
        selectedPart = i
        selectedSide = side
        selected = part.region.flatMap(Muscle.init(rawValue:))
        guard focus else { return }
        spinning = false
        yaw = side == .right ? part.facing : -part.facing
        pitch = 0.06
        focusY = part.centreY
        zoom = 1.9
        applyTransform(animated: true)
    }

    private func reset() {
        spinning = false
        yaw = 0; pitch = 0.06; zoom = 1; focusY = 0.95
        isolate = false
        applyTransform(animated: true)
    }

    private func applyTransform(animated: Bool) {
        let rotation = simd_quatf(angle: pitch, axis: [1, 0, 0]) * simd_quatf(angle: yaw, axis: [0, 1, 0])
        let pivotT = Transform(scale: .one, rotation: rotation, translation: .zero)
        let bodyT = Transform(scale: .one, rotation: simd_quatf(angle: 0, axis: [0, 1, 0]), translation: [0, -focusY, 0])
        let cameraT = Transform(scale: .one, rotation: simd_quatf(angle: 0, axis: [0, 1, 0]), translation: [0, 0, 2.45 / zoom])
        if animated {
            pivot.move(to: pivotT, relativeTo: pivot.parent, duration: 0.45, timingFunction: .easeInOut)
            body3D.move(to: bodyT, relativeTo: pivot, duration: 0.45, timingFunction: .easeInOut)
            camera.move(to: cameraT, relativeTo: camera.parent, duration: 0.45, timingFunction: .easeInOut)
        } else {
            pivot.transform = pivotT
            body3D.transform = bodyT
            camera.transform = cameraT
        }
    }

    // MARK: Colour

    private func applyColours() {
        for child in body3D.children {
            guard let model = child as? ModelEntity else { continue }
            let bits = child.name.split(separator: ":")
            guard bits.count == 3, let i = Int(bits[1]), i < Body3DData.parts.count else { continue }
            let part = Body3DData.parts[i]
            let region = part.region.flatMap(Muscle.init(rawValue:))
            var colour = Self.restColour(part, anatomy: anatomyColours)
            if !anatomyColours, let m = region, let h = highlights[m], h.intensity > 0 {
                colour = Self.blend(colour, UIColor(h.color), amount: 0.25 + 0.75 * min(h.intensity, 1))
            }
            let isPart = selectedPart == i && bits[2] == Substring(selectedSide.rawValue)
            if let m = region, m == selected { colour = UIColor(Theme.accent2) }
            if isPart { colour = Self.blend(UIColor(Theme.accent2), .white, amount: 0.25) }
            model.model?.materials = [Self.material(colour)]

            var opacity: Float = 1
            if isolate, selected != nil || selectedPart != nil {
                let keep = (region != nil && region == selected) || selectedPart == i
                opacity = keep ? 1 : (part.kind == .base || part.kind == .skin ? 0.18 : 0.1)
            }
            child.components.set(OpacityComponent(opacity: opacity))
        }
    }

    static func restColour(_ part: Body3DData.Part, anatomy: Bool) -> UIColor {
        switch part.kind {
        case .base:
            // Slightly darker than the muscles so any gap reads as a groove, not bare skin.
            return anatomy ? UIColor(red: 0.56, green: 0.24, blue: 0.21, alpha: 1)
                           : UIColor(red: 0.78, green: 0.75, blue: 0.74, alpha: 1)
        case .skin: return UIColor(red: 0.88, green: 0.84, blue: 0.80, alpha: 1)
        case .tendon: return UIColor(red: 0.95, green: 0.93, blue: 0.89, alpha: 1)
        case .muscle:
            if anatomy {
                return part.region == nil ? UIColor(red: 0.69, green: 0.33, blue: 0.29, alpha: 1)
                                          : UIColor(red: 0.76, green: 0.31, blue: 0.27, alpha: 1)
            }
            return part.region == nil ? UIColor(red: 0.84, green: 0.80, blue: 0.79, alpha: 1)
                                      : UIColor(red: 0.89, green: 0.85, blue: 0.84, alpha: 1)
        }
    }

    private static func material(_ colour: UIColor) -> PhysicallyBasedMaterial {
        var m = PhysicallyBasedMaterial()
        m.baseColor = .init(tint: colour)
        m.roughness = .init(floatLiteral: 0.5)
        m.metallic = .init(floatLiteral: 0)
        m.faceCulling = .none
        return m
    }

    static func blend(_ a: UIColor, _ b: UIColor, amount t: Double) -> UIColor {
        var (r1, g1, b1, a1): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        var (r2, g2, b2, a2): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        a.getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
        b.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        let k = CGFloat(min(max(t, 0), 1))
        return UIColor(red: r1 + (r2 - r1) * k, green: g1 + (g2 - g1) * k, blue: b1 + (b2 - b1) * k, alpha: 1)
    }
}

/// Every named structure in the 3D body, grouped by body area. Tapping one turns the body to face it.
struct MuscleListSheet: View {
    var onPick: (Int) -> Void
    @State private var query = ""

    private struct Row: Identifiable { let id: Int; let name: String; let region: Muscle?; let isTendon: Bool }

    private var rows: [Row] {
        var seen = Set<String>()
        var out: [Row] = []
        for (i, p) in Body3DData.parts.enumerated() where (p.kind == .muscle || p.kind == .tendon) && !seen.contains(p.name) {
            seen.insert(p.name)
            out.append(Row(id: i, name: p.name, region: p.region.flatMap(Muscle.init(rawValue:)), isTendon: p.kind == .tendon))
        }
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return out }
        return out.filter { $0.name.lowercased().contains(q) || ($0.region?.label.lowercased().contains(q) ?? false) }
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(Muscle.Group.allCases) { group in
                    let items = rows.filter { $0.region?.group == group }
                    if !items.isEmpty {
                        Section(group.rawValue) { ForEach(items) { row($0) } }
                    }
                }
                let other = rows.filter { $0.region == nil }
                if !other.isEmpty {
                    Section("Other structures") { ForEach(other) { row($0) } }
                }
            }
            .searchable(text: $query, prompt: "Search muscles")
            .navigationTitle("Muscles")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private func row(_ r: Row) -> some View {
        Button { onPick(r.id) } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(r.name).foregroundStyle(.primary)
                Text(r.region?.label ?? (r.isTendon ? "Tendon or fascia" : "Not tracked separately"))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}
