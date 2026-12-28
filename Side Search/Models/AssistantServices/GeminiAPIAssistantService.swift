//
//  GeminiAPIAssistantService.swift
//  Side Search
//
//  Created by Cizzuk on 2026/01/28.
//

import UIKit

class GeminiAPIAssistantService: BaseAssistantService {

    // MARK: - Assistant Settings

    private var assistantModel = GeminiAPIAssistantModel.load()
    private var apiKey: String = GeminiAPIAssistantModel.loadAPIKey()

    // MARK: - Gemini API Types for JSON
    // contents -> role, parts -> text
    // tools -> google_search

    private struct GeminiContent: Codable {
        let role: String
        let parts: [GeminiPart]
    }

    private struct GeminiPart: Codable {
        let text: String?
        var thought: Bool? = nil
    }

    // For config
    private struct GeminiTool: Codable {
        var google_search: GeminiGoogleSearch? = nil
    }

    private struct GeminiGoogleSearch: Codable {}

    private struct GeminiRequest: Codable {
        let contents: [GeminiContent]
        var tools: [GeminiTool] = []
    }

    // For response parsing
    private struct GeminiResponse: Codable {
        let candidates: [GeminiCandidate]?
    }

    private struct GeminiCandidate: Codable {
        let content: GeminiResponseContent?
        let groundingMetadata: GeminiGroundingMetadata?
    }

    private struct GeminiResponseContent: Codable {
        let parts: [GeminiPart]?
    }

    // For sources
    private struct GeminiGroundingMetadata: Codable {
        let groundingChunks: [GeminiGroundingChunk]?
    }

    private struct GeminiGroundingChunk: Codable {
        let web: GeminiWebSource?
    }

    private struct GeminiWebSource: Codable {
        let uri: String?
        let title: String?
    }

    // MARK: - Chat History

    private var chatHistory: [GeminiContent] = []

    private static let urlSession: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 60 * 10
        configuration.timeoutIntervalForResource = 60 * 30
        configuration.waitsForConnectivity = true
        return URLSession(configuration: configuration)
    }()

    // MARK: - Helper Methods

    @MainActor
    func generate(prompt: String) async {
        // Add user message to history
        addMessage(AssistantMessage(from: .user, content: prompt))
        chatHistory.append(GeminiContent(role: "user", parts: [GeminiPart(text: prompt)]))

        guard let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(assistantModel.model):streamGenerateContent?alt=sse")
        else {
            addMessage(AssistantMessage(from: .system, content: "Invalid URL"))
            return
        }

        // Prepare request
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 60 * 10
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        // Create request body
        var geminiRequest = GeminiRequest(contents: chatHistory)
        if assistantModel.webSearch {
            geminiRequest.tools.append(GeminiTool(google_search: GeminiGoogleSearch()))
        }

        do {
            request.httpBody = try JSONEncoder().encode(geminiRequest)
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
            guard !Task.isCancelled, !isDismissed else { return }
            addMessage(AssistantMessage(from: .system, content: error.localizedDescription))
            return
        }

        if let httpResponse = urlResponse as? HTTPURLResponse,
            !(200...299).contains(httpResponse.statusCode)
        {
            let data = await readAllBytes(bytes)
            addGeminiErrorMessage(from: data)
            return
        }

        let messageID = UUID()
        var text = ""
        var sources: [AssistantMessage.Source] = []
        var lastPayload = Data()
        var didReceiveCandidate = false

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

                guard let response = try? JSONDecoder().decode(GeminiResponse.self, from: data),
                    let candidate = response.candidates?.first
                else { continue }

                didReceiveCandidate = true

                if let parts = candidate.content?.parts {
                    for part in parts {
                        if part.thought == true { continue }
                        if let partText = part.text {
                            text += partText
                        }
                    }
                }

                if let groundingChunks = candidate.groundingMetadata?.groundingChunks {
                    for chunk in groundingChunks {
                        if let web = chunk.web, let uri = web.uri, let sourceURL = URL(string: uri),
                            !sources.contains(where: { $0.url == sourceURL })
                        {
                            sources.append(
                                AssistantMessage.Source(title: web.title ?? uri, url: sourceURL)
                            )
                        }
                    }
                }

                if !text.isEmpty {
                    addMessage(
                        AssistantMessage(
                            id: messageID,
                            from: .assistant,
                            content: text,
                            sources: sources
                        ),
                        persist: false
                    )
                }
            }
        } catch {
            guard !Task.isCancelled, !isDismissed else { return }
            if !text.isEmpty {
                addMessage(
                    AssistantMessage(
                        id: messageID,
                        from: .assistant,
                        content: text,
                        sources: sources
                    )
                )
            }
            addMessage(AssistantMessage(from: .system, content: error.localizedDescription))
            return
        }

        guard didReceiveCandidate, !text.isEmpty else {
            addGeminiErrorMessage(from: lastPayload)
            return
        }

        // Add assistant message to history
        chatHistory.append(GeminiContent(role: "model", parts: [GeminiPart(text: text)]))
        let message = AssistantMessage(
            id: messageID,
            from: .assistant,
            content: text,
            sources: sources
        )
        addMessage(message)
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

    private func addGeminiErrorMessage(from data: Data) {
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
                role = "model"
            case .assistantThinking, .assistantToolCall, .system, .unknown:
                return nil
            }

            return GeminiContent(
                role: role,
                parts: [GeminiPart(text: message.content)]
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

        runResponseTask { [weak self] in
            guard let self else { return }
            await self.generate(prompt: userInput)
            guard !self.isDismissed else { return }
            self.responseIsPreparing = false
            self.resumeRecognize()
        }
    }
}
