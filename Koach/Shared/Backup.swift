import SwiftUI
import SwiftData
import CryptoKit
import CommonCrypto
import UniformTypeIdentifiers

/// Everything Koach stores, as plain values, so it can be written to one encrypted file.
/// The AI key is not included: it stays in this phone's Keychain.
struct BackupArchive: Codable {
    struct SetDTO: Codable {
        var index: Int, weight: Double, reps: Int, rir: Int?, toFailure: Bool, isWarmup: Bool, done: Bool
        var completedAt: Date?, plannedWeight: Double?, plannedReps: Int?, restSeconds: Int?
    }
    struct ExerciseDTO: Codable {
        var order: Int, name: String, catalogID: String?, muscle: String, supersetGroup: String?, tempo: String
        var targetReps: String, targetWeight: Double, restSeconds: Int, technique: String, cues: String, safety: String
        var sets: [SetDTO]
    }
    struct SessionDTO: Codable {
        var date: Date, title: String, focus: String, statusRaw: String, coachNote: String, warmup: String
        var skipReason: String?, startedAt: Date?, finishedAt: Date?, summary: String?
        var stretchesData: Data?, carryForwardData: Data?, chatData: Data?, musclesWorkedData: Data?
        var avgHeartRate: Double?, maxHeartRate: Double?, activeCalories: Double?, savedToHealth: Bool
        var createdAt: Date?, alarmAccepted: Bool, snoozeCount: Int, postponeCount: Int
        var exercises: [ExerciseDTO]
    }
    struct CheckInDTO: Codable {
        var date: Date, bodyweight: Double?, sleepHours: Double, soreness: Int, energy: Int, notes: String
        var photo: Data?, aiFeedback: String?
    }
    struct FoodDTO: Codable {
        var date: Date, name: String, mealRaw: String, calories: Double, protein: Double, carbs: Double, fat: Double
        var fiber: Double?, photo: Data?, aiNote: String?
    }
    struct MeasurementDTO: Codable {
        var date: Date, bodyweight: Double?, bodyFatPercent: Double?, waistCm: Double?, chestCm: Double?, armCm: Double?
        var thighCm: Double?, hipsCm: Double?, neckCm: Double?, restingHR: Int?, notes: String
        var frontPhoto: Data?, sidePhoto: Data?, backPhoto: Data?, aiAssessment: String?, suggestedLaggingData: Data?
    }
    struct FriendDTO: Codable { var friendID: String, name: String, cardData: Data, addedAt: Date, updatedAt: Date }
    struct WaterDTO: Codable { var date: Date, milliliters: Double }
    struct InjuryDTO: Codable {
        var areaRaw: String, side: String, note: String, severity: Int, startDate: Date, clearedDate: Date?
    }

    var version = 1
    var createdAt = Date.now
    var profile: Data?
    var settings: [String: Data] = [:]
    var sessions: [SessionDTO] = []
    var checkIns: [CheckInDTO] = []
    var food: [FoodDTO] = []
    var measurements: [MeasurementDTO] = []
    var friends: [FriendDTO] = []
    var water: [WaterDTO] = []
    var injuries: [InjuryDTO] = []

    /// UserDefaults entries worth carrying to a new phone (everything else is rebuilt).
    static let settingKeys = ["userProfile", "gyms.list", "gyms.active", "discipline.start", "badges.seen",
                              "peers.myID", "ai.provider", "ai.baseURL", "ai.model", "ai.persona"]

    var counts: String {
        "\(sessions.count) workouts, \(food.count) meals, \(checkIns.count) check-ins, \(measurements.count) measurements, \(friends.count) friends"
    }
}

enum BackupError: LocalizedError {
    case wrongPassword, notABackup, tooNew
    var errorDescription: String? {
        switch self {
        case .wrongPassword: "Wrong password, or the file is damaged."
        case .notABackup: "This isn't a Koach backup file."
        case .tooNew: "This backup is from a newer version of Koach. Update the app first."
        }
    }
}

@MainActor
enum BackupService {
    private static let magic = Data("KOACHBK1".utf8)
    private static let rounds: UInt32 = 210_000

    // MARK: Export

