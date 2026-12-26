//
//  ChatCompletionsAssistant.swift
//  Side Search
//
//  Created by Cizzuk on 2026/12/26.
//

import SwiftUI

struct ChatCompletionsAssistant: AssistantDescriptionProvider {
    static var assistantDescription = LocalizedStringResource("This assistant can converse using a Chat Completions compatible API.")
    static var assistantImage = Image(systemName: "text.bubble.fill")
    static var assistantGradient = Gradient(colors: [
        Color(red: 153 / 255, green: 51 / 255, blue: 255 / 255),
        Color(red: 204 / 255, green: 102 / 255, blue: 255 / 255),
        Color(red: 153 / 255, green: 51 / 255, blue: 255 / 255),
    ])
    static var assistantShapeStyle: AnyShapeStyle {
        AnyShapeStyle(
            LinearGradient(
                stops: [
                    Gradient.Stop(color: Color(red: 204 / 255, green: 102 / 255, blue: 255 / 255), location: 0.2),
                    Gradient.Stop(color: Color(red: 153 / 255, green: 51 / 255, blue: 255 / 255), location: 0.8),
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ))
    }

    static var assistantIsAI: Bool = false
    static var backgroundSupports: Bool = true

    static func isAvailable() -> LocalizedStringResource? { return nil }
}
