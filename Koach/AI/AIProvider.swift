import Foundation
import Observation

// MARK: - Provider-agnostic interface

struct AIMessage {
    enum Role: String { case user, assistant }
    var role: Role
    var text: String
    var imagesJPEG: [Data] = []
}

protocol AIProvider {
    /// Returns the model's text reply. When `json` is true the model is asked for a single JSON object.
    func complete(system: String, messages: [AIMessage], json: Bool) async throws -> String
    func listModels() async throws -> [String]
}

enum AIError: LocalizedError {
    case missingKey
    case consentNeeded
    case badResponse(Int, String)
    case emptyReply
    case decoding(String)

    var errorDescription: String? {
        switch self {
        case .missingKey: "Add your AI API key in Settings to use the coach."
        case .consentNeeded: "Allow Koach to send this request to your AI provider, then try again."
        case let .badResponse(code, body): "The AI service returned \(code): \(body.prefix(300))"
        case .emptyReply: "The AI service sent an empty reply. Try again."
        case let .decoding(detail): "Couldn't read the coach's answer: \(detail)"
        }
    }
}

// MARK: - Settings

enum ProviderKind: String, CaseIterable, Identifiable, Codable {
    case openAI, anthropic, openAICompatible
    var id: String { rawValue }
    var label: String {
        switch self {
        case .openAI: "OpenAI"
        case .anthropic: "Anthropic (Claude)"
        case .openAICompatible: "OpenAI-compatible (Gemini, OpenRouter, Ollama…)"
        }
    }
    var defaultBaseURL: String {
        switch self {
        case .openAI: "https://api.openai.com/v1"
        case .anthropic: "https://api.anthropic.com/v1"
        case .openAICompatible: "https://generativelanguage.googleapis.com/v1beta/openai"
        }
    }
}

@Observable
@MainActor
final class AISettings {
    var provider: ProviderKind { didSet { save() } }
    var baseURL: String { didSet { save() } }
    var model: String { didSet { save() } }
    var temperature: Double { didSet { save() } }
    var coachPersona: String { didSet { save() } }
    /// Use Apple's on-device model when there is no key, or when the network is down.
    var onDeviceFallback: Bool { didSet { save() } }
    /// Raised when a request needs the user's consent first; RootView shows the consent sheet.
    var consentPrompt = false
    var apiKey: String {
        didSet { Keychain.set(apiKey, for: Self.keychainAccount) }
    }

    private static let keychainAccount = "ai-api-key"
    private let defaults = UserDefaults.standard

    init() {
        let defaults = UserDefaults.standard
        provider = ProviderKind(rawValue: defaults.string(forKey: "ai.provider") ?? "") ?? .openAI
        baseURL = defaults.string(forKey: "ai.baseURL") ?? ProviderKind.openAI.defaultBaseURL
        model = defaults.string(forKey: "ai.model") ?? ""
        temperature = defaults.object(forKey: "ai.temperature") as? Double ?? 0.6
        coachPersona = defaults.string(forKey: "ai.persona") ??
            "Direct, warm, evidence-based strength coach. Short sentences. Pushes hard but never at the cost of form or joints."
        onDeviceFallback = defaults.object(forKey: "ai.onDevice") as? Bool ?? true
        apiKey = Keychain.get(Self.keychainAccount) ?? ""
    }

    var hasKey: Bool { !apiKey.isEmpty && !model.isEmpty }
    var usesOnDeviceOnly: Bool { !hasKey && onDeviceFallback && OnDeviceProvider.isAvailable }
    var isConfigured: Bool { hasKey || usesOnDeviceOnly }

    func makeProvider() throws -> AIProvider {
        if apiKey.isEmpty {
            if usesOnDeviceOnly { return OnDeviceProvider() }
            throw AIError.missingKey
        }
        let online = try makeOnlineProvider()
        return onDeviceFallback && OnDeviceProvider.isAvailable ? FallbackProvider(primary: online, fallback: OnDeviceProvider()) : online
    }

    private func makeOnlineProvider() throws -> AIProvider {
        let url = URL(string: baseURL.trimmingCharacters(in: .whitespaces)) ?? URL(string: provider.defaultBaseURL)!
        switch provider {
        case .anthropic:
            return AnthropicProvider(baseURL: url, apiKey: apiKey, model: model, temperature: temperature)
        case .openAI, .openAICompatible:
            return OpenAICompatibleProvider(baseURL: url, apiKey: apiKey, model: model, temperature: temperature)
        }
    }

    private func save() {
        defaults.set(provider.rawValue, forKey: "ai.provider")
        defaults.set(baseURL, forKey: "ai.baseURL")
        defaults.set(model, forKey: "ai.model")
        defaults.set(temperature, forKey: "ai.temperature")
        defaults.set(coachPersona, forKey: "ai.persona")
        defaults.set(onDeviceFallback, forKey: "ai.onDevice")
    }
}

