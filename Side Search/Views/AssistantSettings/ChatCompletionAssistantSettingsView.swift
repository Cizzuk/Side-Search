//
//  ChatCompletionAssistantSettingsView.swift
//  Side Search
//
//  Created by Cizzuk on 2026/12/26.
//

import SwiftUI

struct ChatCompletionAssistantSettingsView: View {
    @State private var assistantModel = ChatCompletionAssistantModel.load()
    @State private var apiKey: String = ChatCompletionAssistantModel.loadAPIKey()

    var body: some View {
        Group {
            // Endpoint
            Section {
                TextField("URL", text: $assistantModel.endpoint, prompt: Text(verbatim: "https://api.example.com/v1"))
                    .disableAutocorrection(true)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .environment(\.layoutDirection, .leftToRight)
                    .submitLabel(.done)
            } header: {
                Text("Endpoint URL")
            }

            // API Key
            Section {
                SecureField("API Key", text: $apiKey)
                    .disableAutocorrection(true)
                    .keyboardType(.asciiCapable)
                    .textInputAutocapitalization(.never)
                    .environment(\.layoutDirection, .leftToRight)
                    .submitLabel(.done)
            } header: {
                Text("API Key")
            } footer: {
                Text("Enter the API key if the endpoint requires authentication. Leave it blank if not required.")
                    .padding(.bottom, 10)
            }

            // Model
            Section {
                TextField("Model", text: $assistantModel.model, prompt: Text(verbatim: "example-model"))
                    .disableAutocorrection(true)
                    .keyboardType(.asciiCapable)
                    .textInputAutocapitalization(.never)
                    .environment(\.layoutDirection, .leftToRight)
                    .submitLabel(.done)
            } header: {
                Text("Model")
            }
        }
        .onChange(of: assistantModel) {
            saveSettings()
        }
        .onChange(of: apiKey) {
            ChatCompletionAssistantModel.saveAPIKey(key: apiKey)
        }
        .onAppear {
            saveSettings()
        }
    }

    private func saveSettings() {
        assistantModel.save()
    }
}
