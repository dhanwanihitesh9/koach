import SwiftUI
import SwiftData

/// Joints and areas that commonly get niggles, and the muscles the planner should spare for each.
enum InjuryArea: String, CaseIterable, Codable, Identifiable {
    case shoulder, elbow, wrist, neck, upperBack, lowerBack, hip, knee, ankle, other
    var id: String { rawValue }
    var label: String {
        switch self {
        case .shoulder: "Shoulder"
        case .elbow: "Elbow"
        case .wrist: "Wrist"
        case .neck: "Neck"
        case .upperBack: "Upper back"
        case .lowerBack: "Lower back"
        case .hip: "Hip"
        case .knee: "Knee"
        case .ankle: "Ankle or foot"
        case .other: "Other"
        }
    }
    var spares: [Muscle] {
        switch self {
        case .shoulder: [.deltsFront, .deltsSide, .deltsRear, .rotatorCuff, .chestUpper]
        case .elbow: [.biceps, .brachialis, .tricepsLong, .tricepsLateralMedial]
        case .wrist: [.forearmFlexors, .forearmExtensors]
        case .neck: [.neck, .trapsUpper]
        case .upperBack: [.trapsMidLower, .rhomboids]
        case .lowerBack: [.erectors]
        case .hip: [.hipFlexors, .adductors, .gluteMedMin]
        case .knee: [.quads]
        case .ankle: [.calvesGastrocnemius, .calvesSoleus, .tibialis]
        case .other: []
        }
    }
}

@Model
final class InjuryEntry {
    var areaRaw: String
    var side: String          // "Left", "Right", "Both" or ""
    var note: String
    var severity: Int         // 1 niggle, 2 painful, 3 can't load it
    var startDate: Date
    var clearedDate: Date?

    init(area: InjuryArea, side: String = "", note: String = "", severity: Int = 1, startDate: Date = .now) {
        areaRaw = area.rawValue
        self.side = side
        self.note = note
        self.severity = severity
        self.startDate = startDate
    }

    var area: InjuryArea { InjuryArea(rawValue: areaRaw) ?? .other }
    var isActive: Bool { clearedDate == nil }
    var severityLabel: String { ["Niggle", "Painful", "Can't load it"][min(max(severity, 1), 3) - 1] }

    var promptLine: String {
        var text = "\(side.isEmpty ? "" : side + " ")\(area.label.lowercased()) (\(severityLabel.lowercased()), since \(startDate.formatted(date: .abbreviated, time: .omitted)))"
        if !note.isEmpty { text += ": \(note)" }
        switch severity {
        case 3: text += ". Do not load it at all."
        case 2: text += ". No exercise that loads it as a main mover; light pain-free work only."
        default: text += ". Train around it: lighter loads, pain-free range, stop if it hurts."
        }
        return text
    }
}

enum InjuryRules {
    /// Muscles that must not be primary movers in today's plan.
    static func blocked(_ injuries: [InjuryEntry]) -> Set<Muscle> {
        Set(injuries.filter { $0.isActive && $0.severity >= 2 }.flatMap(\.area.spares))
    }

    static func prompt(_ injuries: [InjuryEntry]) -> String {
        let active = injuries.filter(\.isActive)
        return active.isEmpty ? "none logged" : active.map(\.promptLine).joined(separator: "; ")
    }
}

// MARK: - UI

struct InjuryLogView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \InjuryEntry.startDate, order: .reverse) private var injuries: [InjuryEntry]
    @State private var adding = false

    var body: some View {
        List {
            Section {
                let active = injuries.filter(\.isActive)
                if active.isEmpty { Text("Nothing hurts. Keep it that way.").foregroundStyle(.secondary) }
                ForEach(active) { i in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("\(i.side.isEmpty ? "" : i.side + " ")\(i.area.label)").font(.headline)
                            Spacer()
                            Text(i.severityLabel).font(.caption.bold())
                                .padding(.horizontal, 8).padding(.vertical, 3)
                                .background((i.severity >= 2 ? Color.orange : Theme.accent2).opacity(0.18), in: .capsule)
                        }
                        if !i.note.isEmpty { Text(i.note).font(.callout).foregroundStyle(.secondary) }
                        Text("Since \(i.startDate.formatted(date: .abbreviated, time: .omitted))").font(.caption).foregroundStyle(.secondary)
                        Button("It's better, clear it") { withAnimation { i.clearedDate = .now }; Haptics.success() }
                            .font(.subheadline.bold()).buttonStyle(.borderless)
                    }
                }
                Button { adding = true } label: { Label("Log pain or an injury", systemImage: "bandage") }
            } header: {
                Text("Active")
            } footer: {
                Text("Koach plans around anything active until you clear it. Painful or worse blocks exercises that load that area. Sharp, worsening or lasting pain needs a doctor or physio, not an app.")
            }
            let cleared = injuries.filter { !$0.isActive }
            if !cleared.isEmpty {
                Section("Cleared") {
                    ForEach(cleared) { i in
                        HStack {
                            Text(i.area.label)
                            Spacer()
                            Text("\(i.startDate.formatted(.dateTime.day().month())) to \(i.clearedDate?.formatted(.dateTime.day().month()) ?? "")")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .onDelete { idx in for n in idx { context.delete(cleared[n]) } }
                }
            }
        }
        .navigationTitle("Injuries and pain")
        .sheet(isPresented: $adding) { AddInjuryView() }
    }
}

struct AddInjuryView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var area: InjuryArea = .shoulder
    @State private var side = ""
    @State private var severity = 1
    @State private var note = ""

    var body: some View {
        NavigationStack {
            Form {
                Picker("Where", selection: $area) { ForEach(InjuryArea.allCases) { Text($0.label).tag($0) } }
                Picker("Side", selection: $side) {
                    Text("—").tag("")
                    Text("Left").tag("Left")
                    Text("Right").tag("Right")
                    Text("Both").tag("Both")
                }
                .pickerStyle(.segmented)
                Picker("How bad", selection: $severity) {
                    Text("Niggle").tag(1)
                    Text("Painful").tag(2)
                    Text("Can't load it").tag(3)
                }
                .pickerStyle(.segmented)
                TextField("What happened, what hurts (e.g. pinch at the top of overhead press)", text: $note, axis: .vertical)
                    .lineLimit(2...5)
            }
            .navigationTitle("Log pain")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        context.insert(InjuryEntry(area: area, side: side, note: note, severity: severity))
                        Haptics.success()
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
