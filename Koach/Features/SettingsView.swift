import SwiftUI

struct SettingsView: View {
    @Environment(AISettings.self) private var settings
    @Environment(\.dismiss) private var dismiss
    @State private var models: [String] = []
    @State private var status: String?
    @State private var testing = false
    @Environment(\.modelContext) private var context
    @AppStorage(DemoData.flagKey) private var demoLoaded = false

    var body: some View {
        @Bindable var settings = settings
        NavigationStack {
            Form {
                Section {
                    Picker("Provider", selection: $settings.provider) {
                        ForEach(ProviderKind.allCases) { Text($0.label).tag($0) }
                    }
                    .onChange(of: settings.provider) { _, p in
                        settings.baseURL = p.defaultBaseURL
                        settings.model = ""
                        models = []
                    }
                    SecureField("API key", text: $settings.apiKey)
                        .textContentType(.password)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                    TextField("Base URL", text: $settings.baseURL)
                        .keyboardType(.URL)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                    if models.isEmpty {
                        TextField("Model ID", text: $settings.model)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                    } else {
                        Picker("Model", selection: $settings.model) {
                            ForEach(models, id: \.self) { Text($0).tag($0) }
                        }
                    }
                    Button { Task { await loadModels() } } label: {
                        Label(testing ? "Connecting…" : "Connect and load models", systemImage: "bolt.horizontal.circle")
                    }
                    .disabled(settings.apiKey.isEmpty || testing)
                    if let status { Text(status).font(.callout).foregroundStyle(.secondary) }
                } header: {
                    Text("AI coach")
                } footer: {
                    Text("Your key is stored in the iOS Keychain on this phone and is sent only to the provider above. Pick a vision-capable model so photo check-ins and food photos work.")
                }

                Section("Coach style") {
                    TextField("Persona", text: $settings.coachPersona, axis: .vertical).lineLimit(2...5)
                    VStack(alignment: .leading) {
                        Text("Creativity: \(settings.temperature, specifier: "%.1f")")
                        Slider(value: $settings.temperature, in: 0...1.2, step: 0.1)
                    }
                }

                HealthSetupSection()

                Section {
                    Button { DemoData.load(into: context); demoLoaded = true } label: {
                        Label(demoLoaded ? "Sample week loaded" : "Load a sample week", systemImage: "wand.and.stars")
                    }
                    .disabled(demoLoaded)
                } header: {
                    Text("Try Koach")
                } footer: {
                    Text("Adds five finished sample workouts, a few meals and a check-in so you can explore progress, muscles and discipline before you train. Without an AI key, Koach plans from built-in templates.")
                }

                Section {
                    NavigationLink { PrivacyView() } label: { Label("Privacy and disclaimer", systemImage: "hand.raised.fill") }
                    NavigationLink {
                        Form { KeySetupView() }.navigationTitle("Key setup guide")
                    } label: { Label("How to get an API key", systemImage: "questionmark.circle") }
                    Text("Your profile, body checks and reminders live in the Me tab.")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }

    private func loadModels() async {
        testing = true
        defer { testing = false }
        do {
            let list = try await settings.makeProvider().listModels()
            models = list
            if !list.contains(settings.model) {
                settings.model = Self.suggest(from: list, provider: settings.provider) ?? list.first ?? ""
            }
            status = "Connected. \(list.count) models available."
        } catch {
            status = error.localizedDescription
        }
    }

    /// Picks a sensible default chat model from whatever the provider lists today.
    static func suggest(from list: [String], provider: ProviderKind) -> String? {
        let skip = ["embed", "tts", "whisper", "audio", "image", "dall", "moderation", "realtime", "transcribe", "search", "codex"]
        let usable = list.filter { id in !skip.contains { id.localizedCaseInsensitiveContains($0) } }
        let prefs: [String] = switch provider {
        case .openAI: ["gpt"]
        case .anthropic: ["sonnet", "opus", "claude"]
        case .openAICompatible: ["gemini", "flash", "pro"]
        }
        for p in prefs {
            if let hit = usable.sorted(by: >).first(where: { $0.localizedCaseInsensitiveContains(p) }) { return hit }
        }
        return usable.first
    }
}

