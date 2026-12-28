//
//  AppleFoundationAssistantService.swift
//  Side Search
//
//  Created by Cizzuk on 2026/01/28.
//

import FoundationModels
import UIKit

class AppleFoundationAssistantService: BaseAssistantService {

    // MARK: - Assistant Settings

    private var assistantModel = AppleFoundationAssistantModel.load()

    lazy private var session: LanguageModelSession = makeSession()

    // MARK: - Helper Methods

    private func makeTools() -> [any Tool] {
        var tools: [any Tool] = []
        tools.append(
            TimeTool { [weak self] content in
                self?.addMessage(AssistantMessage(from: .assistantToolCall, content: content))
            }
        )
        if assistantModel.searXNGSearch {
            tools.append(
                SearXNGSearchTool { [weak self] content in
                    self?.addMessage(AssistantMessage(from: .assistantToolCall, content: content))
                }
            )
        }
        if assistantModel.urlFetch {
            tools.append(
                FetchURLTool { [weak self] content in
                    self?.addMessage(AssistantMessage(from: .assistantToolCall, content: content))
                }
            )
        }
        return tools
    }

    private func makeInstructions() -> String? {
        let customInstructions = assistantModel.customInstructions.trimmingCharacters(in: .whitespacesAndNewlines)
        if !customInstructions.isEmpty {
            return customInstructions
        }
        return nil
    }

    private func makeSession(transcript: Transcript? = nil) -> LanguageModelSession {
        if let transcript {
            return LanguageModelSession(
                model: assistantModel.modelType.model,
                tools: makeTools(),
                transcript: transcript
            )
        }
        return LanguageModelSession(
            model: assistantModel.modelType.model,
            tools: makeTools(),
            instructions: makeInstructions()
        )
    }

    @MainActor
    func generate(prompt: String) async throws -> AssistantMessage {
        let stream: LanguageModelSession.ResponseStream<String>

        if let reasoningLevel = assistantModel.reasoningLevel.reasoningLevel,
            assistantModel.modelType.model.capabilities.contains(.reasoning)
        {
            stream = session.streamResponse(
                to: prompt,
                contextOptions: ContextOptions(reasoningLevel: reasoningLevel)
            )
        } else {
            stream = session.streamResponse(to: prompt)
        }

        let messageID = UUID()
        var content = ""
        var thinkingIDs: [String: UUID] = [:]
        var thinkingContents: [UUID: String] = [:]
        let existingReasoningIDs = Set(
            session.transcript.compactMap { entry -> String? in
                if case .reasoning(let reasoning) = entry {
                    return reasoning.id
                }
                return nil
            })

        for try await snapshot in stream {
            try Task.checkCancellation()
            for entry in snapshot.transcriptEntries {
                guard case .reasoning(let reasoning) = entry,
                    !existingReasoningIDs.contains(reasoning.id)
                else { continue }

                let thinking = reasoning.segments.compactMap { segment -> String? in
                    if case .text(let text) = segment {
                        return text.content
                    }
                    return nil
                }.joined()
                guard !thinking.isEmpty else { continue }

                let thinkingID = thinkingIDs[reasoning.id] ?? UUID()
                thinkingIDs[reasoning.id] = thinkingID
                thinkingContents[thinkingID] = thinking
                addMessage(
                    AssistantMessage(id: thinkingID, from: .assistantThinking, content: thinking),
                    persist: false
                )
            }

            content = snapshot.content
            guard !content.isEmpty else { continue }
            addMessage(
                AssistantMessage(id: messageID, from: .assistant, content: content),
                persist: false
            )
        }

        for (thinkingID, thinking) in thinkingContents {
            addMessage(AssistantMessage(id: thinkingID, from: .assistantThinking, content: thinking))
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

        session = makeSession(transcript: Transcript(entries: entries))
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

private struct TimeTool: Tool {
    let name = "time"
    let description = "Get the current date and time."
    let onCall: @MainActor (String) -> Void

    @Generable
    struct Arguments {}

    func call(arguments: Arguments) async throws -> String {
        try Task.checkCancellation()
        await MainActor.run {
            onCall("Time")
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.dateStyle = .long
        formatter.timeStyle = .medium
        return formatter.string(from: Date())
    }
}

private struct SearXNGSearchTool: Tool {
    let name = "search"
    let description = "Search the web for current information."
    let onCall: @MainActor (String) -> Void

    @Generable
    struct Arguments {
        var query: String
    }

    func call(arguments: Arguments) async throws -> String {
        try Task.checkCancellation()
        await MainActor.run {
            onCall("Search \(arguments.query)")
        }
        let result = await SearXNGSupport.searchForTool(query: arguments.query)
        try Task.checkCancellation()
        return result
    }
}

private struct FetchURLTool: Tool {
    let name = "fetch"
    let description = "Fetch the contents of a URL."
    let onCall: @MainActor (String) -> Void

    @Generable
    struct Arguments {
        var url: String
    }

    func call(arguments: Arguments) async throws -> String {
        try Task.checkCancellation()
        await MainActor.run {
            onCall("Fetch \(arguments.url)")
        }
        let result = await FetchToolSupport.fetchForTool(urlString: arguments.url, maxBytes: 8_000)
        try Task.checkCancellation()
        return result
    }
}
