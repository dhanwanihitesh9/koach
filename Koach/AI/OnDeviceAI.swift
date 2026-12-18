import Foundation
import FoundationModels

/// Apple's on-device model (Apple Intelligence). Free and offline, but small and text-only,
/// so Koach uses it for short tasks when there is no key or no connection.
struct OnDeviceProvider: AIProvider {
    static var isAvailable: Bool {
        if case .available = SystemLanguageModel.default.availability { return true }
        return false
    }

    static var unavailableReason: String {
        switch SystemLanguageModel.default.availability {
        case .available: return ""
        case .unavailable(let reason):
            switch reason {
            case .deviceNotEligible: return "This iPhone doesn't support Apple Intelligence."
            case .appleIntelligenceNotEnabled: return "Turn on Apple Intelligence in the Settings app to use it."
            case .modelNotReady: return "Apple Intelligence is still downloading. Try again later."
            @unknown default: return "Apple Intelligence isn't available right now."
            }
        }
    }

    func complete(system: String, messages: [AIMessage], json: Bool) async throws -> String {
        guard messages.allSatisfy({ $0.imagesJPEG.isEmpty }) else { throw OnDeviceError.noImages }
        guard Self.isAvailable else { throw OnDeviceError.unavailable(Self.unavailableReason) }
        let instructions = json ? system + "\n\nReply with one valid JSON object only, no prose, no code fences." : system
        let session = LanguageModelSession(instructions: instructions)
        // Earlier turns are replayed as context in one prompt; the small model has a short window.
        let history = messages.dropLast().map { "\($0.role == .user ? "Athlete" : "Coach"): \($0.text)" }.joined(separator: "\n\n")
        let last = messages.last?.text ?? ""
        let prompt = history.isEmpty ? last : "Conversation so far:\n\(history)\n\nAthlete: \(last)"
        let response = try await session.respond(to: String(prompt.suffix(12_000)))
        let text = response.content
        guard !text.isEmpty else { throw AIError.emptyReply }
        return text
    }

    func listModels() async throws -> [String] { ["Apple on-device"] }
}

enum OnDeviceError: LocalizedError {
    case noImages
    case unavailable(String)

    var errorDescription: String? {
        switch self {
        case .noImages: "On-device AI can't read photos. Add an API key in Settings for photo features."
        case let .unavailable(reason): reason
        }
    }
}

/// Uses the online provider and falls back to the on-device model when the network fails.
struct FallbackProvider: AIProvider {
    let primary: AIProvider
    let fallback: AIProvider

    func complete(system: String, messages: [AIMessage], json: Bool) async throws -> String {
        do {
            return try await primary.complete(system: system, messages: messages, json: json)
        } catch let error as URLError {
            guard messages.allSatisfy({ $0.imagesJPEG.isEmpty }) else { throw error }
            return try await fallback.complete(system: system, messages: messages, json: json)
        }
    }

    func listModels() async throws -> [String] { try await primary.listModels() }
}
