//
//  BoardGPTApp.swift
//  BoardGPT
//
//  Created by Yuliia Dronova on 21.11.26.
//

import SwiftUI

enum BoardAppearance: String, CaseIterable {
    case system, light, dark

    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

struct BoardAppearanceMenu: View {
    @AppStorage("boardAppearance") private var appearance = BoardAppearance.system

    var body: some View {
        Menu("Appearance", systemImage: "circle.lefthalf.filled") {
            Picker("Appearance", selection: $appearance) {
                ForEach(BoardAppearance.allCases, id: \.self) { choice in
                    Text(choice.rawValue.capitalized).tag(choice)
                }
            }
        }
    }
}

@main
struct BoardGPTApp: App {
    var body: some Scene {
        WindowGroup {
            WorkspaceView()
                .defaultAppStorage(appDefaults)
        }
    }

    private var appDefaults: UserDefaults {
        #if DEBUG
        if let namespace = ProcessInfo.processInfo.environment["BOARDGPT_INK_TEST_NAMESPACE"],
           let isolatedDefaults = UserDefaults(suiteName: "BoardGPTUITests." + namespace) {
            return isolatedDefaults
        }
        #endif
        return .standard
    }
}
