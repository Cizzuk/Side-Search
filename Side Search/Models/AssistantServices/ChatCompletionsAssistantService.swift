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
    private var bearerToken: String = ChatCompletionsAssistantModel.loadBearerToken()

    // MARK: - Chat Completions Types for JSON

    private struct ChatMessage: Codable {
        let role: String
        var content: String?
        var tool_calls: [ChatToolCall]? = nil
        var tool_call_id: String? = nil
    }

    private struct ChatToolCall: Codable {
        let id: String
        let type: String
        let function: ChatToolCallFunction
    }

    private struct ChatToolCallFunction: Codable {
        let name: String
        let arguments: String
    }

    private struct ChatTool: Encodable {
        let type = "function"
        let function: Function

        struct Function: Encodable {
            let name: String
            let description: String
            let parameters: Parameters
        }

        struct Parameters: Encodable {
            let type = "object"
            let properties: [String: Property]
            let required: [String]
        }

        struct Property: Encodable {
            let type = "string"
            let description: String
        }

        static func function(
            name: String,
            description: String,
            argument: String? = nil,
            argumentDescription: String = ""
        ) -> ChatTool {
            let properties: [String: Property]
            let required: [String]
            if let argument, !argument.isEmpty {
                properties = [argument: Property(description: argumentDescription)]
                required = [argument]
            } else {
                properties = [:]
                required = []
            }
            return ChatTool(
                function: Function(
                    name: name,
                    description: description,
                    parameters: Parameters(
                        properties: properties,
                        required: required
                    )
                )
            )
        }
    }

    private struct ChatRequest: Encodable {
        let model: String
        let messages: [ChatMessage]
        let stream: Bool
        let reasoning_effort: String?
        var tools: [ChatTool]? = nil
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

    private struct StreamTurnResult {
        var text = ""
        var thinking = ""
        var toolCalls: [ChatToolCall] = []
        var lastPayload = Data()
        var httpErrorData: Data?
        var streamError: Error?
    }

    private struct StreamToolCall {
        var id = ""
        var name = ""
        var arguments = ""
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

    private static let timeTool: ChatTool = ChatTool.function(
        name: "time",
        description: "Get the current date and time."
    )

    private static let searchTool = ChatTool.function(
        name: "search",
        description: "Search the web for current information.",
        argument: "query",
        argumentDescription: "Search query"
    )

    private static let fetchTool = ChatTool.function(
        name: "fetch",
        description: "Fetch the contents of a URL.",
        argument: "url",
        argumentDescription: "URL to fetch"
    )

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
            let url = URL(string: endpoint + "/chat/completions"),
            let scheme = url.scheme?.lowercased(),
            scheme == "http" || scheme == "https"
        else {
            addMessage(AssistantMessage(from: .system, content: "Invalid URL"))
            return
        }

        var toolRound = 0

        while true {
            guard !Task.isCancelled, !isDismissed else { return }

            let turn = await streamTurn(url: url)
            guard !Task.isCancelled, !isDismissed else { return }

            if let httpErrorData = turn.httpErrorData {
                addChatCompletionsErrorMessage(from: httpErrorData)
                return
            }

            if let streamError = turn.streamError {
                addMessage(AssistantMessage(from: .system, content: streamError.localizedDescription))
                return
            }

            if !turn.toolCalls.isEmpty {
                toolRound += 1
                if toolRound > 8 {
                    addMessage(AssistantMessage(from: .system, content: "Too many tool requests"))
                    return
                }

                chatHistory.append(
                    ChatMessage(
                        role: "assistant",
                        content: turn.text.isEmpty ? nil : turn.text,
                        tool_calls: turn.toolCalls
                    )
                )

                for toolCall in turn.toolCalls {
                    addMessage(
                        AssistantMessage(
                            from: .assistantToolCall,
                            content: toolCallMessage(for: toolCall)
                        )
                    )
                    chatHistory.append(
                        ChatMessage(
                            role: "tool",
                            content: await runToolCall(toolCall),
                            tool_call_id: toolCall.id
                        )
                    )
                    guard !Task.isCancelled, !isDismissed else { return }
                }
                continue
            }

            guard !turn.text.isEmpty else {
                addChatCompletionsErrorMessage(from: turn.lastPayload)
                return
            }

            // Add assistant message to history
            chatHistory.append(ChatMessage(role: "assistant", content: turn.text))
            return
        }
    }

    @MainActor
    private func streamTurn(url: URL) async -> StreamTurnResult {
        var result = StreamTurnResult()
        let messageID = UUID()
        let thinkingID = UUID()

        // Prepare request
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 60 * 10  // 10 mins
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !bearerToken.isEmpty {
            request.setValue("Bearer \(bearerToken)", forHTTPHeaderField: "Authorization")
        }

        // Create request body
        var chatRequest = ChatRequest(
            model: assistantModel.model,
            messages: chatHistory,
            stream: true,
            reasoning_effort: {
                if assistantModel.reasoningEffort == .unset {
                    return nil
                }
                return assistantModel.reasoningEffort.rawValue
            }()
        )
        var tools: [ChatTool] = []
        tools.append(Self.timeTool)
        if assistantModel.searXNGSearch {
            tools.append(Self.searchTool)
        }
        if assistantModel.urlFetch {
            tools.append(Self.fetchTool)
        }
        chatRequest.tools = tools

        do {
            request.httpBody = try JSONEncoder().encode(chatRequest)
        } catch {
            result.streamError = error
            return result
        }

        // Send streaming request
        let bytes: URLSession.AsyncBytes
        let urlResponse: URLResponse
        do {
            (bytes, urlResponse) = try await Self.urlSession.bytes(for: request)
        } catch {
            guard !Task.isCancelled, !isDismissed else { return result }
            result.streamError = error
            return result
        }

        if let httpResponse = urlResponse as? HTTPURLResponse,
            !(200...299).contains(httpResponse.statusCode)
        {
            result.httpErrorData = await readAllBytes(bytes)
            return result
        }

        var toolCallParts: [Int: StreamToolCall] = [:]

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

                result.lastPayload = data
                applyToolCallDeltas(from: data, into: &toolCallParts)

                if let thinkingDelta = chatCompletionsThinkingDelta(from: data) {
                    result.thinking += thinkingDelta
                    addMessage(
                        AssistantMessage(
                            id: thinkingID,
                            from: .assistantThinking,
                            content: result.thinking
                        ),
                        persist: false
                    )
                }

                guard let response = try? JSONDecoder().decode(ChatStreamResponse.self, from: data),
                    let content = response.choices?.first?.delta?.content,
                    !content.isEmpty
                else { continue }

                result.text += content
                addMessage(
                    AssistantMessage(
                        id: messageID,
                        from: .assistant,
                        content: result.text
                    ),
                    persist: false
                )
            }
        } catch {
            guard !Task.isCancelled, !isDismissed else { return result }
            result.streamError = error
        }

        result.toolCalls = toolCallParts.keys.sorted().compactMap { index in
            guard let part = toolCallParts[index], !part.name.isEmpty || !part.arguments.isEmpty else {
                return nil
            }
            return ChatToolCall(
                id: part.id.isEmpty ? UUID().uuidString : part.id,
                type: "function",
                function: ChatToolCallFunction(
                    name: part.name,
                    arguments: part.arguments
                )
            )
        }

        if !result.thinking.isEmpty {
            addMessage(
                AssistantMessage(
                    id: thinkingID,
                    from: .assistantThinking,
                    content: result.thinking
                )
            )
        }
        if !result.text.isEmpty {
            addMessage(
                AssistantMessage(
                    id: messageID,
                    from: .assistant,
                    content: result.text
                )
            )
        }
        return result
    }

    private func applyToolCallDeltas(
        from data: Data,
        into toolCallParts: inout [Int: StreamToolCall]
    ) {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let choice = (json["choices"] as? [[String: Any]])?.first
        else { return }

        let deltaCalls = (choice["delta"] as? [String: Any])?["tool_calls"] as? [[String: Any]]
        let messageCalls = (choice["message"] as? [String: Any])?["tool_calls"] as? [[String: Any]]
        guard let rawToolCalls = deltaCalls ?? messageCalls else { return }

        // Parse tool calls
        for item in rawToolCalls {
            let index = item["index"] as? Int ?? 0
            var current = toolCallParts[index] ?? StreamToolCall()

            if let id = item["id"] as? String, !id.isEmpty {
                current.id = id
            }

            if let function = item["function"] as? [String: Any] {
                if let name = function["name"] as? String, !name.isEmpty {
                    current.name = name
                }
                if let arguments = function["arguments"] as? String, !arguments.isEmpty {
                    if deltaCalls == nil {
                        current.arguments = arguments
                    } else {
                        current.arguments += arguments
                    }
                }
            }
            toolCallParts[index] = current
        }
    }

    private func toolCallMessage(for toolCall: ChatToolCall) -> String {
        switch toolCall.function.name {
        case "time":
            return "Time"
        case "search":
            return "Search \(toolArgument("query", from: toolCall.function.arguments))"
        case "fetch":
            return "Fetch \(toolArgument("url", from: toolCall.function.arguments))"
        case "":
            return "Unknown Tool"
        default:
            return toolCall.function.name.capitalized
        }
    }

    private func runToolCall(_ toolCall: ChatToolCall) async -> String {
        if toolCall.function.name == "time" {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.calendar = Calendar(identifier: .iso8601)
            formatter.timeZone = .current
            formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ssXXXXX"
            return formatter.string(from: Date())
        }
        if toolCall.function.name == "fetch" {
            guard assistantModel.urlFetch else { return "Fetch is disabled" }
            return await FetchToolSupport.fetchForTool(
                urlString: toolArgument("url", from: toolCall.function.arguments)
            )
        }
        if toolCall.function.name == "search" {
            guard assistantModel.searXNGSearch else { return "Search is disabled" }
            return await SearXNGSupport.searchForTool(query: toolArgument("query", from: toolCall.function.arguments))
        }
        return "Unknown tool call"
    }

    private func toolArgument(_ key: String, from arguments: String) -> String {
        guard let data = arguments.data(using: .utf8),
            let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let value = json[key] as? String,
            !value.isEmpty
        else {
            return arguments
        }
        return value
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
        #if targetEnvironment(simulator)
            if chat.messages.isEmpty {
                // Demo message
                let isJapanese = Locale.current.language.languageCode?.identifier == "ja"
                let userContent = isJapanese ? "東京の今日の天気は？" : "What's the weather like in Tokyo today?"
                let userMessage = AssistantMessage(from: .user, content: userContent)
                addMessage(userMessage)
                let thinkingMessage = AssistantMessage(from: .assistantThinking, content: "Thinking...")
                addMessage(thinkingMessage)
                let toolCallMessage = AssistantMessage(from: .assistantToolCall, content: "Search for weather information in Tokyo")
                addMessage(toolCallMessage)
                let thinkingMessage2 = AssistantMessage(from: .assistantThinking, content: "Thinking...")
                addMessage(thinkingMessage2)
                let assistantContent = isJapanese ? "今日の東京の天気は、朝は快晴ですが夕方から夜にかけて雷を伴う激しい雨が予想されています。降水確率は80%です。\n\n予想最高気温は21°Cから24°C、最低気温は15°Cから18°Cです。\n\nお出かけの際は傘をお持ちになることをおすすめします。" : "Today's weather in Tokyo is clear in the morning, but heavy rain with thunderstorms is expected from evening into the night. The chance of precipitation is 80%.\n\nThe expected maximum temperature is 21°C to 24°C, and the minimum temperature is 15°C to 18°C.\n\nI recommend taking an umbrella with you if you go out."
                let assistantMessage = AssistantMessage(from: .assistant, content: assistantContent)
                addMessage(assistantMessage)
            }
        #endif

        guard !chat.messages.isEmpty else { return }

        // Restore chat history
        chatHistory = chat.messages.compactMap { message in
            let role: String
            switch message.from {
            case .user:
                role = "user"
            case .assistant:
                role = "assistant"
            case .assistantThinking, .assistantToolCall, .system, .unknown:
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

        runResponseTask {
            await generate(prompt: userInput)
            guard !isDismissed else { return }
            responseIsPreparing = false
            resumeRecognize()
        }
    }
}