    static func archive(_ context: ModelContext) throws -> BackupArchive {
        var a = BackupArchive()
        let d = UserDefaults.standard
        for key in BackupArchive.settingKeys {
            if let value = d.object(forKey: key),
               let data = try? PropertyListSerialization.data(fromPropertyList: value, format: .binary, options: 0) {
                a.settings[key] = data
            }
        }
        a.sessions = try context.fetch(FetchDescriptor<WorkoutSession>()).map { s in
            BackupArchive.SessionDTO(
                date: s.date, title: s.title, focus: s.focus, statusRaw: s.statusRaw, coachNote: s.coachNote, warmup: s.warmup,
                skipReason: s.skipReason, startedAt: s.startedAt, finishedAt: s.finishedAt, summary: s.summary,
                stretchesData: s.stretchesData, carryForwardData: s.carryForwardData, chatData: s.chatData,
                musclesWorkedData: s.musclesWorkedData, avgHeartRate: s.avgHeartRate, maxHeartRate: s.maxHeartRate,
                activeCalories: s.activeCalories, savedToHealth: s.savedToHealth, createdAt: s.createdAt,
                alarmAccepted: s.alarmAccepted, snoozeCount: s.snoozeCount, postponeCount: s.postponeCount,
                exercises: s.orderedExercises.map { e in
                    BackupArchive.ExerciseDTO(
                        order: e.order, name: e.name, catalogID: e.catalogID, muscle: e.muscle, supersetGroup: e.supersetGroup,
                        tempo: e.tempo, targetReps: e.targetReps, targetWeight: e.targetWeight, restSeconds: e.restSeconds,
                        technique: e.technique, cues: e.cues, safety: e.safety,
                        sets: e.orderedSets.map { t in
                            BackupArchive.SetDTO(index: t.index, weight: t.weight, reps: t.reps, rir: t.rir, toFailure: t.toFailure,
                                                 isWarmup: t.isWarmup, done: t.done, completedAt: t.completedAt,
                                                 plannedWeight: t.plannedWeight, plannedReps: t.plannedReps, restSeconds: t.restSeconds)
                        })
                })
        }
        a.checkIns = try context.fetch(FetchDescriptor<BodyCheckIn>()).map {
            BackupArchive.CheckInDTO(date: $0.date, bodyweight: $0.bodyweight, sleepHours: $0.sleepHours, soreness: $0.soreness,
                                     energy: $0.energy, notes: $0.notes, photo: $0.photo, aiFeedback: $0.aiFeedback)
        }
        a.food = try context.fetch(FetchDescriptor<FoodEntry>()).map {
            BackupArchive.FoodDTO(date: $0.date, name: $0.name, mealRaw: $0.mealRaw, calories: $0.calories, protein: $0.protein,
                                  carbs: $0.carbs, fat: $0.fat, fiber: $0.fiber, photo: $0.photo, aiNote: $0.aiNote)
        }
        a.measurements = try context.fetch(FetchDescriptor<BodyMeasurement>()).map {
            BackupArchive.MeasurementDTO(date: $0.date, bodyweight: $0.bodyweight, bodyFatPercent: $0.bodyFatPercent,
                                         waistCm: $0.waistCm, chestCm: $0.chestCm, armCm: $0.armCm, thighCm: $0.thighCm,
                                         hipsCm: $0.hipsCm, neckCm: $0.neckCm, restingHR: $0.restingHR, notes: $0.notes,
                                         frontPhoto: $0.frontPhoto, sidePhoto: $0.sidePhoto, backPhoto: $0.backPhoto,
                                         aiAssessment: $0.aiAssessment, suggestedLaggingData: $0.suggestedLaggingData)
        }
        a.friends = try context.fetch(FetchDescriptor<Friend>()).map {
            BackupArchive.FriendDTO(friendID: $0.friendID, name: $0.name, cardData: $0.cardData, addedAt: $0.addedAt, updatedAt: $0.updatedAt)
        }
        a.water = try context.fetch(FetchDescriptor<WaterEntry>()).map { BackupArchive.WaterDTO(date: $0.date, milliliters: $0.milliliters) }
        a.injuries = try context.fetch(FetchDescriptor<InjuryEntry>()).map {
            BackupArchive.InjuryDTO(areaRaw: $0.areaRaw, side: $0.side, note: $0.note, severity: $0.severity,
                                    startDate: $0.startDate, clearedDate: $0.clearedDate)
        }
        return a
    }

    /// Writes an encrypted backup to a temporary file and returns its URL.
    static func export(_ context: ModelContext, password: String) throws -> URL {
        let plain = try JSONEncoder().encode(try archive(context))
        let salt = Data((0..<16).map { _ in UInt8.random(in: 0...255) })
        let key = try deriveKey(password, salt: salt)
        let sealed = try AES.GCM.seal(plain, using: key)
        guard let combined = sealed.combined else { throw BackupError.notABackup }
        let name = "Koach backup \(Date.now.formatted(.iso8601.year().month().day())).koachbackup"
        let url = FileManager.default.temporaryDirectory.appending(path: name)
        try (magic + salt + combined).write(to: url, options: .completeFileProtection)
        return url
    }

