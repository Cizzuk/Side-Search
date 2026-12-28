//
//  SideSearch.swift
//  Side Search
//
//  Created by Cizzuk on 2025/12/24.
//

import Combine
import SwiftUI
import UIKit

final class AppFlags: ObservableObject {
    static let shared = AppFlags()
    private init() {}

    @Published var isAssistantActive: Bool = false
}

@main
struct SideSearch: App {
    init() {
        SettingsMigration.migrateChatHistory()
        SettingsMigration.migrateClaudeAPI()
        _ = StorefrontHelper.shared  // init
    }

    var body: some Scene {
        AssistiveAccess {
            NavigationStack {
                AssistantView(autoActivate: false)
                    .scrollDismissesKeyboard(.interactively)
            }
        }
        WindowGroup {
            MainView()
                .scrollDismissesKeyboard(.interactively)
        }
        .commands {
            CommandGroup(replacing: .newItem) {
                Button {
                    NotificationCenter.default.post(name: .assistantDidActivate, object: nil)
                } label: {
                    Label("Start Assistant", image: "Sidefish")
                }
                .keyboardShortcut("N", modifiers: [.command])
            }
        }
    }

    static func validateAppState() {
        if !AppFlags.shared.isAssistantActive {
            UIApplication.shared.isIdleTimerDisabled = false
            ActivateIntent.setShouldBackground(false)
            if AssistantActivityManager.isActive() {
                AssistantActivityManager.endAll()
            }
        }
    }
}
