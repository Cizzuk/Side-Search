//
//  SearXNGSupport.swift
//  Side Search
//
//  Created by Cizzuk on 2026/12/26.
//

import Foundation

struct SearXNGSupport {
    private static let bearerTokenKeychainKey = "searXNGBearerToken"
    private static let maxResults = 8

    static func loadBearerToken() -> String {
        KeychainSupport.load(key: bearerTokenKeychainKey) ?? ""
    }

    static func saveBearerToken(_ token: String) {
        KeychainSupport.save(key: bearerTokenKeychainKey, value: token)
    }

    static func searchForTool(query: String) async -> String {
        do {
            let results = try await search(query: query)
            guard !results.isEmpty else { return "No results found." }

            let content = results.enumerated().map { index, result in
                var lines = ["\(index + 1). \(result.title)", result.url]
                if !result.content.isEmpty {
                    lines.append(result.content)
                }
                return lines.joined(separator: "\n")
            }
            .joined(separator: "\n\n")

            return content
        } catch {
            return error.localizedDescription
        }
    }

    private struct Result {
        let title: String
        let url: String
        let content: String
    }

    private static func search(query: String) async throws -> [Result] {
        var address = UserSettings.shared.searXNGAddress.trimmingCharacters(in: .whitespacesAndNewlines)

        // Clean up the URL

        while address.hasSuffix("/") {
            address.removeLast()
        }

        if address.hasSuffix("/search") {
            address.removeLast("/search".count)
            while address.hasSuffix("/") {
                address.removeLast()
            }
        }

        guard !address.isEmpty,
            var components = URLComponents(string: address + "/search"),
            let scheme = components.scheme?.lowercased(),
            scheme == "http" || scheme == "https"
        else {
            throw SearchError.invalidAddress
        }

        components.queryItems = [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "format", value: "json"),
        ]

        guard let url = components.url else {
            throw SearchError.invalidAddress
        }

        var request = URLRequest(url: url)
        request.timeoutInterval = 30
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let bearerToken = loadBearerToken()
        if !bearerToken.isEmpty {
            request.setValue("Bearer \(bearerToken)", forHTTPHeaderField: "Authorization")
        }

        let (data, response) = try await URLSession.shared.data(for: request)
        if let httpResponse = response as? HTTPURLResponse,
            !(200...299).contains(httpResponse.statusCode)
        {
            throw SearchError.httpStatus(httpResponse.statusCode)
        }

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
            let rawResults = json["results"] as? [[String: Any]]
        else {
            throw SearchError.invalidResponse
        }

        // Parse results
        return rawResults.prefix(maxResults).compactMap { item in
            guard let url = item["url"] as? String, !url.isEmpty else { return nil }
            return Result(
                title: (item["title"] as? String) ?? url,
                url: url,
                content: (item["content"] as? String) ?? ""
            )
        }
    }

    private enum SearchError: LocalizedError {
        case invalidAddress
        case httpStatus(Int)
        case invalidResponse

        var errorDescription: String? {
            switch self {
            case .invalidAddress:
                return "Invalid SearXNG address"
            case .httpStatus(let statusCode):
                return "SearXNG request failed (\(statusCode))"
            case .invalidResponse:
                return "Invalid SearXNG response"
            }
        }
    }
}