    // MARK: Import

    static func read(_ url: URL, password: String) throws -> BackupArchive {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let data = try Data(contentsOf: url)
        guard data.count > magic.count + 16 + 28, data.prefix(magic.count) == magic else { throw BackupError.notABackup }
        let salt = data.dropFirst(magic.count).prefix(16)
        let body = data.dropFirst(magic.count + 16)
        let key = try deriveKey(password, salt: Data(salt))
        guard let box = try? AES.GCM.SealedBox(combined: Data(body)),
              let plain = try? AES.GCM.open(box, using: key) else { throw BackupError.wrongPassword }
        let archive = try JSONDecoder().decode(BackupArchive.self, from: plain)
        guard archive.version <= 1 else { throw BackupError.tooNew }
        return archive
    }

    /// Replaces everything on this phone with the backup.
    static func restore(_ a: BackupArchive, into context: ModelContext) throws {
        try context.delete(model: SetEntry.self)
        try context.delete(model: ExerciseEntry.self)
        try context.delete(model: WorkoutSession.self)
        try context.delete(model: BodyCheckIn.self)
        try context.delete(model: FoodEntry.self)
        try context.delete(model: BodyMeasurement.self)
        try context.delete(model: Friend.self)
        try context.delete(model: WaterEntry.self)
        try context.delete(model: InjuryEntry.self)

        for (key, data) in a.settings {
            if let value = try? PropertyListSerialization.propertyList(from: data, format: nil) {
                UserDefaults.standard.set(value, forKey: key)
            }
        }
        for s in a.sessions {
            let session = WorkoutSession(date: s.date, title: s.title, focus: s.focus, coachNote: s.coachNote, warmup: s.warmup)
            session.statusRaw = s.statusRaw
            session.skipReason = s.skipReason
            session.startedAt = s.startedAt
            session.finishedAt = s.finishedAt
            session.summary = s.summary
            session.stretchesData = s.stretchesData
            session.carryForwardData = s.carryForwardData
            session.chatData = s.chatData
            session.musclesWorkedData = s.musclesWorkedData
            session.avgHeartRate = s.avgHeartRate
            session.maxHeartRate = s.maxHeartRate
            session.activeCalories = s.activeCalories
            session.savedToHealth = s.savedToHealth
            session.createdAt = s.createdAt
            session.alarmAccepted = s.alarmAccepted
            session.snoozeCount = s.snoozeCount
            session.postponeCount = s.postponeCount
            context.insert(session)
            for e in s.exercises {
                let entry = ExerciseEntry(order: e.order, name: e.name, muscle: e.muscle, supersetGroup: e.supersetGroup,
                                          tempo: e.tempo, targetReps: e.targetReps, targetWeight: e.targetWeight,
                                          restSeconds: e.restSeconds, technique: e.technique, cues: e.cues, safety: e.safety)
                entry.catalogID = e.catalogID
                entry.session = session
                context.insert(entry)
                for t in e.sets {
                    let set = SetEntry(index: t.index, weight: t.weight, reps: t.reps, toFailure: t.toFailure, isWarmup: t.isWarmup)
                    set.rir = t.rir
                    set.done = t.done
                    set.completedAt = t.completedAt
                    set.plannedWeight = t.plannedWeight
                    set.plannedReps = t.plannedReps
                    set.restSeconds = t.restSeconds
                    set.exercise = entry
                    context.insert(set)
                }
            }
        }
        for c in a.checkIns {
            let x = BodyCheckIn(date: c.date, bodyweight: c.bodyweight, sleepHours: c.sleepHours, soreness: c.soreness,
                                energy: c.energy, notes: c.notes, photo: c.photo)
            x.aiFeedback = c.aiFeedback
            context.insert(x)
        }
        for f in a.food {
            let x = FoodEntry(date: f.date, name: f.name, meal: MealType(rawValue: f.mealRaw) ?? .snack, calories: f.calories,
                              protein: f.protein, carbs: f.carbs, fat: f.fat, photo: f.photo, aiNote: f.aiNote)
            x.fiber = f.fiber
            context.insert(x)
        }
        for m in a.measurements {
            let x = BodyMeasurement(date: m.date, notes: m.notes)
            x.bodyweight = m.bodyweight; x.bodyFatPercent = m.bodyFatPercent; x.waistCm = m.waistCm; x.chestCm = m.chestCm
            x.armCm = m.armCm; x.thighCm = m.thighCm; x.hipsCm = m.hipsCm; x.neckCm = m.neckCm; x.restingHR = m.restingHR
            x.frontPhoto = m.frontPhoto; x.sidePhoto = m.sidePhoto; x.backPhoto = m.backPhoto
            x.aiAssessment = m.aiAssessment; x.suggestedLaggingData = m.suggestedLaggingData
            context.insert(x)
        }
        for f in a.friends {
            guard let card = try? FriendCard.decode(f.cardData) else { continue }
            let x = Friend(card: card, data: f.cardData)
            x.addedAt = f.addedAt
            x.updatedAt = f.updatedAt
            context.insert(x)
        }
        for w in a.water { context.insert(WaterEntry(date: w.date, milliliters: w.milliliters)) }
        for i in a.injuries {
            let x = InjuryEntry(area: InjuryArea(rawValue: i.areaRaw) ?? .other, side: i.side, note: i.note,
                                severity: i.severity, startDate: i.startDate)
            x.clearedDate = i.clearedDate
            context.insert(x)
        }
        try context.save()
    }

