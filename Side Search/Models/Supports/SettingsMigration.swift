//
//  SettingsMigration.swift
//  Side Search
//
//  Created by Cizzuk on 2026/03/31.
//

import Foundation

final class SettingsMigration {
    static func migrateClaudeAPI() {
        let claudeSettingsKey = "claudeAssistantSettings"
        let claudeAPIKeychainKey = "claudeAPIKey"

        guard let apiKey = KeychainSupport.load(key: claudeAPIKeychainKey),
            !apiKey.isEmpty
        else { return }

        defer {
            UserDefaults.standard.removeObject(forKey: claudeSettingsKey)
            KeychainSupport.delete(key: claudeAPIKeychainKey)
        }

        let existingSettings = ChatCompletionsAssistantModel.load()
        if !existingSettings.endpoint.isEmpty
            || !existingSettings.model.isEmpty
            || ChatCompletionsAssistantModel.existsBearerToken()
        {
            return
        }

        var migratedSettings = ChatCompletionsAssistantModel()
        migratedSettings.endpoint = "https://api.anthropic.com/v1"

        if let data = UserDefaults.standard.data(forKey: claudeSettingsKey),
            let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let modelID = json["modelType"] as? String,
            !modelID.isEmpty
        {
            migratedSettings.model = modelID
        } else {
            migratedSettings.model = "claude-opus-5-6"
        }

        migratedSettings.save()
        ChatCompletionsAssistantModel.saveBearerToken(apiKey)
    }

    static func migrateChatHistory() {
        let legacyUserDefaultsKey = "ChatHistory"

        // Check if legacy data exists
        guard UserDefaults.standard.data(forKey: legacyUserDefaultsKey) != nil else { return }

        guard let data = UserDefaults.standard.data(forKey: legacyUserDefaultsKey),
            let chats = try? JSONDecoder().decode([ChatHistorySupport.Chat].self, from: data)
        else { return }

        let legacyChats = chats.sorted { $0.date > $1.date }

        guard !legacyChats.isEmpty else {
            UserDefaults.standard.removeObject(forKey: legacyUserDefaultsKey)
            return
        }

        // Migrate legacy chats to SwiftData
        do {
            try legacyChats.forEach {
                try ChatHistorySupport.save($0)
            }
            UserDefaults.standard.removeObject(forKey: legacyUserDefaultsKey)
        } catch {}
    }

    static func migrateOpenURLsIn() -> UserSettings.URLOpeningOption? {
        var assistantModel = URLBasedAssistantModel.load()

        // < v2.9
        if let previousOpenIn = assistantModel.openIn {
            assistantModel.openIn = nil
            assistantModel.save()

            switch previousOpenIn {
            case .inAppBrowser:
                return .inAppBrowser
            case .defaultApp:
                return .defaultApp
            }
        }

        // < v2.0
        if let previousData = UserDefaults.standard.data(forKey: "defaultSearchEngine") {
            defer {
                UserDefaults.standard.removeObject(forKey: "defaultSearchEngine")
                UserDefaults.standard.removeObject(forKey: "openIn")
            }

            // Migrate URL
            guard let jsonDict = try? JSONSerialization.jsonObject(with: previousData) as? [String: Any]
            else { return nil }
            if let url = jsonDict["url"] as? String {
                assistantModel.url = url
            }

            assistantModel.save()

            // Migrate OpenIn
            guard let previousOpenIn = UserDefaults.standard.string(forKey: "openIn"),
                let option = UserSettings.URLOpeningOption(rawValue: previousOpenIn)
            else { return nil }

            return option
        }

        return nil
    }
}
