import WidgetKit
import SwiftUI

/// Today's (or the next) workout, with calories for the day on the larger size.
struct TodayWorkoutWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetStore.widgetKind, provider: SnapshotProvider()) { entry in
            TodayWorkoutView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
                .widgetURL(URL(string: "koach://train"))
        }
        .configurationDisplayName("Today's workout")
        .description("Your next session, and how today's eating is going.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryInline])
    }
}

struct TodayWorkoutView: View {
    let entry: SnapshotEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        if let snap = entry.snapshot {
            switch family {
            case .accessoryInline: inline(snap)
            case .accessoryRectangular: rectangular(snap)
            case .systemMedium: medium(snap)
            default: small(snap)
            }
        } else {
            VStack(alignment: .leading, spacing: 4) {
                Image(systemName: "dumbbell.fill").foregroundStyle(WidgetTheme.accent)
                Text("Open Koach to plan your first session.").font(.caption)
            }
        }
    }

    @ViewBuilder private func inline(_ snap: WidgetSnapshot) -> some View {
        if let s = snap.next {
            Label("\(s.title) · \(s.whenLabel)", systemImage: "dumbbell.fill")
        } else {
            Label("Rest day", systemImage: "bed.double.fill")
        }
    }

    private func rectangular(_ snap: WidgetSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            if let s = snap.next {
                Label(s.title, systemImage: "dumbbell.fill").font(.headline).widgetAccentable()
                Text(s.whenLabel).font(.caption)
                if s.setsTotal > 0 {
                    ProgressView(value: Double(s.setsDone), total: Double(s.setsTotal))
                }
            } else {
                Label("Rest day", systemImage: "bed.double.fill").font(.headline).widgetAccentable()
                Text("Score \(snap.disciplineScore) · \(snap.rank)").font(.caption)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func small(_ snap: WidgetSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: "dumbbell.fill").foregroundStyle(WidgetTheme.accent)
                Spacer()
                Text("\(snap.disciplineScore)").font(.caption.bold().monospacedDigit())
                Image(systemName: snap.rankSymbol).font(.caption).foregroundStyle(WidgetTheme.accent2)
            }
            if let s = snap.next {
                Text(s.title).font(.headline).lineLimit(2)
                Text(s.whenLabel).font(.caption).foregroundStyle(.secondary)
                Spacer(minLength: 0)
                if s.setsTotal > 0 {
                    ProgressView(value: Double(s.setsDone), total: Double(s.setsTotal)).tint(WidgetTheme.accent)
                    Text("\(s.setsDone)/\(s.setsTotal) sets").font(.caption2).foregroundStyle(.secondary)
                }
            } else {
                Text("Rest day").font(.headline)
                Text("Recover well. Planned rest earns points.").font(.caption).foregroundStyle(.secondary)
                Spacer(minLength: 0)
            }
        }
    }

    private func medium(_ snap: WidgetSnapshot) -> some View {
        HStack(spacing: 14) {
            small(snap)
            VStack(alignment: .leading, spacing: 6) {
                if let s = snap.next, !s.exercises.isEmpty {
                    ForEach(s.exercises.prefix(3), id: \.self) { name in
                        Label(name, systemImage: "circle.fill").font(.caption).lineLimit(1)
                            .labelStyle(DotLabel())
                    }
                    if s.exercises.count > 3 {
                        Text("+\(s.exercises.count - 3) more").font(.caption2).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
                Gauge(value: min(snap.caloriesEaten, snap.calorieTarget), in: 0...max(snap.calorieTarget, 1)) {
                    Text("kcal")
                } currentValueLabel: {
                    Text("\(Int(snap.caloriesEaten)) / \(Int(snap.calorieTarget)) kcal").font(.caption2.monospacedDigit())
                }
                .gaugeStyle(.accessoryLinear).tint(WidgetTheme.accent2)
                Text("Protein \(Int(snap.proteinEaten))/\(Int(snap.proteinTarget)) g")
                    .font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
            }
        }
    }
}

private struct DotLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) {
            configuration.icon.font(.system(size: 5)).foregroundStyle(WidgetTheme.accent)
            configuration.title
        }
    }
}
