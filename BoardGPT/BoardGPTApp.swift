//
//  BoardGPTApp.swift
//  BoardGPT
//
//  Created by Yuliia Dronova on 21.11.26.
//

import SwiftUI

enum BoardPalette {
    static let canvasUI = adaptive(light: 0xf3f5ed, dark: 0x18292c)
    static let paperLineUI = adaptive(light: 0xd5dfd4, dark: 0x2a3f41)
    static let canvas = Color(uiColor: canvasUI)
    static let sidebar = Color(uiColor: adaptive(light: 0xe4ebe4, dark: 0x203235))
    static let panel = Color(uiColor: adaptive(light: 0xfbfaf3, dark: 0x2a3c40))
    static let panelWash = Color(uiColor: adaptive(light: 0xedf2eb, dark: 0x34464b))
    static let selected = Color(uiColor: adaptive(light: 0xe8dfec, dark: 0x493d54))
    static let edge = Color(uiColor: adaptive(light: 0xcbd6cc, dark: 0x485c5d))
    static let text = Color(uiColor: adaptive(light: 0x26352f, dark: 0xeaece3))
    static let control = Color(uiColor: adaptive(light: 0x4b6057, dark: 0xb9c9c4))
    static let accent = Color(uiColor: adaptive(light: 0x694c79, dark: 0xd0b9e3))
    static let inkSelection = rgb(0x9274a0)
    static let inkCrop = rgb(0xae7849)

    private static func adaptive(light: Int, dark: Int) -> UIColor {
        UIColor { traits in
            rgb(traits.userInterfaceStyle == .dark ? dark : light)
        }
    }

    private static func rgb(_ value: Int) -> UIColor {
        UIColor(red: CGFloat((value >> 16) & 255) / 255,
                green: CGFloat((value >> 8) & 255) / 255,
                blue: CGFloat(value & 255) / 255, alpha: 1)
    }
}

extension View {
    func boardPanel<S: InsettableShape>(in shape: S) -> some View {
        background(
            LinearGradient(colors: [BoardPalette.panel, BoardPalette.panelWash],
                           startPoint: .topLeading, endPoint: .bottomTrailing).opacity(0.96),
            in: shape
        )
            .overlay { shape.strokeBorder(BoardPalette.edge).allowsHitTesting(false) }
            .shadow(color: .black.opacity(0.15), radius: 10, y: 4)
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
