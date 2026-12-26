//
//  ChatCompletionAssistantModel.swift
//  Side Search
//
//  Created by Cizzuk on 2026/12/26.
//

import Foundation
import MergeCodablePackage

struct ChatCompletionAssistantModel: AssistantModel, MergeCodable {
    private static let userDefaultsKey = "chatCompletionAssistantSettings"

    // Model Settings
    var endpoint: String = ""
    var model: String = ""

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

extension ChatCompletionAssistantModel {
    // API Key in Keychain
    private static let keychainKey = "chatCompletionAPIKey"

    static func loadAPIKey() -> String {
        return KeychainSupport.load(key: keychainKey) ?? ""
    }

    static func saveAPIKey(key: String) {
        KeychainSupport.save(key: keychainKey, value: key)
    }

    static func deleteAPIKey() {
        KeychainSupport.delete(key: keychainKey)
    }

    static func existsAPIKey() -> Bool {
        return KeychainSupport.exists(key: keychainKey)
    }
}
