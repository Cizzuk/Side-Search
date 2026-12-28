//
//  ChatCompletionsAssistantSettingsView.swift
//  Side Search
//
//  Created by Cizzuk on 2026/12/26.
//

import SwiftUI

struct ChatCompletionsAssistantSettingsView: View {
    private static let customModelTag = "net.cizzuk.sidesearch.__custom__"

    @State private var assistantModel = ChatCompletionsAssistantModel.load()
    @State private var bearerToken: String = ChatCompletionsAssistantModel.loadBearerToken()
    @State private var availableModels: [String] = ChatCompletionsAssistantModel.availableModels
    @State private var modelSelection: String = ""
    @State private var usesCustomModel = false
    @FocusState private var isEndpointFocused: Bool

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
                    .focused($isEndpointFocused)
                    .onSubmit {
                        isEndpointFocused = false
                    }
            } header: {
                Text("Endpoint URL")
            }
            .onChange(of: isEndpointFocused) {
                guard !isEndpointFocused else { return }
                Task { await updateAvailableModels() }
            }

            // Bearer Token
            Section {
                SecureField("Bearer Token", text: $bearerToken)
                    .disableAutocorrection(true)
                    .keyboardType(.asciiCapable)
                    .textInputAutocapitalization(.never)
                    .environment(\.layoutDirection, .leftToRight)
                    .submitLabel(.done)
            } header: {
                Text("Bearer Token")
            } footer: {
                Text("Enter the Bearer Token if the endpoint requires authentication. Leave it blank if not required.")
                    .padding(.bottom, 10)
            }
            .onChange(of: bearerToken) {
                ChatCompletionsAssistantModel.saveBearerToken(bearerToken)
                Task { await updateAvailableModels() }
            }

            // Model
            Section {
                Picker("Model", selection: $modelSelection) {
                    Text("Select a model").tag("")
                    ForEach(availableModels, id: \.self) { model in
                        Text(model).tag(model)
                    }
                    if !usesCustomModel,
                        !assistantModel.model.isEmpty,
                        !availableModels.contains(assistantModel.model)
                    {
                        Text(assistantModel.model).tag(assistantModel.model)
                    }
                    Text("Custom").tag(Self.customModelTag)
                }

                if usesCustomModel {
                    TextField("Model", text: $assistantModel.model, prompt: Text(verbatim: "example-model"))
                        .disableAutocorrection(true)
                        .keyboardType(.asciiCapable)
                        .textInputAutocapitalization(.never)
                        .environment(\.layoutDirection, .leftToRight)
                        .submitLabel(.done)
                }

                Picker("Reasoning Effort", selection: $assistantModel.reasoningEffort) {
                    ForEach(ChatCompletionsAssistantModel.ReasoningEffort.allCases) { effort in
                        Text(effort.rawValue).tag(effort)
                    }
                }
            } header: {
                Text("Model")
            }

            SearXNGSearchSettingsSection(isEnabled: $assistantModel.searXNGSearch)

            Section {
                Toggle("Allow fetching Web Contents", isOn: $assistantModel.urlFetch)
                    .tint(.dropblue)
            }
        }
        .onChange(of: assistantModel) {
            saveSettings()
        }
        .onChange(of: modelSelection) {
            usesCustomModel = modelSelection == Self.customModelTag
            if !usesCustomModel {
                assistantModel.model = modelSelection
            }
        }
        .onAppear {
            saveSettings()
            modelSelection = assistantModel.model
            Task { await updateAvailableModels() }
        }
    }

    private func saveSettings() {
        assistantModel.save()
    }

    private func updateAvailableModels() async {
        saveSettings()
        ChatCompletionsAssistantModel.saveBearerToken(bearerToken)
        await ChatCompletionsAssistantModel.getModels()
        availableModels = ChatCompletionsAssistantModel.availableModels
        guard !usesCustomModel else { return }

        if assistantModel.model.isEmpty {
            modelSelection = ""
        } else if availableModels.contains(assistantModel.model) {
            modelSelection = assistantModel.model
        } else {
            modelSelection = Self.customModelTag
        }
    }
}