    // MARK: Key

    private static func deriveKey(_ password: String, salt: Data) throws -> SymmetricKey {
        var derived = [UInt8](repeating: 0, count: 32)
        let pw = Array(password.utf8)
        let status = salt.withUnsafeBytes { saltPtr in
            CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2),
                                 password, pw.count,
                                 saltPtr.bindMemory(to: UInt8.self).baseAddress, salt.count,
                                 CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), rounds,
                                 &derived, derived.count)
        }
        guard status == kCCSuccess else { throw BackupError.notABackup }
        return SymmetricKey(data: derived)
    }
}

// MARK: - UI

struct BackupView: View {
    @Environment(\.modelContext) private var context
    @State private var password = ""
    @State private var confirm = ""
    @State private var exportURL: URL?
    @State private var importing = false
    @State private var importURL: URL?
    @State private var importPassword = ""
    @State private var pending: BackupArchive?
    @State private var message: String?
    @State private var working = false

    var body: some View {
        Form {
            Section {
                SecureField("Backup password (8+ characters)", text: $password)
                SecureField("Repeat password", text: $confirm)
                Button {
                    working = true
                    defer { working = false }
                    do {
                        exportURL = try BackupService.export(context, password: password)
                        message = nil
                    } catch { message = error.localizedDescription }
                } label: { Label(working ? "Encrypting…" : "Create backup", systemImage: "lock.doc") }
                .disabled(password.count < 8 || password != confirm || working)
                if let exportURL {
                    ShareLink(item: exportURL) { Label("Save or AirDrop the backup", systemImage: "square.and.arrow.up") }
                }
            } header: {
                Text("Export")
            } footer: {
                Text("Includes workouts, meals, check-ins, measurements and photos, friends, injuries, gyms and your profile, encrypted with AES-256 using your password. Save it to Files or iCloud Drive, or AirDrop it to your new phone. Your AI key is not included. Koach can't recover a forgotten password.")
            }
            Section {
                Button { importing = true } label: { Label("Choose a backup file", systemImage: "folder") }
                if importURL != nil {
                    SecureField("Backup password", text: $importPassword)
                    Button("Unlock") {
                        guard let importURL else { return }
                        do {
                            pending = try BackupService.read(importURL, password: importPassword)
                            message = nil
                        } catch { message = error.localizedDescription }
                    }
                    .disabled(importPassword.isEmpty)
                }
            } header: {
                Text("Restore")
            } footer: {
                Text("Restoring replaces everything on this phone with the backup.")
            }
            if let message { Text(message).foregroundStyle(.orange) }
        }
        .navigationTitle("Encrypted backup")
        .fileImporter(isPresented: $importing, allowedContentTypes: [.data]) { result in
            if case let .success(url) = result { importURL = url }
        }
        .alert("Replace this phone's data?", isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } })) {
            Button("Restore", role: .destructive) {
                guard let a = pending else { return }
                do {
                    try BackupService.restore(a, into: context)
                    message = "Restored \(a.counts)."
                    Haptics.success()
                } catch { message = error.localizedDescription }
                pending = nil
            }
            Button("Cancel", role: .cancel) { pending = nil }
        } message: {
            Text("Backup from \(pending?.createdAt.formatted(date: .abbreviated, time: .shortened) ?? ""): \(pending?.counts ?? "").")
        }
    }
}