// MARK: - OpenAI and compatible services (Chat Completions)

struct OpenAICompatibleProvider: AIProvider {
    let baseURL: URL
    let apiKey: String
    let model: String
    let temperature: Double

    func complete(system: String, messages: [AIMessage], json: Bool) async throws -> String {
        var payloadMessages: [[String: Any]] = [["role": "system", "content": system]]
        for m in messages {
            if m.imagesJPEG.isEmpty {
                payloadMessages.append(["role": m.role.rawValue, "content": m.text])
            } else {
                var parts: [[String: Any]] = [["type": "text", "text": m.text]]
                for img in m.imagesJPEG {
                    parts.append(["type": "image_url",
                                  "image_url": ["url": "data:image/jpeg;base64,\(img.base64EncodedString())"]])
                }
                payloadMessages.append(["role": m.role.rawValue, "content": parts])
            }
        }
        var body: [String: Any] = ["model": model, "messages": payloadMessages]
        // Some reasoning models reject a custom temperature; only send it when it differs from the default.
        if abs(temperature - 1) > 0.01 { body["temperature"] = temperature }
        if json { body["response_format"] = ["type": "json_object"] }

        var request = URLRequest(url: baseURL.appending(path: "chat/completions"))
        request.httpMethod = "POST"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        request.timeoutInterval = 90

        var (data, response) = try await URLSession.shared.data(for: request)
        var code = (response as? HTTPURLResponse)?.statusCode ?? 0
        if code == 400, body["temperature"] != nil,
           String(decoding: data, as: UTF8.self).contains("temperature") {
            body.removeValue(forKey: "temperature")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
            (data, response) = try await URLSession.shared.data(for: request)
            code = (response as? HTTPURLResponse)?.statusCode ?? 0
        }
        guard (200..<300).contains(code) else {
            throw AIError.badResponse(code, String(decoding: data, as: UTF8.self))
        }
        let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let choices = obj?["choices"] as? [[String: Any]]
        let message = choices?.first?["message"] as? [String: Any]
        guard let text = message?["content"] as? String, !text.isEmpty else { throw AIError.emptyReply }
        return text
    }

    func listModels() async throws -> [String] {
        var request = URLRequest(url: baseURL.appending(path: "models"))
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await URLSession.shared.data(for: request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else {
            throw AIError.badResponse(code, String(decoding: data, as: UTF8.self))
        }
        let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let items = obj?["data"] as? [[String: Any]] ?? []
        return items.compactMap { $0["id"] as? String }.map { $0.replacingOccurrences(of: "models/", with: "") }.sorted()
    }
}

// MARK: - Anthropic Messages API

struct AnthropicProvider: AIProvider {
    let baseURL: URL
    let apiKey: String
    let model: String
    let temperature: Double

    private func headers(_ request: inout URLRequest) {
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    }

    func complete(system: String, messages: [AIMessage], json: Bool) async throws -> String {
        let systemPrompt = json ? system + "\n\nReply with one valid JSON object only, no prose, no code fences." : system
        let payloadMessages: [[String: Any]] = messages.map { m in
            var content: [[String: Any]] = m.imagesJPEG.map { img in
                ["type": "image", "source": ["type": "base64", "media_type": "image/jpeg",
                                             "data": img.base64EncodedString()]]
            }
            content.append(["type": "text", "text": m.text])
            return ["role": m.role.rawValue, "content": content]
        }
        let body: [String: Any] = ["model": model, "max_tokens": 4096, "system": systemPrompt,
                                   "temperature": min(temperature, 1), "messages": payloadMessages]
        var request = URLRequest(url: baseURL.appending(path: "messages"))
        request.httpMethod = "POST"
        headers(&request)
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        request.timeoutInterval = 90
        let (data, response) = try await URLSession.shared.data(for: request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else {
            throw AIError.badResponse(code, String(decoding: data, as: UTF8.self))
        }
        let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let blocks = obj?["content"] as? [[String: Any]] ?? []
        let text = blocks.compactMap { $0["type"] as? String == "text" ? $0["text"] as? String : nil }.joined()
        guard !text.isEmpty else { throw AIError.emptyReply }
        return text
    }

    func listModels() async throws -> [String] {
        var request = URLRequest(url: baseURL.appending(path: "models"))
        headers(&request)
        let (data, response) = try await URLSession.shared.data(for: request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else {
            throw AIError.badResponse(code, String(decoding: data, as: UTF8.self))
        }
        let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        return (obj?["data"] as? [[String: Any]] ?? []).compactMap { $0["id"] as? String }
    }
}
