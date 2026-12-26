//
//  FetchToolSupport.swift
//  Side Search
//
//  Created by Cizzuk on 2026/12/26.
//

import Foundation

struct FetchToolSupport {
    static func fetchForTool(urlString: String, maxBytes: Int = 100_000) async -> String {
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
            let clipped = data.prefix(maxBytes)
            let text = String(decoding: clipped, as: UTF8.self)
            let body = data.count > maxBytes ? text + "\n\n[truncated]" : text

            if let statusCode = (response as? HTTPURLResponse)?.statusCode {
                return "HTTP \(statusCode)\n\n\(body)"
            }

            return body
        } catch {
            return error.localizedDescription
        }
    }
}
