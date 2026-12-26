//
//  ChatCompletionsAssistantModel.swift
//  Side Search
//
//  Created by Cizzuk on 2026/12/26.
//

import Foundation
import MergeCodablePackage

struct ChatCompletionsAssistantModel: AssistantModel, MergeCodable {
    private static let userDefaultsKey = "chatCompletionsAssistantSettings"

    static var availableModels: [String] = []

    // Model Settings
    var endpoint: String = ""
    var model: String = ""
    var reasoningEffort: ReasoningEffort = .default
    var searXNGSearch: Bool = false
    var urlFetch: Bool = false

    static func load() -> Self {
        guard let rawData = UserDefaults.standard.data(forKey: Self.userDefaultsKey) else { return Self() }
        return decode(from: rawData)
    }

    func save() {
        if let data = encode() {
            UserDefaults.standard.set(data, forKey: Self.userDefaultsKey)
        }
    }
}

extension ChatCompletionsAssistantModel {
    // Bearer Token in Keychain
    private static let keychainKey = "chatCompletionsBearerToken"

    static func loadBearerToken() -> String {
        return KeychainSupport.load(key: keychainKey) ?? ""
    }

    static func saveBearerToken(_ token: String) {
        KeychainSupport.save(key: keychainKey, value: token)
    }

    static func deleteBearerToken() {
        KeychainSupport.delete(key: keychainKey)
    }

    static func existsBearerToken() -> Bool {
        return KeychainSupport.exists(key: keychainKey)
    }

    enum ReasoningEffort: String, CaseIterable, Identifiable, Codable {
        case unset, none, minimal, low, medium, high, xhigh, max

        var id: String { self.rawValue }
        static var `default` = Self.high
    }

    static func getModels() async {
        let settings = load()
        var endpoint = settings.endpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        while endpoint.hasSuffix("/") {
            endpoint.removeLast()
        }

        guard !endpoint.isEmpty,
            let url = URL(string: endpoint + "/models"),
            let scheme = url.scheme?.lowercased(),
            scheme == "http" || scheme == "https"
        else {
            availableModels = []
            return
        }

        var request = URLRequest(url: url)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        let bearerToken = loadBearerToken()
        if !bearerToken.isEmpty {
            request.setValue("Bearer \(bearerToken)", forHTTPHeaderField: "Authorization")
        }

        do {
            // Fetch models
            let (data, _) = try await URLSession.shared.data(for: request)
            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                let models = json["data"] as? [[String: Any]]
            else { return }

            // Create model list
            let modelNames = models.compactMap { $0["id"] as? String }

            await MainActor.run {
                availableModels = modelNames.sorted()
            }
        } catch {
            #if DEBUG
                print("Error fetching Chat Completions models: \(error)")
            #endif
            await MainActor.run {
                availableModels = []
            }
        }
    }
}
