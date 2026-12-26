//
//  ChatHistoryViewModel.swift
//  Side Search
//
//  Created by Cizzuk on 2026/02/09.
//

import Combine
import SwiftUI
import UIKit

class ChatHistoryViewModel: ObservableObject {
    @Published var chats: [ChatHistorySupport.Chat] = []

    // Search Chat History
    @Published var searchResults: [ChatHistorySupport.Chat] = []
    @Published var searchQuery = "" {
        didSet { updateSearch() }
    }

    var observers: [NSObjectProtocol] = []

    init() {
        observers.append(
            NotificationCenter.default.addObserver(
                forName: .assistantDidEnd,
                object: nil,
                queue: .main
            ) {
                [weak self] _ in
                self?.loadChats()
            }
        )

        loadChats()
    }

    deinit {
        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    func loadChats() {
        chats = ChatHistorySupport.loadChats()
        updateSearch()
    }

    func delete(_ chat: UUID) {
        try? ChatHistorySupport.delete(chat)
        loadChats()
    }

    func deleteAll() {
        try? ChatHistorySupport.deleteAll()
        loadChats()
    }

    func deleteOlderThan(days: Int) {
        guard let cutoff = Calendar.current.date(byAdding: .day, value: -days, to: Date()) else { return }
        deleteBefore(cutoff)
    }

    private func deleteBefore(_ date: Date) {
        try? ChatHistorySupport.deleteBefore(date)
        loadChats()
    }

    func updateSearch() {
        let query =
            searchQuery
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()

        if query.isEmpty {
            searchResults = []
            return
        }

        // Search in messages, assistant type
        let filtered = chats.filter { chat in
            let assistantName = String(localized: chat.assistantType.displayName).lowercased()

            let matchesAssistant = assistantName.contains(query)
            let matchesMessages = chat.messages.contains { $0.content.lowercased().contains(query) }

            return matchesAssistant || matchesMessages
        }

        searchResults = filtered
    }
}
