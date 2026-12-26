//
//  MainView.swift
//  Side Search
//
//  Created by Cizzuk on 2025/12/24.
//

import SafariServices
import Speech
import SwiftUI
import TemporaryScreenCurtain

struct MainView: View {
    @Environment(\.horizontalSizeClass) var horizontalSizeClass
    @Environment(\.scenePhase) var scenePhase

    @StateObject var vm = MainViewModel()
    @StateObject var userSettings = UserSettings.shared

    @State var showClearInAppBrowserDataAlert = false
    @State var showAssistantUnavailableAlert = false
    @State var assistantUnavailableReason: LocalizedStringResource = ""

    @Namespace var ns_assistantView
    let id_activateAssistantButton = "activateAssistantButton"

    @ViewBuilder
    func AssistantListRow(type: AssistantType) -> some View {
        let isSelected = userSettings.currentAssistant == type
        let isFocusedAndRegular = horizontalSizeClass == .regular && isSelected && vm.path == .assistantSettings
        HStack(alignment: .center) {
            Label {
                Text(type.displayName)
                    .bold(isSelected)
                    .padding(.vertical, 10)
            } icon: {
                if isFocusedAndRegular {
                    type.DescriptionProviderType.assistantImage
                } else {
                    type.DescriptionProviderType.assistantImage
                        .foregroundStyle(type.DescriptionProviderType.assistantShapeStyle)
                }
            }
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            .accessibilityHint(type.DescriptionProviderType.assistantDescription)

            Spacer()

            if isSelected {
                if isFocusedAndRegular {
                    Image(systemName: "checkmark")
                        .bold()
                } else {
                    Image(systemName: "checkmark")
                        .bold()
                        .foregroundStyle(Color.accent)
                }
            }
        }
    }

    var body: some View {
        NavigationSplitView(columnVisibility: .constant(.doubleColumn)) {
            List(selection: $vm.path) {
                Section {
                    NavigationLink(value: MainViewModel.Route.chatHistory) {
                        Label("Chat History", systemImage: "clock")
                    }
                    NavigationLink(value: MainViewModel.Route.help) {
                        Label("Help", systemImage: "questionmark.circle")
                    }
                    if !DeclaredAgeRangeSupport.isAdult {
                        DeclaredAgeRangeSupport.DeclaredAgeRangeRecheckButton()
                    }
                }

                Section("Assistants") {
                    ForEach(AssistantType.allCases, id: \.self) { type in
                        if userSettings.currentAssistant == type && vm.path == .assistantSettings {
                            NavigationLink(value: MainViewModel.Route.assistantSettings) {
                                AssistantListRow(type: type)
                            }
                        } else {
                            Button {
                                userSettings.currentAssistant = type
                                vm.path = .assistantSettings
                            } label: {
                                AssistantListRow(type: type)
                            }
                        }
                    }
                }
                .navigationLinkIndicatorVisibility(.hidden)

                Section {
                    NavigationLink(value: MainViewModel.Route.about) {
                        Label("About", systemImage: "info.circle")
                    }
                    if UIApplication.shared.supportsAlternateIcons {
                        NavigationLink(value: MainViewModel.Route.changeIcon) {
                            Label("Change App Icon", systemImage: "app.dashed")
                        }
                    }
                }
            }
            .navigationTitle("Side Search")
            .navigationBarTitleDisplayMode(.large)
        } detail: {
            switch vm.path {
            case .assistantSettings: AssistantSettings()
            case .help: HelpView()
            case .chatHistory: ChatHistoryView()
            case .about: AboutView()
            case .changeIcon: ChangeIconView()
            case .none: EmptyView()
            }
        }
        .navigationSplitViewStyle(.balanced)
        // MARK: - Events
        .onReceive(NotificationCenter.default.publisher(for: .assistantDidActivate)) { _ in
            showClearInAppBrowserDataAlert = false
            vm.activateAssistant()
        }
        .onChange(of: scenePhase) { vm.onChange(scenePhase: scenePhase) }
        .accessibilityAction(.magicTap) {
            NotificationCenter.default.post(name: .assistantDidActivate, object: nil)
        }
        // MARK: - Sheets
        .fullScreenCover(isPresented: $vm.showAssistant) {
            NavigationStack { AssistantView() }
                .navigationTransition(
                    .zoom(
                        sourceID: id_activateAssistantButton,
                        in: ns_assistantView
                    ))
        }
        .fullScreenCover(isPresented: $vm.showSafariView) {
            if let url = vm.safariViewURL {
                SafariView(url: url)
                    .ignoresSafeArea()
            }
        }
        .requestDeclaredAgeRangeIfNeeded()
        .temporaryScreenCurtain(isPresented: $vm.showTmpCurtain)
    }
}
