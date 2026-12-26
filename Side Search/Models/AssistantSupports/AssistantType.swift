//
//  AssistantType.swift
//  Side Search
//
//  Created by Cizzuk on 2026/01/25.
//

import AppIntents
import SwiftUI

enum AssistantType: String, CaseIterable, Codable, AppEnum {
    case urlBased
    case appleFoundation
    case claudeAPI
    case geminiAPI
    case chatCompletions

    init?(rawValue: String) {
        switch rawValue {
        case "urlBased":
            self = .urlBased
        case "appleFoundation":
            self = .appleFoundation
        case "claudeAPI":
            self = .claudeAPI
        case "geminiAPI":
            self = .geminiAPI
        case "chatCompletions", "sideBridge":
            self = .chatCompletions
        default:
            return nil
        }
    }

    static var `default`: AssistantType {
        return .urlBased
    }

    static var typeDisplayRepresentation: TypeDisplayRepresentation {
        TypeDisplayRepresentation(name: "Assistants")
    }

    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .urlBased: "URL Based Assistant",
        .appleFoundation: "Apple Foundation Models",
        .claudeAPI: "Claude API",
        .geminiAPI: "Google Gemini API",
        .chatCompletions: "Chat Completions",
    ]

    var displayName: LocalizedStringResource {
        return Self.caseDisplayRepresentations[self]?.title ?? ""
    }

    var DescriptionProviderType: any AssistantDescriptionProvider.Type {
        switch self {
        case .urlBased:
            return URLBasedAssistant.self
        case .appleFoundation:
            return AppleFoundationAssistant.self
        case .claudeAPI:
            return ClaudeAPIAssistant.self
        case .geminiAPI:
            return GeminiAPIAssistant.self
        case .chatCompletions:
            return ChatCompletionsAssistant.self
        }
    }

    var ModelType: any AssistantModel.Type {
        switch self {
        case .urlBased:
            return URLBasedAssistantModel.self
        case .appleFoundation:
            return AppleFoundationAssistantModel.self
        case .claudeAPI:
            return ClaudeAPIAssistantModel.self
        case .geminiAPI:
            return GeminiAPIAssistantModel.self
        case .chatCompletions:
            return ChatCompletionsAssistantModel.self
        }
    }

    var AssistantServiceType: BaseAssistantService.Type {
        switch self {
        case .urlBased:
            return URLBasedAssistantService.self
        case .appleFoundation:
            return AppleFoundationAssistantService.self
        case .claudeAPI:
            return ClaudeAPIAssistantService.self
        case .geminiAPI:
            return GeminiAPIAssistantService.self
        case .chatCompletions:
            return ChatCompletionsAssistantService.self
        }
    }

    func makeSettingsView() -> any View {
        switch self {
        case .urlBased:
            return URLBasedAssistantSettingsView()
        case .appleFoundation:
            return AppleFoundationAssistantSettingsView()
        case .claudeAPI:
            return ClaudeAPIAssistantSettingsView()
        case .geminiAPI:
            return GeminiAPIAssistantSettingsView()
        case .chatCompletions:
            return ChatCompletionsAssistantSettingsView()
        }
    }
}
