import SwiftUI

/// Kinds of equipment, matching the codes in the exercise library.
enum Equipment: String, CaseIterable, Codable, Identifiable {
    case barbell = "BB", dumbbell = "DB", cable = "CB", machine = "MC", ezBar = "EZ", bodyweight = "BW"
    var id: String { rawValue }
    var label: String {
        switch self {
        case .barbell: "Barbell and rack"
        case .dumbbell: "Dumbbells"
        case .cable: "Cable stations"
        case .machine: "Machines"
        case .ezBar: "EZ curl bar"
        case .bodyweight: "Pull-up bar, dip bars, bench"
        }
    }
    var symbol: String {
        switch self {
        case .barbell: "figure.strengthtraining.traditional"
        case .dumbbell: "dumbbell.fill"
        case .cable: "cable.connector"
        case .machine: "gearshape.2.fill"
        case .ezBar: "line.diagonal"
        case .bodyweight: "figure.core.training"
        }
    }
}

/// A place the athlete trains, with what it has.
struct GymProfile: Codable, Identifiable, Hashable {
    var id = UUID().uuidString
    var name: String
    var equipment: Set<Equipment>
    var notes = ""

    static let fullGym = GymProfile(name: "Full gym", equipment: Set(Equipment.allCases))
    static let home = GymProfile(name: "Home", equipment: [.dumbbell, .bodyweight], notes: "Adjustable dumbbells up to 25 kg")

    func allows(_ exercise: CatalogExercise) -> Bool {
        let codes = exercise.equipment.split(separator: "/").compactMap { Equipment(rawValue: String($0)) }
        return codes.isEmpty || codes.contains { $0 == .bodyweight || equipment.contains($0) }
    }

    var summary: String {
        equipment.isEmpty ? "bodyweight only" : Equipment.allCases.filter(equipment.contains).map(\.label).joined(separator: ", ")
    }
}

enum GymStore {
    private static let listKey = "gyms.list", activeKey = "gyms.active"

    static var gyms: [GymProfile] {
        get {
            UserDefaults.standard.data(forKey: listKey).flatMap { try? JSONDecoder().decode([GymProfile].self, from: $0) }
                ?? [GymProfile.fullGym]
        }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: listKey) }
    }

    static var activeID: String? {
        get { UserDefaults.standard.string(forKey: activeKey) }
        set { UserDefaults.standard.set(newValue, forKey: activeKey) }
    }

    static var active: GymProfile {
        let all = gyms
        return all.first { $0.id == activeID } ?? all.first ?? .fullGym
    }
}

extension ExerciseCatalog {
    /// The library the planner may pick from at this gym.
    static func promptList(for gym: GymProfile) -> String {
        all.filter(gym.allows).map { e in
            let p = e.primary.map(\.rawValue).joined(separator: ",")
            let s = e.secondary.map(\.rawValue).joined(separator: ",")
            return "\(e.id) | \(e.name) | \(e.equipment) | P:\(p)\(s.isEmpty ? "" : " S:\(s)")"
        }.joined(separator: "\n")
    }
}

// MARK: - UI

struct GymProfilesView: View {
    @State private var gyms = GymStore.gyms
    @State private var activeID = GymStore.active.id
    @State private var editing: GymProfile?

    var body: some View {
        List {
            Section {
                ForEach(gyms) { gym in
                    HStack {
                        Button {
                            activeID = gym.id
                            GymStore.activeID = gym.id
                            Haptics.tap()
                        } label: {
                            Image(systemName: activeID == gym.id ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(activeID == gym.id ? Theme.accent : .secondary)
                        }
                        .buttonStyle(.borderless)
                        VStack(alignment: .leading) {
                            Text(gym.name).font(.headline)
                            Text(gym.summary).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Edit") { editing = gym }.buttonStyle(.borderless)
                    }
                }
                .onDelete { idx in
                    gyms.remove(atOffsets: idx)
                    if gyms.isEmpty { gyms = [.fullGym] }
                    save()
                }
                Button { editing = GymProfile(name: "", equipment: [.dumbbell, .bodyweight]) } label: {
                    Label("Add a gym", systemImage: "plus")
                }
                if !gyms.contains(where: { $0.name == GymProfile.home.name }) {
                    Button { gyms.append(GymProfile(name: "Home", equipment: GymProfile.home.equipment, notes: GymProfile.home.notes)); save() } label: {
                        Label("Add a home setup", systemImage: "house")
                    }
                }
            } footer: {
                Text("The ticked gym is where you train now. Koach only plans exercises it has. Switch when you travel or train at home.")
            }
        }
        .navigationTitle("Gyms and equipment")
        .sheet(item: $editing) { gym in
            GymEditor(gym: gym) { updated in
                if let i = gyms.firstIndex(where: { $0.id == updated.id }) { gyms[i] = updated } else { gyms.append(updated) }
                save()
            }
        }
    }

    private func save() { GymStore.gyms = gyms }
}

struct GymEditor: View {
    @State var gym: GymProfile
    var onSave: (GymProfile) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name, e.g. Gold's Gym or Hotel", text: $gym.name)
                Section("Equipment") {
                    ForEach(Equipment.allCases) { e in
                        Toggle(isOn: Binding(get: { gym.equipment.contains(e) },
                                             set: { if $0 { gym.equipment.insert(e) } else { gym.equipment.remove(e) } })) {
                            Label(e.label, systemImage: e.symbol)
                        }
                    }
                }
                Section("Notes for the coach") {
                    TextField("e.g. dumbbells only up to 30 kg, no leg press", text: $gym.notes, axis: .vertical).lineLimit(2...4)
                }
            }
            .navigationTitle(gym.name.isEmpty ? "New gym" : gym.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { onSave(gym); dismiss() }.disabled(gym.name.isEmpty)
                }
            }
        }
    }
}
