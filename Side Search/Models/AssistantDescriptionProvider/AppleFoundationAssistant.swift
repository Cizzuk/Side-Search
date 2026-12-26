//
//  AppleFoundationAssistant.swift
//  Side Search
//
//  Created by Cizzuk on 2025/12/24.
//

import FoundationModels
import SwiftUI

struct AppleFoundationAssistant: AssistantDescriptionProvider {
    static var assistantDescription = LocalizedStringResource("This is an assistant that can converse using Foundation Models provided by Apple. To use it, Apple Intelligence must be available on your device. This assistant cannot search the internet.")
    static var assistantImage = Image(systemName: "apple.intelligence")
    static var assistantGradient = Gradient(colors: [
        Color(red: 201 / 255, green: 89 / 255, blue: 221 / 255),
        Color(red: 8 / 255, green: 148 / 255, blue: 255 / 255),
        Color(red: 255 / 255, green: 144 / 255, blue: 4 / 255),
        Color(red: 255 / 255, green: 46 / 255, blue: 84 / 255),
        Color(red: 201 / 255, green: 89 / 255, blue: 221 / 255),
    ])
    static var assistantShapeStyle: AnyShapeStyle {
        AnyShapeStyle(
            AngularGradient(
                gradient: Self.assistantGradient,
                center: .center
            ))
    }

    static var assistantIsAI: Bool = true
    static var backgroundSupports: Bool = true

    static func isAvailable() -> LocalizedStringResource? {
        if !DeclaredAgeRangeSupport.isAdult {
            return "This assistant is not available due to age restrictions."
        }

        if GeoHelper.isChinaMainland() {
            return "This assistant is not available in mainland China."
        }

        switch SystemLanguageModel.default.availability {
        case .available:
            return nil
        case .unavailable(let reason):
            switch reason {
            case .deviceNotEligible:
                return "Apple Intelligence is not available on this device."
            case .appleIntelligenceNotEnabled:
                return "Apple Intelligence is not enabled."
            case .modelNotReady:
                return "Apple Intelligence model is being prepared."
            @unknown default:
                return "Apple Intelligence is not available on this device."
            }
        }
    }
}
