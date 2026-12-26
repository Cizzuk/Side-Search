//
//  DeclaredAgeRangeSupport.swift
//  Side Search
//
//  Created by Cizzuk on 2026/12/26.
//

import Combine
import SwiftUI

#if canImport(DeclaredAgeRange) && !os(visionOS)
    import DeclaredAgeRange
#endif

enum DeclaredAgeRangeSupport {
    static var isAdult: Bool {
        let defaults = UserDefaults.standard

        if let lowerBound = defaults.object(forKey: "ageRange.lowerBound") as? Int {
            return lowerBound >= 18
        }

        if let upperBound = defaults.object(forKey: "ageRange.upperBound") as? Int {
            return upperBound >= 18
        }

        return true
    }

    struct DeclaredAgeRangeRecheckButton: View {
        #if canImport(DeclaredAgeRange) && !os(visionOS)
            @Environment(\.requestAgeRange) private var requestAgeRange
        #endif

        var body: some View {
            #if canImport(DeclaredAgeRange) && !os(visionOS) && !os(visionOS)
                Button {
                    Task {
                        await requestAndStoreAgeRange(requestAgeRange, force: true)
                        UserSettings.shared.objectWillChange.send()
                    }
                } label: {
                    Label("Check Age Range", systemImage: "figure.child.and.lock")
                }
            #else
                EmptyView()
            #endif
        }
    }
}

extension View {
    func requestDeclaredAgeRangeIfNeeded() -> some View {
        #if canImport(DeclaredAgeRange) && !os(visionOS)
            if #available(iOS 26.2, *) {
                return AnyView(self.modifier(DeclaredAgeRangeRequestModifier()))
            } else {
                return AnyView(self)
            }
        #else
            return AnyView(self)
        #endif
    }
}

#if canImport(DeclaredAgeRange) && !os(visionOS)
    @available(iOS 26.2, *)
    private struct DeclaredAgeRangeRequestModifier: ViewModifier {
        @Environment(\.requestAgeRange) private var requestAgeRange

        func body(content: Content) -> some View {
            content.task {
                await requestAndStoreAgeRange(requestAgeRange, force: false)
                UserSettings.shared.objectWillChange.send()
            }
        }
    }

    @available(iOS 26.2, *)
    private func requestAndStoreAgeRange(
        _ requestAgeRange: DeclaredAgeRangeAction,
        force: Bool
    ) async {
        if !force,
            UserDefaults.standard.object(forKey: "ageRange.lowerBound") != nil
                || UserDefaults.standard.object(forKey: "ageRange.upperBound") != nil
                || UserDefaults.standard.object(forKey: "ageRange.declaration") != nil
        {
            return
        }

        do {
            guard try await AgeRangeService.shared.isEligibleForAgeFeatures else {
                if force {
                    UserDefaults.standard.removeObject(forKey: "ageRange.lowerBound")
                    UserDefaults.standard.removeObject(forKey: "ageRange.upperBound")
                    UserDefaults.standard.removeObject(forKey: "ageRange.declaration")
                }
                return
            }

            let response = try await requestAgeRange(ageGates: 13, 16, 18)
            switch response {
            case .sharing(let ageRange):
                if let lowerBound = ageRange.lowerBound {
                    UserDefaults.standard.set(lowerBound, forKey: "ageRange.lowerBound")
                } else {
                    UserDefaults.standard.removeObject(forKey: "ageRange.lowerBound")
                }
                if let upperBound = ageRange.upperBound {
                    UserDefaults.standard.set(upperBound, forKey: "ageRange.upperBound")
                } else {
                    UserDefaults.standard.removeObject(forKey: "ageRange.upperBound")
                }
                if let declaration = ageRange.ageRangeDeclaration {
                    UserDefaults.standard.set(String(describing: declaration), forKey: "ageRange.declaration")
                }
            case .declinedSharing:
                UserDefaults.standard.removeObject(forKey: "ageRange.lowerBound")
                UserDefaults.standard.removeObject(forKey: "ageRange.upperBound")
                UserDefaults.standard.set("declined", forKey: "ageRange.declaration")
            @unknown default:
                break
            }
        } catch {}
    }
#endif
