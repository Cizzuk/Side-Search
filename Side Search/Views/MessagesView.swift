//
//  MessagesView.swift
//  Side Search
//
//  Created by Cizzuk on 2026/02/06.
//

import SwiftUI
import Textual
import Translation

struct MessagesView: View {
    var message: AssistantMessage
    var openURL: (URL) -> Void
    var isThinking: Bool = false
    var isGenerating: Bool = false

    @Environment(\.accessibilityAssistiveAccessEnabled) private var isAssistiveAccessEnabled
    @Environment(\.accessibilityShowBorders) private var showBorders

    @ObservedObject private var userSettings = UserSettings.shared

    @State private var isCopied: Bool = false
    @State private var showTranslation: Bool = false

    func copyMessage() {
        UIPasteboard.general.string = message.content
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        isCopied = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            isCopied = false
        }
    }

    var body: some View {
        if message.from == .assistantThinking {
            ThinkingMessageView(content: message.content, isThinking: isThinking)
                .id(message.id)
        } else if message.from == .assistantToolCall {
            ToolCallMessageView(content: message.content)
                .id(message.id)
        } else {
            VStack(alignment: .leading) {
                HStack {
                    Text(message.from.displayName)
                        .font(.headline)
                    Spacer()

                    if !isAssistiveAccessEnabled {
                        HStack(spacing: 20) {
                            Button(action: { copyMessage() }) {
                                Label(
                                    "Copy Message to Clipboard",
                                    systemImage: isCopied ? "checkmark" : "document.on.document")
                            }
                            .disabled(isCopied)
                            .animation(.default, value: isCopied)

                            Button(action: { showTranslation = true }) {
                                Label("Translate Message", systemImage: "translate")
                            }
                        }
                        .labelStyle(.iconOnly)
                        .font(.caption)
                    }
                }
                .foregroundStyle(.secondary)

                Spacer(minLength: 15)

                if isGenerating || userSettings.disableMarkdownRendering {
                    VStack(alignment: .leading, spacing: 30) {
                        ForEach(Array(message.content.components(separatedBy: "\n\n").enumerated()), id: \.offset) { _, paragraph in
                            Text(paragraph)
                                .textSelection(.enabled)
                        }
                    }
                } else {
                    StructuredText(markdown: message.content, syntaxExtensions: [.math])
                        .textual.textSelection(.enabled)
                        .textual.structuredTextStyle(TextualSideStyle())
                        .environment(
                            \.openURL,
                            OpenURLAction { url in
                                openURL(url)
                                return .handled
                            })
                }

                // MARK: - Sources

                if !message.sources.isEmpty && !isAssistiveAccessEnabled {
                    Spacer(minLength: 15)

                    ForEach(message.sources, id: \.url) { source in
                        Button(action: { openURL(source.url) }) {
                            Label(source.title, systemImage: "link")
                                .font(.subheadline)
                                .underline(showBorders)
                                .padding(.vertical, 1)
                                .padding(.trailing, 20)
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.accent)
                        .contextMenu {
                            // Copy URL
                            Button(action: { UIPasteboard.general.string = source.url.absoluteString }) {
                                Label("Copy URL", systemImage: "document.on.document")
                            }

                            // Share URL
                            ShareLink(item: source.url) {
                                Label("Share URL", systemImage: "square.and.arrow.up")
                            }

                            // Default Browser
                            Button(action: { UIApplication.shared.open(source.url) }) {
                                Label("Open in Default App", systemImage: "arrow.up.forward.app")
                            }
                        }
                    }
                }
            }
            .id(message.id)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAction(named: "Copy Message to Clipboard") {
                copyMessage()
            }
            .translationPresentation(isPresented: $showTranslation, text: message.content)
        }
    }
}

struct ThinkingMessageView: View {
    var content: String
    var isThinking: Bool

    @State private var isExpanded = false

    var body: some View {
        Button(action: {
            UIImpactFeedbackGenerator(style: .soft).impactOccurred()
            withAnimation(.smooth(duration: 0.3)) {
                isExpanded.toggle()
            }
        }) {
            VStack(alignment: .leading) {
                HStack {
                    if isThinking {
                        ProgressView()
                            .progressViewStyle(CircularProgressViewStyle())
                        Text("Thinking...")
                            .font(.caption)
                    } else {
                        Text("Thought")
                            .font(.caption)
                    }

                    if !content.isEmpty {
                        Image(systemName: isExpanded ? "chevron.down" : "chevron.forward")
                            .font(.caption)
                    }
                }
                .foregroundStyle(.secondary)

                if !content.isEmpty && (isExpanded || isThinking) {
                    Spacer(minLength: 15)

                    Group {
                        if isExpanded {
                            VStack(alignment: .leading, spacing: 20) {
                                ForEach(Array(content.components(separatedBy: "\n\n").enumerated()), id: \.offset) { _, paragraph in
                                    Text(paragraph)
                                        .contextMenu {
                                            Button(action: {
                                                UIPasteboard.general.string = paragraph
                                            }) {
                                                Label("Copy", systemImage: "document.on.document")
                                            }
                                        }
                                }
                            }
                        } else {
                            Text(content.replacingOccurrences(of: "\n", with: " "))
                                .truncationMode(.head)
                                .lineLimit(1)
                        }
                    }
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity, alignment: .leading)
        .onChange(of: isThinking) {
            if !isThinking {
                isExpanded = false
            }
        }
    }
}

struct ToolCallMessageView: View {
    var content: String

    var body: some View {
        HStack(alignment: .top) {
            Text("Tool Call")
            Text(content)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
