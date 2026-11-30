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
    @Test func nestedActivityMovesTheRootChatAboveOlderChats() {
        let chats = [
            BridgeChat(id: "older", title: "Older", parentId: nil, lastActivity: 100),
            BridgeChat(id: "root", title: "Root", parentId: nil),
            BridgeChat(id: "child", title: "Child", parentId: "root"),
            BridgeChat(id: "leaf", title: "Leaf", parentId: "child", lastActivity: 200)
        ]
        #expect(BridgeChat.orderedByActivity(chats).filter { $0.parentId == nil }.map(\.id) == ["root", "older"])
    }

    @Test func fileLinksAreLimitedToVisibleProjectRelativePaths() {
        let pdf = ProjectFileLink("./notes/a%20b.pdf#page=2")
        #expect(pdf?.path == "notes/a b.pdf")
        #expect(pdf?.page == 2)
        #expect(ProjectFileLink("src/file.swift#L12-L15")?.line == 12)
        for invalid in ["/etc/passwd", "../file", "notes/%2e%2e/file", "https://example.com/file", "notes/.hidden", "notes/%00"] {
            #expect(ProjectFileLink(invalid) == nil)
        }
    }

    @Test func savedImagesSurviveReopeningAndStayScopedToThePairing() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: base) }
        let store = SavedChatImages(pairing: "one", base: base)
        let bytes = Data("sample image bytes".utf8)
        try store.save(bytes, project: "p", chat: "c", message: "m")
        #expect(SavedChatImages(pairing: "one", base: base).image(project: "p", chat: "c", message: "m") == bytes)
        #expect(SavedChatImages(pairing: "two", base: base).image(project: "p", chat: "c", message: "m") == nil)
        try store.removeAll()
        #expect(store.image(project: "p", chat: "c", message: "m") == nil)
    }

    @Test func liveControlsDecodeQueuedMessagesAndPendingPermissions() throws {
        let fixture = try #require(Bundle(for: FixtureOwner.self).url(forResource: "BridgeLiveFixture", withExtension: "json"))
        let json = try Data(contentsOf: fixture)
        let conversation = try JSONDecoder().decode(BridgeConversation.self, from: json)
        let queued = try #require(conversation.runs.first { $0.queueNext == true })
        #expect(queued.status == .queued)
        #expect(conversation.messages.first { $0.id == queued.questionId }?.source == "Then explain the residual.")
        #expect(conversation.runs.first?.steering?.first?.text == "Use the smaller example.")
        #expect(conversation.pendingRequests?.questions.first?.canAnswer == false)
        #expect(conversation.pendingRequests?.approvals.first?.canDecline == true)

        let payload = try JSONEncoder().encode(BridgePrompt(source: "Follow up", queueNext: true))
        let fields = try #require(JSONSerialization.jsonObject(with: payload) as? [String: Any])
        #expect(fields["queueNext"] as? Bool == true)
        let legacyPayload = try JSONEncoder().encode(BridgePrompt(source: "Send"))
        let legacyFields = try #require(JSONSerialization.jsonObject(with: legacyPayload) as? [String: Any])
        #expect(legacyFields["queueNext"] == nil)
    }

    private final class FixtureOwner {}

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

    @Test func clippingInkPreservesItsTransformAndPreviouslyCroppedEdges() throws {
        let points = [CGPoint(x: 0, y: 10), CGPoint(x: 50, y: 10), CGPoint(x: 100, y: 10)]
            .enumerated().map { index, location in
                PKStrokePoint(location: location, timeOffset: Double(index) / 10,
                              size: CGSize(width: 6, height: 6), opacity: 1, force: 1, azimuth: 0, altitude: 1)
            }
        let stroke = PKStroke(ink: PKInk(.pen, color: .black),
                              path: PKStrokePath(controlPoints: points, creationDate: .now),
                              transform: CGAffineTransform(translationX: 100, y: 30),
                              mask: nil, randomSeed: 42)
        let crop = CGRect(x: 120, y: 20, width: 50, height: 40)
        let clipped = try #require(stroke.clipped(to: crop))
        #expect(clipped.transform == stroke.transform)
        #expect(clipped.randomSeed == stroke.randomSeed)
        #expect(clipped.renderBounds.minX >= crop.minX - 1)
        #expect(clipped.renderBounds.maxX <= crop.maxX + 1)

        let reopened = try PKDrawing(data: PKDrawing(strokes: [clipped]).dataRepresentation()).strokes[0]
        let croppedAgain = try #require(reopened.clipped(to: CGRect(x: 115, y: 20, width: 30, height: 40)))
        #expect(croppedAgain.renderBounds.minX >= crop.minX - 1)
        #expect(croppedAgain.renderBounds.maxX <= 146)
        #expect(reopened.clipped(to: CGRect(x: 180, y: 20, width: 10, height: 40)) == nil)

        let diagonal = PKDrawing(strokes: [stroke])
            .transformed(using: CGAffineTransform(rotationAngle: .pi / 4)).strokes[0]
        let emptyCorner = CGRect(x: diagonal.renderBounds.minX, y: diagonal.renderBounds.maxY - 10,
                                 width: 10, height: 10)
        #expect(diagonal.clipped(to: emptyCorner) == nil)

        let lasso = CGMutablePath()
        lasso.addLines(between: [
            CGPoint(x: 100, y: 20), CGPoint(x: 220, y: 20), CGPoint(x: 220, y: 30),
            CGPoint(x: 125, y: 30), CGPoint(x: 125, y: 80), CGPoint(x: 100, y: 80),
        ])
        lasso.closeSubpath()
        #expect(stroke.clipped(to: lasso) != nil)
        let inCutout = PKDrawing(strokes: [stroke])
            .transformed(using: CGAffineTransform(translationX: 35, y: 10)).strokes[0]
        #expect(lasso.boundingBoxOfPath.intersects(inCutout.renderBounds))
        #expect(inCutout.clipped(to: lasso) == nil)
    }

    @Test func example() async throws {
        // Write your test here and use APIs like `#expect(...)` to check expected conditions.
    }

}
