//
//  ClaudeAPIAssistantModel.swift
//  Side Search
//
//  Created by Cizzuk on 2026/06/15.
//

import ClaudeForFoundationModels
import Foundation
import FoundationModels
import MergeCodablePackage

struct ClaudeAPIAssistantModel: AssistantModel, MergeCodable {
    private static let userDefaultsKey = "claudeAssistantSettings"

    // Model Settings
    var customInstructions: String = ""
    var modelType: ModelType = .default
    var effortLevel: EffortLevel = .default
    var maxWebSearchRequests: Int = 3
    var maxWebFetchRequests: Int = 3
    var allowCodeExecution: Bool = false

    static func load() -> Self {
        guard let rawData = UserDefaults.standard.data(forKey: Self.userDefaultsKey) else { return Self() }
        return decode(from: rawData)
    }

    func save() {
        if let data = encode() {
            UserDefaults.standard.set(data, forKey: Self.userDefaultsKey)
        }
    }

    func makeLM(apiKey: String) -> ClaudeLanguageModel {
        let model = self.modelType.claudeModel

        var effort: ClaudeModel.Effort? = nil
        if !model.capabilities.effortLevels.isEmpty {
            effort = self.effortLevel.claudeEffort
        }

        var tools: Set<ClaudeServerTool> = []
        if self.maxWebSearchRequests > 0 {
            tools.insert(.webSearch(maxUses: self.maxWebSearchRequests))
        }
        if self.maxWebFetchRequests > 0 {
            tools.insert(.webFetch(maxUses: self.maxWebFetchRequests))
        }
        if self.allowCodeExecution {
            tools.insert(.codeExecution)
        }

        return ClaudeLanguageModel(
            name: model,
            auth: .apiKey(apiKey),
            fixedEffort: effort,
            serverTools: tools,
        )
    }
}

extension ClaudeAPIAssistantModel {
    // API Key in Keychain
    private static let keychainKey = "claudeAPIKey"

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

    enum ModelType: String, CaseIterable, Identifiable, Codable {
        case opus5_6 = "claude-opus-5-6"
        case sonnet5_6 = "claude-sonnet-5-6"
        case haiku5_5 = "claude-haiku-5-5"
        case sonnet5_5 = "claude-sonnet-5-5"
        case opus5_5 = "claude-opus-5-5"
        case fable5_1 = "claude-fable-5-1"
        case fable5 = "claude-fable-5"
        case opus5 = "claude-opus-5"
        case sonnet5 = "claude-sonnet-5"
        case opus4_8 = "claude-opus-4-8"
        case opus4_7 = "claude-opus-4-7"
        case opus4_6 = "claude-opus-4-6"
        case sonnet4_6 = "claude-sonnet-4-6"
        case haiku4_5 = "claude-haiku-4-5"

        var id: String { self.rawValue }
        static var `default` = Self.opus5_6

        var claudeModel: ClaudeModel {
            switch self {
            case .opus5_6: return .opus5_6
            case .sonnet5_6: return .sonnet5_6
            case .haiku5_5: return .haiku5_5
            case .sonnet5_5: return .sonnet5_5
            case .opus5_5: return .opus5_5
            case .fable5_1: return .fable5_1
            case .fable5: return .fable5
            case .opus5: return .opus5
            case .sonnet5: return .sonnet5
            case .opus4_8: return .opus4_8
            case .opus4_7: return .opus4_7
            case .opus4_6: return .opus4_6
            case .sonnet4_6: return .sonnet4_6
            case .haiku4_5: return .haiku4_5
            }
        }
    }

    enum EffortLevel: String, CaseIterable, Identifiable, Codable {
        case low, medium, high, xhigh, max

        var id: String { self.rawValue }
        static var `default` = Self.medium

        var claudeEffort: ClaudeModel.Effort {
            switch self {
            case .low: return .low
            case .medium: return .medium
            case .high: return .high
            case .xhigh: return .xhigh
            case .max: return .max
            }
        }
    }
}
