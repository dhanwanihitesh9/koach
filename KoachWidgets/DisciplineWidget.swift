import WidgetKit
import SwiftUI

/// Discipline score and rank, for the Home Screen or as a Lock Screen gauge.
struct DisciplineWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetStore.disciplineKind, provider: SnapshotProvider()) { entry in
            DisciplineWidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
                .widgetURL(URL(string: "koach://today"))
        }
        .configurationDisplayName("Discipline score")
        .description("Your score, rank and weekly streak.")
        .supportedFamilies([.systemSmall, .accessoryCircular, .accessoryInline])
    }
}

struct DisciplineWidgetView: View {
    let entry: SnapshotEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let snap = entry.snapshot ?? .placeholder
        switch family {
        case .accessoryCircular:
            Gauge(value: progress(snap)) {
                Image(systemName: snap.rankSymbol)
            } currentValueLabel: {
                Text("\(snap.disciplineScore)").monospacedDigit()
            }
            .gaugeStyle(.accessoryCircular)
            .widgetAccentable()
        case .accessoryInline:
            Label("\(snap.disciplineScore) · \(snap.rank)", systemImage: snap.rankSymbol)
        default:
            VStack(alignment: .leading, spacing: 4) {
                Label("Discipline", systemImage: snap.rankSymbol)
                    .font(.caption.bold()).foregroundStyle(WidgetTheme.accent)
                Text("\(snap.disciplineScore)").font(.system(size: 40, weight: .bold, design: .rounded)).monospacedDigit()
                    .minimumScaleFactor(0.6)
                Text(snap.rank).font(.headline)
                Spacer(minLength: 0)
                if let next = snap.nextRank, let pts = snap.pointsToNextRank {
                    Text("\(pts) to \(next)").font(.caption2).foregroundStyle(.secondary)
                }
                Label("\(snap.weekStreak)-week streak", systemImage: "flame.fill")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func progress(_ snap: WidgetSnapshot) -> Double { max(0, min(1, snap.rankProgress)) }
}
