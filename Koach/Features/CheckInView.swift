import SwiftUI
import SwiftData
import PhotosUI

struct CheckInView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(AISettings.self) private var settings
    @State private var profile = ProfileStore.load()
    @State private var weight: Double?
    @State private var sleep = 7.0
    @State private var soreness = 2
    @State private var energy = 3
    @State private var notes = ""
    @State private var pickerItem: PhotosPickerItem?
    @State private var photo: Data?
    @State private var saving = false

    var body: some View {
        NavigationStack {
            Form {
                Section("How are you today?") {
                    HStack {
                        Text("Body weight (\(profile.unit.rawValue))")
                        TextField("optional", value: $weight, format: .number)
                            .keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                    }
                    Stepper("Sleep: \(sleep.clean) h", value: $sleep, in: 3...12, step: 0.5)
                    scale("Soreness", value: $soreness, symbols: ["1.circle", "2.circle", "3.circle", "4.circle", "5.circle"])
                    scale("Energy", value: $energy, symbols: ["1.circle", "2.circle", "3.circle", "4.circle", "5.circle"])
                    TextField("Notes: tight hip, stressed at work, great pump yesterday…", text: $notes, axis: .vertical)
                        .lineLimit(2...5)
                }
                Section("Physique photo (optional, stays on your phone)") {
                    PhotosPicker(selection: $pickerItem, matching: .images) {
                        Label(photo == nil ? "Add photo" : "Change photo", systemImage: "camera")
                    }
                    if let photo, let img = UIImage(data: photo) {
                        Image(uiImage: img).resizable().scaledToFit().frame(maxHeight: 220).clipShape(.rect(cornerRadius: 12))
                    }
                    Text("The photo is sent to your AI provider only when the coach analyses this check-in.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .aiConsentGate()
            .navigationTitle("Check-in")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(saving ? "Saving…" : "Save") { Task { await save() } }.disabled(saving)
                }
            }
            .onChange(of: pickerItem) { _, item in
                Task {
                    if let data = try? await item?.loadTransferable(type: Data.self) { photo = ImageTools.jpeg(data) }
                }
            }
        }
    }

    private func scale(_ title: String, value: Binding<Int>, symbols: [String]) -> some View {
        HStack {
            Text(title)
            Spacer()
            ForEach(1...5, id: \.self) { i in
                Image(systemName: symbols[i - 1] + (value.wrappedValue == i ? ".fill" : ""))
                    .foregroundStyle(value.wrappedValue == i ? Theme.accent : .secondary)
                    .onTapGesture { value.wrappedValue = i; Haptics.tap() }
            }
        }
    }

    private func save() async {
        saving = true
        let c = BodyCheckIn(bodyweight: weight, sleepHours: sleep, soreness: soreness, energy: energy, notes: notes, photo: photo)
        context.insert(c)
        if let weight {
            profile.bodyweight = weight
            ProfileStore.save(profile)
        }
        if settings.isConfigured {
            c.aiFeedback = try? await CoachService(settings: settings).checkInFeedback(c)
        }
        saving = false
        dismiss()
    }
}

enum ImageTools {
    /// Downscales to 1024 px on the long side and re-encodes as JPEG to keep storage and API costs small.
    static func jpeg(_ data: Data, maxSide: CGFloat = 1024) -> Data? {
        guard let img = UIImage(data: data) else { return nil }
        let scale = min(1, maxSide / max(img.size.width, img.size.height))
        let size = CGSize(width: img.size.width * scale, height: img.size.height * scale)
        let resized = UIGraphicsImageRenderer(size: size).image { _ in img.draw(in: CGRect(origin: .zero, size: size)) }
        return resized.jpegData(compressionQuality: 0.75)
    }
}
