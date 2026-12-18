import WidgetKit
import SwiftUI

@main
struct KoachWidgetsBundle: WidgetBundle {
    var body: some Widget {
        TodayWorkoutWidget()
        DisciplineWidget()
        RestLiveActivity()
    }
}

enum WidgetTheme {
    static let accent = Color(red: 1.0, green: 0.42, blue: 0.21)
    static let accent2 = Color(red: 0.36, green: 0.42, blue: 1.0)
}

struct SnapshotEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot?
}

struct SnapshotProvider: TimelineProvider {
    func placeholder(in context: Context) -> SnapshotEntry {
        SnapshotEntry(date: .now, snapshot: .placeholder)
    }

    func getSnapshot(in context: Context, completion: @escaping (SnapshotEntry) -> Void) {
        completion(SnapshotEntry(date: .now, snapshot: context.isPreview ? (WidgetStore.load() ?? .placeholder) : WidgetStore.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SnapshotEntry>) -> Void) {
        let snapshot = WidgetStore.load()
        // The app reloads the widgets whenever something changes. Refresh at midnight too,
        // so "today" rolls over even if the app isn't opened.
        let midnight = Calendar.current.startOfDay(for: .now.addingTimeInterval(86_400))
        var dates = [Date.now, midnight]
        if let start = snapshot?.next?.date, start > .now { dates.insert(start, at: 1) }
        let entries = dates.map { SnapshotEntry(date: $0, snapshot: snapshot) }
        completion(Timeline(entries: entries, policy: .after(midnight)))
    }
}

extension WidgetSnapshot.Session {
    var statusLabel: String {
        switch status {
        case "inProgress": "In progress"
        case "completed": "Done"
        case "skipped": "Skipped"
        case "planned": "Draft"
        default: "Scheduled"
        }
    }
    var isToday: Bool { Calendar.current.isDateInToday(date) }
    var whenLabel: String {
        if status == "completed" { return "Done today" }
        if isToday { return "Today " + date.formatted(date: .omitted, time: .shortened) }
        if Calendar.current.isDateInTomorrow(date) { return "Tomorrow " + date.formatted(date: .omitted, time: .shortened) }
        return date.formatted(.dateTime.weekday(.abbreviated).hour().minute())
    }
}
