import SwiftUI

/// App Store guideline 5.1.2(i): ask before personal data goes to a third-party AI provider.
/// Consent is per provider and per base URL, asked once, and can be withdrawn in Settings.
extension AISettings {
    private static let consentKey = "ai.consent"

    /// Where requests go right now, e.g. "OpenAI (api.openai.com)".
    var destination: String {
        let host = URL(string: baseURL)?.host() ?? baseURL
        return "\(provider.shortName) (\(host))"
    }

    private var consentToken: String { "\(provider.rawValue)|\(baseURL)" }

    var hasConsent: Bool { UserDefaults.standard.string(forKey: Self.consentKey) == consentToken }

    func grantConsent() {
        UserDefaults.standard.set(consentToken, forKey: Self.consentKey)
        consentPrompt = false
    }

    func revokeConsent() { UserDefaults.standard.removeObject(forKey: Self.consentKey) }

    /// Throws, and raises the consent sheet, when an online request has no consent yet.
    /// On-device requests never leave the phone and need none.
    func requireConsent() throws {
        guard !usesOnDeviceOnly, !apiKey.isEmpty, !hasConsent else { return }
        consentPrompt = true
        throw AIError.consentNeeded
    }
}

struct AIConsentView: View {
    @Environment(AISettings.self) private var settings
    @Environment(\.dismiss) private var dismiss

    private let items: [(String, String)] = [
        ("person.text.rectangle", "Your profile: age, height, weight, goals, training background, injuries and diet notes"),
        ("dumbbell", "Your training: recent sessions, sets, weights and muscle volume"),
        ("sun.max", "Daily check-ins, body measurements and the coach's notes"),
        ("heart.text.square", "A one-line Apple Health summary (sleep, HRV, resting heart rate, steps)"),
        ("fork.knife", "Meals you log and your nutrition targets"),
        ("camera", "Photos you choose to attach: meals, check-ins and progress photos"),
    ]

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("Koach has no servers. To plan workouts, review sessions and estimate meals, it sends the details below to **\(settings.destination)** using your own API key, only when you ask the coach for something.")
                        .font(.callout)
                }
                Section("What is sent") {
                    ForEach(items, id: \.1) { symbol, text in
                        Label(text, systemImage: symbol).font(.callout)
                    }
                }
                Section {
                    Text("\(settings.provider.shortName)'s own privacy policy and terms apply to these requests. Koach's developer never receives your data. You can withdraw this in Settings at any time; AI features then stop until you allow them again.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section {
                    Button {
                        settings.grantConsent()
                        Haptics.success()
                        dismiss()
                    } label: {
                        Text("Allow sending to \(settings.provider.shortName)").bold().frame(maxWidth: .infinity)
                    }
                    Button("Not now", role: .cancel) {
                        settings.consentPrompt = false
                        dismiss()
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .navigationTitle("Send to \(settings.provider.shortName)?")
            .navigationBarTitleDisplayMode(.inline)
        }
        .interactiveDismissDisabled()
    }
}

extension View {
    /// Shows the consent sheet from this view when an AI request asks for it.
    /// Attach it to sheets that start AI requests, since a sheet can't be shown from behind another.
    func aiConsentGate() -> some View { modifier(AIConsentGate()) }
}

private struct AIConsentGate: ViewModifier {
    @Environment(AISettings.self) private var settings
    func body(content: Content) -> some View {
        @Bindable var settings = settings
        content.sheet(isPresented: $settings.consentPrompt) { AIConsentView() }
    }
}
