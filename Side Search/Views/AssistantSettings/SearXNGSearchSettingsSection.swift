//
//  SearXNGSearchSettingsSection.swift
//  Side Search
//
//  Created by Cizzuk on 2026/12/26.
//

import SwiftUI

struct SearXNGSearchSettingsSection: View {
    @Binding var isEnabled: Bool
    @ObservedObject private var userSettings = UserSettings.shared
    @State private var bearerToken = SearXNGSupport.loadBearerToken()

    var body: some View {
        Section {
            Toggle("Allow Search with SearXNG", isOn: $isEnabled)
                .tint(.dropblue)

            if isEnabled {
                TextField("URL", text: $userSettings.searXNGAddress, prompt: Text(verbatim: "https://searx.example.org"))
                    .disableAutocorrection(true)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .environment(\.layoutDirection, .leftToRight)
                    .submitLabel(.done)

                SecureField("Bearer Token", text: $bearerToken)
                    .disableAutocorrection(true)
                    .keyboardType(.asciiCapable)
                    .textInputAutocapitalization(.never)
                    .environment(\.layoutDirection, .leftToRight)
                    .submitLabel(.done)
                    .onChange(of: bearerToken) {
                        SearXNGSupport.saveBearerToken(bearerToken)
                    }
            }
        } header: {
            Text("SearXNG")
        } footer: {
            Text("The SearXNG instance must allow JSON search results. Leave the Bearer Token blank if it is not required.")
                .padding(.bottom, 10)
        }
    }
}
