//
//  BoardGPTTests.swift
//  BoardGPTTests
//
//  Created by Yuliia Dronova on 21.11.26.
//

import Foundation
import PencilKit
import Testing
@testable import BoardGPT

struct BoardGPTTests {
    @Test func composerIncludesAnExcerptForLargeTextFiles() throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension("txt")
        defer { try? FileManager.default.removeItem(at: path) }
        try String(repeating: "a", count: 9_000).write(to: path, atomically: true, encoding: .utf8)
        guard case .document(let document) = try ComposerDocument.read(path) else {
            Issue.record("Expected a text attachment.")
            return
        }
        #expect(document.name == path.lastPathComponent)
        #expect(document.isExcerpt)
        #expect(document.text.utf16.count == 8_000)
    }

    @Test func drawingStyleAppliesSelectedWidthAndOpacity() throws {
        let style = ChatInkStyle(tool: .crayon, tip: .variable, size: .fine, color: 0x2477DB, opacity: 0.35)
        let tool = try #require(style.makeTool() as? PKInkingTool)
        #expect(tool.inkType == .crayon)
        #expect(tool.width == ChatInkSize.fine.width(for: .crayon))
        #expect(abs(tool.color.cgColor.alpha - 0.35) < 0.001)
    }

    @Test func eraserModeAndSizeAreAppliedToPencilKit() throws {
        var style = ChatInkStyle(tool: .eraser, tip: .variable, size: .medium, color: 0, opacity: 1)
        let whole = try #require(style.makeTool() as? PKEraserTool)
        #expect(whole.eraserType == .vector)
        style.eraserMode = .partial
        style.eraserSize = .small
        let small = try #require(style.makeTool() as? PKEraserTool)
        style.eraserSize = .medium
        let medium = try #require(style.makeTool() as? PKEraserTool)
        style.eraserSize = .large
        let large = try #require(style.makeTool() as? PKEraserTool)
        #expect(small.eraserType == .fixedWidthBitmap)
        #expect(medium.width > small.width)
        #expect(large.width > medium.width)
    }

    @Test func example() async throws {
        // Write your test here and use APIs like `#expect(...)` to check expected conditions.
    }

}
