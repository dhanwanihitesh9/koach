import SwiftUI

// MARK: - Guided AI key setup

/// Walks a new user through getting an API key from their provider, pasting it and testing it.
struct KeySetupView: View {
    @Environment(AISettings.self) private var settings
    @State private var status: String?
    @State private var testing = false
    @State private var connected = false

    var body: some View {
        @Bindable var settings = settings
        Section {
            Picker("Provider", selection: $settings.provider) {
                ForEach(ProviderKind.allCases) { Text($0.label).tag($0) }
            }
            .onChange(of: settings.provider) { _, p in
                settings.baseURL = p.defaultBaseURL
                settings.model = ""
                connected = false
            }
            step(1, "Open your provider's key page and sign in or create an account.")
            if let url = keyPage {
                Link(destination: url) { Label("Open \(settings.provider.shortName) API keys", systemImage: "safari") }
            }
            step(2, "Create a new secret key and copy it. Add a small prepaid balance; a month of coaching usually costs a few dollars.")
            step(3, "Paste it here and tap Test.")
            SecureField("Paste your API key", text: $settings.apiKey)
                .textContentType(.password)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
            Button { Task { await test() } } label: {
                Label(testing ? "Testing…" : connected ? "Connected" : "Test my key",
                      systemImage: connected ? "checkmark.seal.fill" : "bolt.horizontal.circle")
            }
            .disabled(settings.apiKey.isEmpty || testing)
            if let status { Text(status).font(.callout).foregroundStyle(connected ? .green : .orange) }
        } header: {
            Text("Connect your AI coach")
        } footer: {
            Text("Koach is free and has no servers. Your key is stored in the iOS Keychain on this iPhone and is sent only to \(settings.provider.shortName) when you ask the coach for something. You can skip this and use the built-in templates.")
        }
    }

    private var keyPage: URL? {
        switch settings.provider {
        case .openAI: URL(string: "https://platform.openai.com/api-keys")
        case .anthropic: URL(string: "https://console.anthropic.com/settings/keys")
        case .openAICompatible: URL(string: "https://aistudio.google.com/apikey")
        }
    }

    private func step(_ n: Int, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(n)").font(.caption.bold()).foregroundStyle(.white)
                .frame(width: 22, height: 22).background(Theme.accent, in: .circle)
            Text(text).font(.callout)
        }
    }

    private func test() async {
        testing = true
        defer { testing = false }
        do {
            let list = try await settings.makeProvider().listModels()
            if !list.contains(settings.model) {
                settings.model = SettingsView.suggest(from: list, provider: settings.provider) ?? list.first ?? ""
            }
            connected = !settings.model.isEmpty
            status = connected ? "Connected. Koach will use \(settings.model)." : "Connected, but no chat model was found."
        } catch {
            connected = false
            status = error.localizedDescription
        }
    }
}

extension ProviderKind {
    var shortName: String {
        switch self {
        case .openAI: "OpenAI"
        case .anthropic: "Anthropic"
        case .openAICompatible: "Google AI Studio"
        }
    }
}

// MARK: - Apple Health

struct HealthSetupSection: View {
    @State private var health = HealthService.shared
    @AppStorage("health.syncNutrition") private var syncNutrition = true

    var body: some View {
        Section {
            if health.enabled {
                Label("Connected", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                if let s = health.snapshot {
                    Text("Today: \(s.promptLine)").font(.caption).foregroundStyle(.secondary)
                }
                Toggle("Save meals and water to Health", isOn: $syncNutrition)
                Button("Review permissions") { Task { await health.requestAccess() } }
                Button("Stop using Apple Health", role: .destructive) { health.enabled = false }
            } else {
                Button { Task { await health.requestAccess() } } label: {
                    Label("Connect Apple Health", systemImage: "heart.text.square.fill")
                }
                .disabled(!health.isAvailable)
            }
            if let e = health.lastError { Text(e).font(.caption).foregroundStyle(.orange) }
        } header: {
            Text("Apple Health")
        } footer: {
            Text("Koach reads sleep, heart rate, HRV, resting heart rate, workouts and active energy to score your readiness, and saves your finished sessions as strength workouts, plus the meals and water you log. Any band that syncs to Apple Health works. Without a band, readiness comes from your morning check-in. To change access later: Settings app, Health, Data Access & Devices, Koach.")
        }
    }
}

// MARK: - Privacy and disclaimer

enum PrivacyText {
    static let policyURL = URL(string: "https://hiteshdhanwani.com/koach/privacy/")!
    static let supportURL = URL(string: "https://hiteshdhanwani.com/koach/support/")!
    static let disclaimer = "Koach gives general fitness and nutrition guidance, not medical advice. Check with a doctor before starting a new training or diet plan, especially with an injury or health condition. Stop any exercise that causes pain."

    struct Point: Hashable { var symbol: String; var title: String; var text: String }

    static let points: [Point] = [
        Point(symbol: "iphone", title: "Stays on your iPhone", text:
         "Your profile, workouts, food log, check-ins, photos, Apple Health data and friends' cards are stored only on this device. Koach has no account and no servers."),
        Point(symbol: "key.fill", title: "Your own AI key", text:
         "AI features use the provider you choose with your own key, kept in the iOS Keychain."),
        Point(symbol: "paperplane", title: "What goes to the AI", text:
         "Only when you ask the coach for something: the relevant profile details, recent training, check-ins and any photo you attach. Your provider's own privacy policy applies to that request."),
        Point(symbol: "heart.text.square", title: "Apple Health", text:
         "Read only with your permission, used on the phone to score readiness, and never sent anywhere except a one-line summary in planning requests. Never used for advertising."),
        Point(symbol: "person.2", title: "Friends", text:
         "Friend cards are swapped directly between nearby phones. You choose what your card includes."),
        Point(symbol: "trash", title: "Delete anytime", text:
         "Deleting the app deletes all of its data."),
    ]
}

struct PrivacyView: View {
    var body: some View {
        List {
            Section {
                ForEach(PrivacyText.points, id: \.self) { p in
                    Label {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(p.title).font(.headline)
                            Text(p.text).font(.callout).foregroundStyle(.secondary)
                        }
                    } icon: { Image(systemName: p.symbol).foregroundStyle(Theme.accent) }
                }
            }
            Section("Not medical advice") {
                Text(PrivacyText.disclaimer).font(.callout)
            }
            Section {
                Link(destination: PrivacyText.policyURL) { Label("Full privacy policy", systemImage: "doc.text") }
                Link(destination: PrivacyText.supportURL) { Label("Help and support", systemImage: "questionmark.bubble") }
            }
        }
        .navigationTitle("Privacy")
    }
}
