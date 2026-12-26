//
//  FetchToolSupport.swift
//  Side Search
//
//  Created by Cizzuk on 2026/12/26.
//

import Foundation

struct FetchToolSupport {
    static func fetchForTool(urlString: String) async -> String {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)

        guard let url = URL(string: trimmed),
            let scheme = url.scheme?.lowercased(),
            scheme == "http" || scheme == "https"
        else {
            return "Invalid URL"
        }

        var request = URLRequest(url: url)
        request.timeoutInterval = 30
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            let maxBytes = 100_000
            let clipped = data.prefix(maxBytes)
            let body: String

            if let text = String(data: clipped, encoding: .utf8)
                ?? String(data: clipped, encoding: .isoLatin1)
            {
                // Text response
                body = data.count > maxBytes ? text + "\n\n[truncated]" : text
            } else {
                // Binary response
                body = "Binary response (\(data.count) bytes)"
            }

            if let statusCode = (response as? HTTPURLResponse)?.statusCode {
                return "HTTP \(statusCode)\n\n\(body)"
            }

            return body
        } catch {
            return error.localizedDescription
        }
    }
}
