//
//  BoardGPTApp.swift
//  BoardGPT
//
//  Created by Yuliia Dronova on 21.11.26.
//

import SwiftUI

enum BoardPalette {
    static let canvasUI = adaptive(light: 0xf8f8f6, dark: 0x15181d)
    static let paperLineUI = adaptive(light: 0xdde1e7, dark: 0x222834)
    static let canvas = Color(uiColor: canvasUI)
    static let sidebar = Color(uiColor: adaptive(light: 0xeff1f4, dark: 0x1c2027))
    static let panel = Color(uiColor: adaptive(light: 0xfdfdfc, dark: 0x232832))
    static let selected = Color(uiColor: adaptive(light: 0xdde6f4, dark: 0x29374a))
    static let edge = Color(uiColor: adaptive(light: 0xd9dfe8, dark: 0x343b48))
    static let text = Color(uiColor: adaptive(light: 0x242932, dark: 0xe9e7e2))
    static let control = Color(uiColor: adaptive(light: 0x525d70, dark: 0xb7bfcd))
    static let accent = Color(uiColor: adaptive(light: 0x365985, dark: 0x9db4ef))

    private static func adaptive(light: Int, dark: Int) -> UIColor {
        UIColor { traits in
            let value = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat((value >> 16) & 255) / 255,
                           green: CGFloat((value >> 8) & 255) / 255,
                           blue: CGFloat(value & 255) / 255, alpha: 1)
        }
    }
}

extension View {
    func boardPanel<S: InsettableShape>(in shape: S) -> some View {
        background(BoardPalette.panel.opacity(0.96), in: shape)
            .overlay { shape.strokeBorder(BoardPalette.edge).allowsHitTesting(false) }
            .shadow(color: .black.opacity(0.20), radius: 10, y: 4)
    }
}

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
