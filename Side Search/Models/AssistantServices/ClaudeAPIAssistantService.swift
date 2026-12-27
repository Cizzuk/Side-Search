//
//  ClaudeAPIAssistantService.swift
//  Side Search
//
//  Created by Cizzuk on 2026/06/15.
//

import ClaudeForFoundationModels
import FoundationModels
import UIKit

class ClaudeAPIAssistantService: BaseAssistantService {

    // MARK: - Assistant Settings

    private var assistantModel = ClaudeAPIAssistantModel.load()
    private var apiKey: String = ClaudeAPIAssistantModel.loadAPIKey()

    lazy private var model: ClaudeLanguageModel = assistantModel.makeLM(apiKey: apiKey)

    lazy private var session: LanguageModelSession = {
        if assistantModel.customInstructions.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return LanguageModelSession(model: model)
        } else {
            return LanguageModelSession(
                model: model,
                instructions: assistantModel.customInstructions
            )
        }
    }()

    // MARK: - Helper Methods

    @MainActor
    func generate(prompt: String) async throws -> AssistantMessage {
        let stream = session.streamResponse(to: prompt)

        let messageID = UUID()
        var content = ""
        for try await snapshot in stream {
            try Task.checkCancellation()
            content = snapshot.content
            guard !content.isEmpty else { continue }
            addMessage(
                AssistantMessage(id: messageID, from: .assistant, content: content),
                persist: false
            )
        }

        return AssistantMessage(id: messageID, from: .assistant, content: content)
    }

    // MARK: - Override Methods

    override func assistantInitialize() {
        guard !chat.messages.isEmpty else { return }

        // Restore chat history
        let entries: some Sequence<Transcript.Entry> = chat.messages.compactMap { message in
            let textSegment = Transcript.TextSegment(content: message.content)

            switch message.from {
            case .user:
                let prompt = Transcript.Prompt(segments: [.text(textSegment)])
                return Transcript.Entry.prompt(prompt)
            case .assistant:
                let response = Transcript.Response(assetIDs: [], segments: [.text(textSegment)])
                return Transcript.Entry.response(response)
            case .assistantThinking, .assistantToolCall, .system, .unknown:
                return nil
            }
        }

        session = LanguageModelSession(
            model: model,
            transcript: Transcript(entries: entries)
        )
    }

    override func processInput() {
        // Prevent empty input
        guard !inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { return }

        guard !responseIsPreparing else { return }
        responseIsPreparing = true
        pauseRecognize()

        // Add user message to history
        let userInput = inputText
        inputText = ""
        let userMessage = AssistantMessage(from: .user, content: userInput)
        addMessage(userMessage)

        // Generate response
        runResponseTask { [weak self] in
            guard let self = self else { return }

            let message: AssistantMessage
            let didFail: Bool
            do {
                message = try await generate(prompt: userInput)
                didFail = false
            } catch {
                didFail = true
                message = AssistantMessage(from: .system, content: error.localizedDescription)
            }

            await MainActor.run {
                guard !self.isDismissed else { return }
                if didFail, let lastMessage = self.chat.messages.last, lastMessage.from == .assistant {
                    self.addMessage(lastMessage)
                }
                self.addMessage(message)
                self.responseIsPreparing = false
                self.resumeRecognize()
            }
        }
    }
}
