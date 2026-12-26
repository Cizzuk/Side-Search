//
//  ChatCompletionsAssistantService.swift
//  Side Search
//
//  Created by Cizzuk on 2026/12/26.
//

import UIKit

class ChatCompletionsAssistantService: BaseAssistantService {

    // MARK: - Assistant Settings

    private var assistantModel = ChatCompletionsAssistantModel.load()
    private var apiKey: String = ChatCompletionsAssistantModel.loadAPIKey()

    // MARK: - Chat Completions Types for JSON

    private struct ChatMessage: Codable {
        let role: String
        let content: String
    }

    private struct ChatRequest: Codable {
        let model: String
        let messages: [ChatMessage]
        let stream: Bool
        let reasoning_effort: String
    }

    private struct ChatStreamResponse: Codable {
        let choices: [ChatStreamChoice]?
    }

    private struct ChatStreamChoice: Codable {
        let delta: ChatStreamDelta?
    }

    private struct ChatStreamDelta: Codable {
        let content: String?
    }

    // MARK: - Chat History

    private var chatHistory: [ChatMessage] = []

    private static let urlSession: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 60 * 10  // 10 mins
        configuration.timeoutIntervalForResource = 60 * 30  // 30 mins
        configuration.waitsForConnectivity = true
        return URLSession(configuration: configuration)
    }()

    // MARK: - Helper Methods

    @MainActor
    func generate(prompt: String) async {
        // Add user message to history
        addMessage(AssistantMessage(from: .user, content: prompt))
        chatHistory.append(ChatMessage(role: "user", content: prompt))

        var endpoint = assistantModel.endpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        while endpoint.hasSuffix("/") {
            endpoint.removeLast()
        }

        guard !endpoint.isEmpty,
            let url = URL(string: endpoint + "/chat/completions")
        else {
            addMessage(AssistantMessage(from: .system, content: "Invalid URL"))
            return
        }

        // Prepare request
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 60 * 10  // 10 mins
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !apiKey.isEmpty {
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }

        // Create request body
        let chatRequest = ChatRequest(
            model: assistantModel.model,
            messages: chatHistory,
            stream: true,
            reasoning_effort: assistantModel.reasoningEffort.rawValue
        )

        do {
            request.httpBody = try JSONEncoder().encode(chatRequest)
        } catch {
            addMessage(AssistantMessage(from: .system, content: error.localizedDescription))
            return
        }

        // Send streaming request
        let bytes: URLSession.AsyncBytes
        let urlResponse: URLResponse
        do {
            (bytes, urlResponse) = try await Self.urlSession.bytes(for: request)
        } catch {
            addMessage(AssistantMessage(from: .system, content: error.localizedDescription))
            return
        }

        if let httpResponse = urlResponse as? HTTPURLResponse,
            !(200...299).contains(httpResponse.statusCode)
        {
            let data = await readAllBytes(bytes)
            addChatCompletionsErrorMessage(from: data)
            return
        }

        let messageID = UUID()
        var text = ""
        let thinkingID = UUID()
        var thinking = ""
        var lastPayload = Data()

        do {
            for try await line in bytes.lines {
                guard line.hasPrefix("data:") else { continue }

                var payload = String(line.dropFirst(5))
                if payload.hasPrefix(" ") {
                    payload.removeFirst()
                }
                guard !payload.isEmpty, payload != "[DONE]",
                    let data = payload.data(using: .utf8)
                else { continue }

                lastPayload = data

                if let thinkingDelta = chatCompletionsThinkingDelta(from: data) {
                    thinking += thinkingDelta
                    addMessage(
                        AssistantMessage(
                            id: thinkingID,
                            from: .assistantThinking,
                            content: thinking
                        ),
                        persist: false
                    )
                }

                guard let response = try? JSONDecoder().decode(ChatStreamResponse.self, from: data),
                    let content = response.choices?.first?.delta?.content,
                    !content.isEmpty
                else { continue }

                text += content
                addMessage(
                    AssistantMessage(
                        id: messageID,
                        from: .assistant,
                        content: text
                    ),
                    persist: false
                )
            }
        } catch {
            if !thinking.isEmpty {
                addMessage(
                    AssistantMessage(
                        id: thinkingID,
                        from: .assistantThinking,
                        content: thinking
                    )
                )
            }
            if !text.isEmpty {
                addMessage(
                    AssistantMessage(
                        id: messageID,
                        from: .assistant,
                        content: text
                    )
                )
            }
            addMessage(AssistantMessage(from: .system, content: error.localizedDescription))
            return
        }

        guard !text.isEmpty else {
            if !thinking.isEmpty {
                addMessage(
                    AssistantMessage(
                        id: thinkingID,
                        from: .assistantThinking,
                        content: thinking
                    )
                )
            }
            addChatCompletionsErrorMessage(from: lastPayload)
            return
        }

        // Add assistant message to history
        chatHistory.append(ChatMessage(role: "assistant", content: text))
        if !thinking.isEmpty {
            addMessage(
                AssistantMessage(
                    id: thinkingID,
                    from: .assistantThinking,
                    content: thinking
                )
            )
        }
        addMessage(
            AssistantMessage(
                id: messageID,
                from: .assistant,
                content: text
            )
        )
    }

    private func chatCompletionsThinkingDelta(from data: Data) -> String? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let choices = json["choices"] as? [[String: Any]],
            let delta = choices.first?["delta"] as? [String: Any]
        else { return nil }

        if let reasoning = delta["reasoning_content"] as? String, !reasoning.isEmpty {
            return reasoning
        }
        if let reasoning = delta["reasoning"] as? String, !reasoning.isEmpty {
            return reasoning
        }
        return nil
    }

    private func readAllBytes(_ bytes: URLSession.AsyncBytes) async -> Data {
        var data = Data()
        do {
            for try await byte in bytes {
                data.append(byte)
            }
        } catch {}
        return data
    }

    private func addChatCompletionsErrorMessage(from data: Data) {
        if let dict = try? JSONSerialization.jsonObject(with: data, options: []) as? [String: Any],
            let error = dict["error"] as? [String: Any],
            let message = error["message"] as? String
        {
            addMessage(AssistantMessage(from: .system, content: message))
        } else if let errorString = String(data: data, encoding: .utf8), !errorString.isEmpty {
            addMessage(AssistantMessage(from: .system, content: errorString))
        } else {
            addMessage(AssistantMessage(from: .system, content: "Unknown error occurred"))
        }
    }

    // MARK: - Override Methods

    override func assistantInitialize() {
        guard !chat.messages.isEmpty else { return }

        // Restore chat history
        chatHistory = chat.messages.compactMap { message in
            let role: String
            switch message.from {
            case .user:
                role = "user"
            case .assistant:
                role = "assistant"
            case .assistantThinking:
                return nil
            case .system:
                return nil
            case .unknown:
                return nil
            }

            return ChatMessage(
                role: role,
                content: message.content
            )
        }
    }

    override func processInput() {
        // Prevent empty input
        guard !inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { return }

        guard !responseIsPreparing else { return }
        responseIsPreparing = true
        pauseRecognize()

        let userInput = inputText
        inputText = ""

        Task {
            await generate(prompt: userInput)
            responseIsPreparing = false
            resumeRecognize()
        }
    }
}
