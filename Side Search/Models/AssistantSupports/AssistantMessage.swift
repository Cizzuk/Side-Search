//
//  AssistantMessage.swift
//  Side Search
//
//  Created by Cizzuk on 2026/02/06.
//

import Foundation
import SideBridge

// MARK: - 'AssistantMessage' does NOT conform to 'MergeCodable'.
// If future changes require merge support, first make this struct conform to 'MergeCodable'.
struct AssistantMessage: Identifiable, Codable {
    enum From: Codable, Equatable {
        case user
        case assistant
        case assistantThinking
        case system
        case unknown

        var displayName: LocalizedStringResource {
            switch self {
            case .user:
                return "You"
            case .assistant:
                return "Assistant"
            case .assistantThinking:
                return "Assistant Thinking"
            case .system:
                return "System"
            case .unknown:
                return "Unknown"
            }
        }
    }

    struct Source: Codable {
        var title: String
        var url: URL
    }

    var id = UUID()
    var from: From
    var content: String
    var sources: [Source] = []
}
