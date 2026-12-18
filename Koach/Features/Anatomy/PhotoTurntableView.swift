import SwiftUI

/// A 360° photo layer built from reference renders of the muscle figure.
/// Drag sideways to turn the figure. The frames come from docs/anatomy/turntable.py: the reference shots in
/// turning order with optical-flow in-between frames, so neighbouring views morph instead of jumping. The shots
/// have no side views, so the front/back change is bridged by narrowing the figure mid-turn.
struct PhotoTurntableView: View {
    /// Frames in turning order (`Assets.xcassets/Turntable/turntable-NNN`), spread evenly around the circle.
    static let frameCount = 76
    static let frontIndex = 12.0
    static let backIndex = 52.0
    /// Points of horizontal drag per frame.
    private let pointsPerFrame: CGFloat = 5

    @State private var position = PhotoTurntableView.frontIndex
    @State private var dragStart: Double?
    @State private var zoom: CGFloat = 1
    @State private var zoomStart: CGFloat?
    @State private var spinning = false

    private var count: Int { Self.frameCount }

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
                position += 0.25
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
                withAnimation(.easeOut(duration: 0.5)) { position -= max(-12, min(12, fling * 0.4)) }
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
        let count = PhotoTurntableView.frameCount
        let n = Double(count)
        let wrapped = (position.truncatingRemainder(dividingBy: n) + n).truncatingRemainder(dividingBy: n)
        let i0 = Int(wrapped) % count
        let i1 = (i0 + 1) % count
        let t = wrapped - Double(i0)
        return ZStack {
            frameImage(i0)
            frameImage(i1).opacity(t)
        }
    }

    private func frameImage(_ index: Int) -> some View {
        let name = String(format: "turntable-%03d", index)
        return Image(name)
            .resizable()
            .scaledToFit()
            .mask(Image(name + "-mask").resizable().scaledToFit())
            .accessibilityHidden(true)
    }
}

#Preview {
    PhotoTurntableView().frame(height: 540)
}
