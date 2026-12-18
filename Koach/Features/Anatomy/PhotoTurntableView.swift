import SwiftUI

/// A 360° photo layer built from reference renders of the muscle figure.
/// Drag sideways to turn the figure; neighbouring frames cross-fade so the turn feels continuous.
/// The renders cover the front and back; the side views between them are bridged by a cross-fade,
/// and some frames are mirrored to fill the other half of the turn.
struct PhotoTurntableView: View {
    /// One frame on the turntable: an image in the asset catalog, optionally flipped left to right.
    struct Frame { let asset: Int; let mirrored: Bool }

    /// Frames in turning order, spread evenly around the circle.
    /// Asset numbers match `Assets.xcassets/Turntable/turntable-NN` (see docs/anatomy/turntable.py).
    static let frames: [Frame] = [
        // Front, from slightly left of centre through to a right three-quarter view.
        .init(asset: 10, mirrored: false), .init(asset: 9, mirrored: false), .init(asset: 3, mirrored: false),
        .init(asset: 0, mirrored: false), .init(asset: 2, mirrored: false), .init(asset: 6, mirrored: false),
        .init(asset: 1, mirrored: false), .init(asset: 5, mirrored: false), .init(asset: 4, mirrored: false),
        .init(asset: 8, mirrored: false), .init(asset: 7, mirrored: false),
        // Back, from the right three-quarter round to the left.
        .init(asset: 14, mirrored: false), .init(asset: 11, mirrored: false), .init(asset: 13, mirrored: false),
        .init(asset: 15, mirrored: false), .init(asset: 12, mirrored: false), .init(asset: 14, mirrored: true),
        // Mirrored front three-quarters to close the circle.
        .init(asset: 7, mirrored: true), .init(asset: 8, mirrored: true),
    ]
    static let frontIndex = 3.0
    static let backIndex = 13.0
    /// Points of horizontal drag per frame.
    private let pointsPerFrame: CGFloat = 16

    @State private var position = PhotoTurntableView.frontIndex
    @State private var dragStart: Double?
    @State private var zoom: CGFloat = 1
    @State private var zoomStart: CGFloat?
    @State private var spinning = false

    private var count: Int { Self.frames.count }

    var body: some View {
        ZStack(alignment: .bottom) {
            figure
                .scaleEffect(zoom, anchor: .center)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(.rect)
                .gesture(drag)
                .simultaneousGesture(magnify)
                .clipped()
            controls
        }
        .task(id: spinning) {
            guard spinning else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(33))
                position += 0.06
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("360 degree photo of the muscle figure. Drag sideways to turn it.")
    }

    // MARK: Drawing

    private var figure: some View { TurntableFigure(position: position) }

    // MARK: Gestures

    private var drag: some Gesture {
        DragGesture(minimumDistance: 2)
            .onChanged { value in
                spinning = false
                if dragStart == nil { dragStart = position }
                position = (dragStart ?? position) - Double(value.translation.width / pointsPerFrame)
            }
            .onEnded { value in
                dragStart = nil
                // A little momentum so a flick keeps turning.
                let fling = Double(value.predictedEndTranslation.width - value.translation.width) / Double(pointsPerFrame)
                withAnimation(.easeOut(duration: 0.5)) { position -= max(-3, min(3, fling * 0.4)) }
            }
    }

    private var magnify: some Gesture {
        MagnifyGesture()
            .onChanged { value in
                if zoomStart == nil { zoomStart = zoom }
                zoom = min(3, max(1, (zoomStart ?? 1) * value.magnification))
            }
            .onEnded { _ in zoomStart = nil }
    }

    // MARK: Controls

    private var controls: some View {
        HStack(spacing: 8) {
            turnButton("Front", to: Self.frontIndex)
            turnButton("Back", to: Self.backIndex)
            Button {
                Haptics.tap(); spinning.toggle()
            } label: {
                Image(systemName: spinning ? "pause.fill" : "rotate.3d").frame(width: 30, height: 26)
                    .foregroundStyle(spinning ? Theme.accent : .primary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Spin")
            Button {
                Haptics.tap()
                withAnimation(.snappy) { zoom = 1 }
            } label: {
                Image(systemName: "arrow.counterclockwise").frame(width: 30, height: 26)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Reset zoom")
        }
        .padding(8)
        .background(.ultraThinMaterial, in: .rect(cornerRadius: 14))
        .padding(8)
    }

    private func turnButton(_ title: String, to target: Double) -> some View {
        Button(title) {
            spinning = false
            // Turn the short way round to the target frame.
            let n = Double(count)
            var delta = (target - position).truncatingRemainder(dividingBy: n)
            if delta > n / 2 { delta -= n } else if delta < -n / 2 { delta += n }
            withAnimation(.easeInOut(duration: 0.6)) { position += delta }
        }
        .font(.caption.bold())
        .buttonStyle(.bordered)
        .controlSize(.small)
    }
}

/// Draws the turntable at a fractional frame position. `Animatable`, so animated turns pass
/// through every frame in between instead of jumping to the end.
private struct TurntableFigure: View, Animatable {
    var position: Double
    var animatableData: Double {
        get { position }
        set { position = newValue }
    }

    var body: some View {
        let frames = PhotoTurntableView.frames
        let n = Double(frames.count)
        let wrapped = (position.truncatingRemainder(dividingBy: n) + n).truncatingRemainder(dividingBy: n)
        let i0 = Int(wrapped) % frames.count
        let i1 = (i0 + 1) % frames.count
        let t = wrapped - Double(i0)
        return ZStack {
            frameImage(frames[i0])
            frameImage(frames[i1]).opacity(t)
        }
    }

    private func frameImage(_ frame: PhotoTurntableView.Frame) -> some View {
        let name = String(format: "turntable-%02d", frame.asset)
        return Image(name)
            .resizable()
            .scaledToFit()
            .mask(Image(name + "-mask").resizable().scaledToFit())
            .scaleEffect(x: frame.mirrored ? -1 : 1, y: 1)
            .accessibilityHidden(true)
    }
}

#Preview {
    PhotoTurntableView().frame(height: 540)
}
