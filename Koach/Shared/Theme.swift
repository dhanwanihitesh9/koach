import SwiftUI
import UIKit

enum AppInfo {
    static let name = "Koach"
    static let tagline = "Be the best version of you"
}

enum Theme {
    static let accent = Color(red: 1.0, green: 0.42, blue: 0.21)       // energetic orange
    static let accent2 = Color(red: 0.36, green: 0.42, blue: 1.0)      // electric indigo
    static let good = Color.green
    static let protein = Color(red: 0.93, green: 0.30, blue: 0.40)
    static let carbs = Color(red: 0.98, green: 0.74, blue: 0.20)
    static let fat = Color(red: 0.36, green: 0.70, blue: 0.95)
    static let gradient = LinearGradient(colors: [accent, Color(red: 1, green: 0.25, blue: 0.45)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing)
}

// MARK: - Glass card that uses Liquid Glass on iOS 26+ and material on older systems

struct CardModifier: ViewModifier {
    var tint: Color? = nil
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .glassEffect(tint.map { Glass.regular.tint($0.opacity(0.25)) } ?? Glass.regular,
                             in: .rect(cornerRadius: 24))
        } else {
            content
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background((tint ?? .clear).opacity(0.12), in: .rect(cornerRadius: 24))
                .background(.ultraThinMaterial, in: .rect(cornerRadius: 24))
        }
    }
}

extension View {
    func card(tint: Color? = nil) -> some View { modifier(CardModifier(tint: tint)) }

    @ViewBuilder
    func primaryButton() -> some View {
        if #available(iOS 26.0, *) {
            self.buttonStyle(.glassProminent)
        } else {
            self.buttonStyle(.borderedProminent)
        }
    }
}

// MARK: - Rings and small components

struct RingView: View {
    var progress: Double
    var color: Color = Theme.accent
    var lineWidth: CGFloat = 12

    var body: some View {
        ZStack {
            Circle().stroke(color.opacity(0.18), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: min(max(progress, 0), 1))
                .stroke(color.gradient, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.spring(response: 0.6, dampingFraction: 0.8), value: progress)
        }
    }
}

struct MacroBar: View {
    var label: String
    var value: Double
    var target: Double
    var color: Color
    var unit = "g"

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(label).font(.caption.weight(.semibold))
                Spacer()
                Text("\(Int(value)) / \(Int(target)) \(unit)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(color.opacity(0.18))
                    Capsule().fill(color.gradient)
                        .frame(width: geo.size.width * min(target > 0 ? value / target : 0, 1))
                        .animation(.spring, value: value)
                }
            }
            .frame(height: 8)
        }
    }
}

struct StatTile: View {
    var title: String
    var value: String
    var symbol: String
    var color: Color = Theme.accent

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: symbol).font(.title3).foregroundStyle(color)
            Text(value).font(.title2.bold().monospacedDigit()).contentTransition(.numericText())
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
        .card()
    }
}

struct CoachBubble: View {
    var text: String
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "figure.strengthtraining.traditional")
                .font(.title3)
                .foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .background(Theme.gradient, in: .circle)
            Text(text).font(.callout)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .card(tint: Theme.accent)
    }
}

struct LoadingCoach: View {
    var text = "Coach is thinking…"
    var body: some View {
        HStack(spacing: 12) {
            ProgressView()
            Text(text).font(.callout).foregroundStyle(.secondary)
        }
        .card()
    }
}

struct ErrorCard: View {
    var message: String
    var body: some View {
        Label(message, systemImage: "exclamationmark.triangle.fill")
            .font(.callout)
            .foregroundStyle(.orange)
            .card(tint: .orange)
    }
}

enum Haptics {
    static func tap() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    static func heavy() { UIImpactFeedbackGenerator(style: .heavy).impactOccurred() }
}
