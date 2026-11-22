//
//  BoardGPTTests.swift
//  BoardGPTTests
//
//  Created by Yuliia Dronova on 21.11.26.
//

import PencilKit
import Testing
@testable import BoardGPT

struct BoardGPTTests {
    @Test func drawingStyleAppliesSelectedWidthAndOpacity() throws {
        let style = ChatInkStyle(tool: .crayon, tip: .variable, size: .fine, color: 0x2477DB, opacity: 0.35)
        let tool = try #require(style.makeTool() as? PKInkingTool)
        #expect(tool.inkType == .crayon)
        #expect(tool.width == ChatInkSize.fine.width(for: .crayon))
        #expect(abs(tool.color.cgColor.alpha - 0.35) < 0.001)
    }

    @Test func example() async throws {
        // Write your test here and use APIs like `#expect(...)` to check expected conditions.
    }

}
