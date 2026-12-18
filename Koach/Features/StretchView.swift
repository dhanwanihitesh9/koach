import SwiftUI

/// Post-workout cooldown: guided stretches with steps, posture cues and a hold timer.
struct StretchView: View {
    let session: WorkoutSession
    @Environment(\.dismiss) private var dismiss
    @State private var index = 0
    @State private var holdEnds: Date?
    @State private var profile = ProfileStore.load()

    private var items: [StretchItem] { session.stretches }

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                if items.isEmpty {
                    ContentUnavailableView("No stretches", systemImage: "figure.cooldown")
                } else {
                    ProgressView(value: Double(index), total: Double(items.count))
                        .tint(Theme.accent)
                    TabView(selection: $index) {
                        ForEach(Array(items.enumerated()), id: \.offset) { i, item in
                            StretchCard(item: item).tag(i).padding(.horizontal)
                        }
                    }
                    .tabViewStyle(.page(indexDisplayMode: .never))
                    holdControl
                }
                summaryCard
            }
            .padding(.vertical)
            .aiConsentGate()
            .navigationTitle("Cool down")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                ToolbarItem(placement: .topBarLeading) {
                    ShareLink(item: ShareFormatter.result(session, unit: profile.unit)) {
                        Image(systemName: "square.and.arrow.up")
                    }
                }
            }
        }
    }

    @ViewBuilder private var holdControl: some View {
        let item = items[min(index, items.count - 1)]
        if let holdEnds {
            TimelineView(.periodic(from: .now, by: 0.25)) { ctx in
                let left = max(0, holdEnds.timeIntervalSince(ctx.date))
                HStack {
                    ZStack {
                        RingView(progress: left / Double(max(item.seconds, 1)), color: Theme.accent2, lineWidth: 8)
                        Text("\(Int(left.rounded(.up)))").font(.title2.bold().monospacedDigit())
                    }
                    .frame(width: 80, height: 80)
                    Text(left > 0 ? "Breathe slowly. Relax into it." : "Nice. Next one.").font(.headline)
                }
                .onChange(of: left == 0) { _, done in
                    if done {
                        Haptics.success()
                        self.holdEnds = nil
                        if index < items.count - 1 { withAnimation { index += 1 } }
                    }
                }
            }
        } else {
            Button {
                holdEnds = .now.addingTimeInterval(TimeInterval(item.seconds))
                Haptics.tap()
            } label: {
                Label("Start \(item.seconds)s hold", systemImage: "timer").frame(maxWidth: .infinity)
            }
            .primaryButton().controlSize(.large).padding(.horizontal)
        }
    }

    @ViewBuilder private var summaryCard: some View {
        if session.status == .completed {
            ScrollView {
                VStack(spacing: 10) {
                    BodyMapView(highlights: BodyHighlights.session(session)).frame(height: 160)
                    if let summary = session.summary { CoachBubble(text: summary) }
                }
            }
            .frame(maxHeight: 240).padding(.horizontal)
        }
    }
}

struct StretchCard: View {
    let item: StretchItem

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Image(systemName: item.symbol ?? "figure.cooldown")
                    .font(.system(size: 90))
                    .foregroundStyle(Theme.gradient)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .symbolEffect(.breathe)
                Text(item.name).font(.title.bold())
                Text("\(item.target) · \(item.seconds)s each side if one-sided").foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 8) {
                    Text("How").font(.headline)
                    ForEach(Array(item.steps.enumerated()), id: \.offset) { i, step in
                        HStack(alignment: .top) {
                            Text("\(i + 1)").font(.caption.bold()).frame(width: 22, height: 22)
                                .background(Theme.accent.opacity(0.2), in: .circle)
                            Text(step)
                        }
                    }
                }
                .card()
                VStack(alignment: .leading, spacing: 8) {
                    Text("Posture check").font(.headline)
                    ForEach(item.postureCues, id: \.self) { cue in
                        Label(cue, systemImage: "checkmark.circle").foregroundStyle(.green)
                    }
                }
                .card()
                Link(destination: URL(string: "https://www.youtube.com/results?search_query=\(item.name.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "")+stretch+form")!) {
                    Label("Watch a demo video", systemImage: "play.rectangle.fill")
                }
                .font(.callout.bold())
            }
        }
    }
}
