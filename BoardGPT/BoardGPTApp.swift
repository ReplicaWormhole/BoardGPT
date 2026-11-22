//
//  BoardGPTApp.swift
//  BoardGPT
//
//  Created by Yuliia Dronova on 21.11.26.
//

import SwiftUI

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
