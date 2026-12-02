//
//  BoardGPTUITests.swift
//  BoardGPTUITests
//
//  Created by Yuliia Dronova on 21.11.26.
//

import XCTest

final class BoardGPTUITests: XCTestCase {

    override func setUpWithError() throws {
        // Put setup code here. This method is called before the invocation of each test method in the class.

        // In UI tests it is usually best to stop immediately when a failure occurs.
        continueAfterFailure = false

        // In UI tests it’s important to set the initial state - such as interface orientation - required for your tests before they run. The setUp method is a good place to do this.
    }

    override func tearDownWithError() throws {
        // Put teardown code here. This method is called after the invocation of each test method in the class.
    }

    @MainActor
    func testSampleConversationOpensWithoutAHost() throws {
        let app = XCUIApplication()
        app.launchEnvironment["BOARDGPT_INK_TEST_NAMESPACE"] = UUID().uuidString
        app.launch()

        app.buttons["Open sample conversation"].tap()

        XCTAssertTrue(app.navigationBars["Least squares"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["How do we derive the normal equations?"].waitForExistence(timeout: 8))

        let composer = app.descendants(matching: .any)["chat-composer"].firstMatch
        XCTAssertTrue(composer.exists)
        composer.tap()
        composer.typeText("Why are the terms equal?")
        app.buttons["Send"].tap()
        XCTAssertTrue(app.staticTexts["Why are the terms equal?"].waitForExistence(timeout: 8))
    }

    @MainActor
    func testChatRenameAndPageOverview() throws {
        let app = XCUIApplication()
        app.launchEnvironment["BOARDGPT_INK_TEST_NAMESPACE"] = UUID().uuidString
        app.launchArguments += ["--boardgpt-ui-sample", "--boardgpt-ink-test"]
        XCUIDevice.shared.orientation = .landscapeLeft
        app.launch()
        app.buttons["Open sample conversation"].tap()

        let titleBar = app.navigationBars["Least squares"]
        XCTAssertTrue(titleBar.waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["Rename chat"].exists)
        titleBar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let rename = app.buttons["Rename chat"]
        XCTAssertTrue(rename.waitForExistence(timeout: 5))
        rename.tap()
        let field = app.textFields["Chat title"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: "Least squares".count) + "Working notes")
        app.navigationBars["Rename chat"].buttons["Save"].tap()
        XCTAssertTrue(app.navigationBars["Working notes"].waitForExistence(timeout: 5))

        let overview = app.buttons["Page overview"]
        XCTAssertTrue(overview.exists)
        XCTAssertTrue(app.buttons["Add paper"].exists)
        app.buttons["Add paper"].tap()
        overview.tap()
        let first = app.buttons["Page 1"]
        XCTAssertTrue(first.waitForExistence(timeout: 8))
        first.tap()
        XCTAssertTrue(first.isSelected)
        let second = app.buttons["Page 2"]
        XCTAssertTrue(second.exists)
        second.tap()
        XCTAssertTrue(second.isSelected)
        let snapshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        snapshot.name = "BoardGPT page overview"
        snapshot.lifetime = .keepAlways
        add(snapshot)
        overview.tap()
        XCTAssertFalse(first.exists)

        app.buttons["Export PDF"].tap()
        let shareActions = app.descendants(matching: .any).matching(NSPredicate(
            format: "label IN %@", ["Working notes.pdf", "Save to Files", "AirDrop", "Copy"]
        )).firstMatch
        let sharePresented = shareActions.waitForExistence(timeout: 15)
        let shareSnapshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shareSnapshot.name = "BoardGPT PDF share sheet"
        shareSnapshot.lifetime = .keepAlways
        add(shareSnapshot)
        XCTAssertTrue(sharePresented, app.debugDescription)
    }

    @MainActor
    func testDrawingToolbarQuickControls() throws {
        let app = XCUIApplication()
        app.launchEnvironment["BOARDGPT_INK_TEST_NAMESPACE"] = UUID().uuidString
        app.launch()
        app.buttons["Open sample conversation"].tap()
        let draw = app.buttons["chat-ink-mode"]
        XCTAssertTrue(draw.waitForExistence(timeout: 8))
        draw.tap()

        let crayon = app.buttons["Crayon"]
        XCTAssertTrue(crayon.waitForExistence(timeout: 5))
        let fine = app.buttons["ink-width-1"]
        XCTAssertFalse(fine.exists)
        let handle = app.descendants(matching: .any)["ink-toolbar-handle"].firstMatch
        XCTAssertTrue(handle.exists)
        let closedFrame = crayon.frame
        if !crayon.isSelected { crayon.tap() }
        crayon.tap()
        XCTAssertTrue(crayon.isSelected)
        XCTAssertTrue(fine.exists)
        XCTAssertEqual(crayon.frame, closedFrame)
        fine.tap()
        XCTAssertTrue(fine.isSelected)
        let red = app.buttons["Red ink"]
        red.tap()
        XCTAssertTrue(red.isSelected)
        XCTAssertEqual(crayon.frame, closedFrame)

        let settings = app.buttons["Stroke settings"]
        settings.tap()
        let opacity = app.sliders["Opacity"]
        XCTAssertTrue(opacity.waitForExistence(timeout: 5))
        opacity.adjust(toNormalizedSliderPosition: 0.5)
        let opacityValue = opacity.value as? String
        XCTAssertNotNil(opacityValue)
        XCTAssertNotEqual(opacityValue, "100%")
        app.buttons["Done"].tap()
        XCTAssertTrue((settings.value as? String)?.contains(try XCTUnwrap(opacityValue)) == true)

        let finger = app.buttons["Draw with finger"]
        if !finger.isSelected { finger.tap() }
        let canvas = app.descendants(matching: .any)["chat-ink-canvas"].firstMatch
        XCTAssertEqual(canvas.value as? String, "0 strokes")
        let inkY: CGFloat = handle.frame.midY < canvas.frame.midY ? 0.75 : 0.25
        let start = canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: inkY))
        let end = canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: inkY))
        start.press(forDuration: 0.15, thenDragTo: end)
        XCTAssertEqual(canvas.value as? String, "1 strokes")

        let eraser = app.buttons["Eraser"]
        eraser.tap()
        XCTAssertFalse(settings.exists)
        app.buttons["Partial"].tap()
        XCTAssertTrue(app.buttons["Partial"].isSelected)
        let large = app.buttons["Large eraser"]
        XCTAssertTrue(large.exists)
        large.tap()
        XCTAssertTrue(large.isSelected)
        app.buttons["Whole stroke"].tap()
        let eraseStart = canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: inkY - 0.07))
        let eraseEnd = canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: inkY + 0.07))
        eraseStart.press(forDuration: 0.15, thenDragTo: eraseEnd)
        XCTAssertEqual(canvas.value as? String, "0 strokes")
        eraser.tap()
        XCTAssertFalse(large.exists)

        crayon.tap()
        crayon.tap()
        XCTAssertTrue(fine.isSelected)

        let initialY = handle.frame.midY
        let travel: CGFloat = initialY < canvas.frame.midY ? 140 : -140
        let origin = handle.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        origin.press(forDuration: 0.1, thenDragTo: origin.withOffset(CGVector(dx: 65, dy: travel)))
        XCTAssertGreaterThan(abs(handle.frame.midY - initialY), 70)

        app.buttons["Paper"].tap()
        app.buttons["Grid"].tap()
        let spacing = app.sliders["Paper spacing"]
        XCTAssertTrue(spacing.waitForExistence(timeout: 5))
        let previousSpacing = spacing.value as? String
        spacing.adjust(toNormalizedSliderPosition: 0.75)
        XCTAssertNotEqual(spacing.value as? String, previousSpacing)
        app.buttons["Done"].tap()
    }

    @MainActor
    func testDrawingToolbarDocksOnEveryEdge() {
        let app = XCUIApplication()
        app.launchEnvironment["BOARDGPT_INK_TEST_NAMESPACE"] = UUID().uuidString
        app.launchArguments.append("--boardgpt-ui-sample")
        app.launch()
        app.buttons["Open sample conversation"].tap()
        let draw = app.buttons["chat-ink-mode"]
        XCTAssertTrue(draw.waitForExistence(timeout: 8))
        draw.tap()

        let handle = app.descendants(matching: .any)["ink-toolbar-handle"].firstMatch
        let pen = app.buttons["Pen"]
        let pencil = app.buttons["Pencil"]
        XCTAssertTrue(handle.waitForExistence(timeout: 5))
        let canvas = app.descendants(matching: .any)["chat-ink-canvas"].firstMatch
        let edges: [(target: CGVector, vertical: Bool)] = [
            (CGVector(dx: 0.025, dy: 0.5), true),
            (CGVector(dx: 0.975, dy: 0.5), true),
            (CGVector(dx: 0.5, dy: 0.97), false),
            (CGVector(dx: 0.5, dy: 0.03), false),
        ]

        for (target, vertical) in edges {
            let grip = handle.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            grip.press(forDuration: 0.1, thenDragTo: canvas.coordinate(withNormalizedOffset: target))
            if vertical {
                let expectedX = target.dx < 0.5 ? canvas.frame.minX : canvas.frame.maxX
                XCTAssertEqual(pen.frame.midX, pencil.frame.midX, accuracy: 2)
                XCTAssertEqual(pen.frame.midX, expectedX, accuracy: 40)
            } else {
                let expectedY = target.dy < 0.5 ? canvas.frame.minY : canvas.frame.maxY
                XCTAssertEqual(pen.frame.midY, pencil.frame.midY, accuracy: 2)
                XCTAssertEqual(pen.frame.midY, expectedY, accuracy: 40)
            }

            let penFrame = pen.frame
            if !pen.isSelected { pen.tap() }
            pen.tap()
            let red = app.buttons["Red ink"]
            XCTAssertTrue(red.exists)
            let blue = app.buttons["Blue ink"]
            XCTAssertTrue(blue.exists)
            if vertical {
                XCTAssertEqual(red.frame.midX, blue.frame.midX, accuracy: 2)
                XCTAssertGreaterThan(red.frame.midY, blue.frame.midY)
                XCTAssertEqual(red.frame.midX, pen.frame.midX + (target.dx < 0.5 ? 49 : -49), accuracy: 3)
            } else {
                XCTAssertEqual(red.frame.midY, blue.frame.midY, accuracy: 2)
                XCTAssertGreaterThan(red.frame.midX, blue.frame.midX)
            }
            red.tap()
            XCTAssertTrue(red.isSelected)
            XCTAssertEqual(pen.frame, penFrame)
            pen.tap()
            XCTAssertFalse(red.exists)
        }

        XCTAssertEqual(canvas.value as? String, "0 strokes")
    }

    @MainActor
    func testNotebookTextCanBePlacedMovedAndUsedInTheDraft() {
        let app = XCUIApplication()
        app.launchArguments.append("--boardgpt-ui-sample")
        app.launchEnvironment["BOARDGPT_INK_TEST_NAMESPACE"] = UUID().uuidString
        XCUIDevice.shared.orientation = .landscapeLeft
        app.launch()
        app.buttons["Open sample conversation"].tap()

        let timeline = app.webViews.firstMatch
        XCTAssertTrue(timeline.staticTexts["How do we derive the normal equations?"].waitForExistence(timeout: 10))
        app.buttons["chat-ink-mode"].tap()
        app.buttons["Text"].tap()
        timeline.coordinate(withNormalizedOffset: CGVector(dx: 0.30, dy: 0.48)).tap()
        let source = timeline.textViews["Note source"]
        XCTAssertTrue(source.waitForExistence(timeout: 6))
        let noteSource = "Check the notebook proof\n" + #"\(x^2\)"#
        let initialWidth = source.frame.width
        XCTAssertGreaterThan(initialWidth, 420)
        let composer = app.descendants(matching: .any)["chat-composer"].firstMatch
        XCTAssertTrue(composer.waitForNonExistence(timeout: 5))
        let firstLineHeight = source.frame.height
        source.typeText(noteSource)
        let written = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", noteSource), object: source)
        XCTAssertEqual(XCTWaiter.wait(for: [written], timeout: 5), .completed, "Editor contains \(source.value ?? "no text")")
        XCTAssertGreaterThan(source.frame.height, firstLineHeight + 10)
        timeline.buttons["Done"].tap()
        XCTAssertTrue(source.waitForNonExistence(timeout: 5))
        XCTAssertTrue(composer.waitForExistence(timeout: 5))
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5))
        app.buttons["Select"].tap()

        let move = timeline.buttons["Move note"]
        XCTAssertTrue(move.waitForExistence(timeout: 5))
        let original = move.frame
        let start = move.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.15, thenDragTo: start.withOffset(CGVector(dx: 60, dy: 40)))
        XCTAssertGreaterThan(move.frame.midX, original.midX + 30)
        XCTAssertGreaterThan(move.frame.midY, original.midY + 20)
        let beforeBodyDrag = move.frame
        let viewOrigin = timeline.coordinate(withNormalizedOffset: .zero)
        let body = viewOrigin.withOffset(CGVector(dx: beforeBodyDrag.midX - timeline.frame.minX,
                                                  dy: beforeBodyDrag.minY - timeline.frame.minY - 18))
        body.press(forDuration: 0.02, thenDragTo: body.withOffset(CGVector(dx: 52, dy: 28)))
        XCTAssertGreaterThan(move.frame.midX, beforeBodyDrag.midX + 26)
        XCTAssertGreaterThan(move.frame.midY, beforeBodyDrag.midY + 14)
        let resize = timeline.buttons["Resize note"]
        let beforeResize = resize.frame.midX
        let noteLeft = move.frame.minX
        let resizeStart = resize.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        resizeStart.press(forDuration: 0.15, thenDragTo: resizeStart.withOffset(CGVector(dx: -165, dy: 0)))
        XCTAssertLessThan(resize.frame.midX, beforeResize - 120)
        XCTAssertEqual(move.frame.minX, noteLeft, accuracy: 3)
        let reply = timeline.buttons["Move reply"].firstMatch
        XCTAssertTrue(reply.exists)
        let replyX = reply.frame.midX
        let replyStart = reply.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        replyStart.press(forDuration: 0.15, thenDragTo: replyStart.withOffset(CGVector(dx: -60, dy: 25)))
        XCTAssertLessThan(reply.frame.midX, replyX - 30)
        timeline.buttons["Ask about note"].tap()
        XCTAssertTrue(app.buttons["Quoted passage"].waitForExistence(timeout: 5))

        app.terminate()
        app.launch()
        app.buttons["Open sample conversation"].tap()
        XCTAssertTrue(timeline.staticTexts["How do we derive the normal equations?"].waitForExistence(timeout: 8))
        app.buttons["chat-ink-mode"].tap()
        if !app.buttons["Select"].isSelected { app.buttons["Select"].tap() }
        let edit = timeline.buttons["Edit note"]
        XCTAssertTrue(edit.waitForExistence(timeout: 5))
        edit.tap()
        XCTAssertEqual(source.value as? String, noteSource)
        XCTAssertLessThan(source.frame.width, initialWidth - 120)
    }

    @MainActor
    func testChatCanPinchZoom() {
        let app = XCUIApplication()
        app.launchArguments.append("--boardgpt-ui-sample")
        app.launchEnvironment["BOARDGPT_INK_TEST_NAMESPACE"] = UUID().uuidString
        XCUIDevice.shared.orientation = .landscapeLeft
        app.launch()
        app.buttons["Open sample conversation"].tap()

        let message = app.webViews.staticTexts["How do we derive the normal equations?"]
        XCTAssertTrue(message.waitForExistence(timeout: 10))
        let mode = app.buttons["chat-ink-mode"]
        app.buttons["Appearance"].tap()
        app.buttons["Dark"].tap()
        mode.tap()
        let canvas = app.descendants(matching: .any)["chat-ink-canvas"].firstMatch
        XCTAssertTrue(canvas.waitForExistence(timeout: 5))
        app.buttons["Paper"].tap()
        app.buttons["Grid"].tap()
        app.buttons["Done"].tap()
        let originalWidth = message.frame.width
        canvas.pinch(withScale: 1.5, velocity: 1)
        XCTAssertGreaterThan(message.frame.width, originalWidth * 1.2)
        canvas.pinch(withScale: 0.5, velocity: -1)
        XCTAssertLessThan(message.frame.width, originalWidth * 0.9)
        XCTAssertEqual(canvas.frame.width, app.webViews.firstMatch.frame.width, accuracy: 3)

        let composer = app.descendants(matching: .any)["chat-composer"].firstMatch
        XCTAssertGreaterThan(canvas.frame.maxY, composer.frame.maxY + 40)
        let finger = app.buttons["Draw with finger"]
        if !finger.isSelected { finger.tap() }
        let start = canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.93))
        let end = canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.93))
        start.press(forDuration: 0.15, thenDragTo: end)
        XCTAssertEqual(canvas.value as? String, "1 strokes")
        keepScreenshot("Zoomed-out grid and floating composer")
    }

    @MainActor
    func testChatPaperCanGrow() {
        let app = XCUIApplication()
        app.launchEnvironment["BOARDGPT_INK_TEST_NAMESPACE"] = UUID().uuidString
        app.launch()
        app.buttons["Open sample conversation"].tap()
        let mode = app.buttons["chat-ink-mode"]
        XCTAssertTrue(mode.waitForExistence(timeout: 10))
        mode.tap()
        let canvas = app.descendants(matching: .any)["chat-ink-canvas"].firstMatch
        XCTAssertTrue(canvas.waitForExistence(timeout: 5))
        let message = app.webViews.staticTexts["How do we derive the normal equations?"]
        XCTAssertTrue(message.waitForExistence(timeout: 5))
        app.buttons["Add paper"].tap()
        XCTAssertLessThan(message.frame.maxY, canvas.frame.minY)

        let finger = app.buttons["Draw with finger"]
        if !finger.isSelected { finger.tap() }
        let start = canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.4))
        let end = canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.4))
        start.press(forDuration: 0.15, thenDragTo: end)
        XCTAssertEqual(canvas.value as? String, "1 strokes")

        app.terminate()
        app.launch()
        app.buttons["Open sample conversation"].tap()
        XCTAssertTrue(mode.waitForExistence(timeout: 10))
        mode.tap()
        XCTAssertEqual(canvas.value as? String, "1 strokes")
        canvas.swipeUp()
        XCTAssertLessThan(message.frame.maxY, canvas.frame.minY)
    }

    @MainActor
    func testComposerSendsSelectedModelAndThinkingLevel() throws {
        guard ProcessInfo.processInfo.environment["BOARDGPT_SMOKE_COMPOSER"] == "1" else {
            throw XCTSkip("This check requires an isolated bridge with a composer fixture.")
        }
        let app = XCUIApplication()
        app.launchArguments.append("--boardgpt-live-smoke")
        app.launch()
        let project = app.buttons["project-composer_fixture"]
        XCTAssertTrue(project.waitForExistence(timeout: 12))
        project.tap()
        app.buttons["chat-composer_chat"].tap()
        let settings = app.buttons["composer-run-settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 8))
        settings.tap()
        let model = app.descendants(matching: .any)["composer-model"].firstMatch
        XCTAssertTrue(model.waitForExistence(timeout: 6))
        model.tap()
        XCTAssertFalse(app.buttons["ResOS default"].exists)
        app.buttons["Fixture Model"].tap()
        let thinking = app.descendants(matching: .any)["composer-thinking"].firstMatch
        XCTAssertTrue(thinking.waitForExistence(timeout: 5))
        thinking.tap()
        app.buttons["High"].tap()
        app.buttons["Done"].tap()
        app.buttons["composer-attach"].tap()
        XCTAssertTrue(app.buttons["Photos"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["Files"].exists)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.4)).tap()
        XCTAssertTrue(app.buttons["Photos"].waitForNonExistence(timeout: 4))
        let composer = app.descendants(matching: .any)["chat-composer"].firstMatch
        composer.tap()
        composer.typeText("Explain the fixture.")
        app.buttons["Send"].tap()
        XCTAssertTrue(app.webViews.staticTexts["Model and thinking settings received."].waitForExistence(timeout: 12))
    }

    @MainActor
    func testPersistentChatModesAndNativeActivityWithReconnection() throws {
        guard ProcessInfo.processInfo.environment["BOARDGPT_SMOKE_ACTIVITY"] == "1" else {
            throw XCTSkip("This check requires an isolated bridge with the run activity fixture.")
        }
        let app = XCUIApplication()
        app.launchArguments.append("--boardgpt-live-smoke")
        app.launch()
        let project = app.buttons["project-activity_fixture"]
        XCTAssertTrue(project.waitForExistence(timeout: 12))
        project.tap()
        let primary = app.buttons["chat-activity_chat"]
        let alternate = app.buttons["chat-activity_other"]
        XCTAssertTrue(primary.waitForExistence(timeout: 8))
        primary.tap()

        let mode = app.buttons["run-permissions"]
        XCTAssertTrue(mode.waitForExistence(timeout: 8))
        XCTAssertEqual(mode.label, "Agent")
        let settings = app.buttons["composer-run-settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 8))
        XCTAssertEqual(settings.label, "Baseline Model")
        settings.tap()
        let models = app.descendants(matching: .any)["composer-model"].firstMatch
        XCTAssertTrue(models.waitForExistence(timeout: 5))
        models.tap()
        XCTAssertFalse(app.buttons["ResOS default"].exists)
        app.buttons["Fixture Model"].tap()
        let done = app.buttons["Done"]
        done.tap()
        XCTAssertTrue(done.waitForNonExistence(timeout: 5))
        XCTAssertEqual(settings.label, "Fixture Model")
        let send = app.buttons["Send"]
        let restingSendY = send.frame.midY
        let composer = app.descendants(matching: .any)["chat-composer"].firstMatch
        composer.tap()
        composer.typeText("Rejected agent run")
        XCTAssertEqual(composer.value as? String, "Rejected agent run")
        XCTAssertTrue(send.isEnabled)
        let dismissKeyboard = app.keyboards.buttons["Hide keyboard"]
        if dismissKeyboard.exists {
            dismissKeyboard.tap()
            let composerSettled = NSPredicate { _, _ in abs(send.frame.midY - restingSendY) < 2 }
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: composerSettled, object: nil)],
                                          timeout: 6), .completed)
        }
        send.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(app.staticTexts["Fixture write denied"].waitForExistence(timeout: 16))
        XCTAssertEqual(composer.value as? String, "Rejected agent run")
        XCTAssertEqual(mode.label, "Agent")
        mode.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        app.buttons["Chat"].tap()
        XCTAssertEqual(mode.label, "Chat")
        send.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()

        XCTAssertTrue(app.staticTexts["Command started"].waitForExistence(timeout: 12))
        let reply = app.webViews.staticTexts["Stream resumed once."]
        XCTAssertFalse(reply.exists)
        app.buttons["Show run activity"].tap()
        XCTAssertTrue(app.staticTexts["Checking the fixture."].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Command finished"].waitForExistence(timeout: 15))
        XCTAssertTrue(reply.waitForExistence(timeout: 15))
        XCTAssertEqual(app.webViews.staticTexts.matching(identifier: "Stream resumed once.").count, 1)
        XCTAssertFalse(app.webViews.buttons["Context used"].exists)
        XCTAssertEqual(mode.label, "Chat")

        XCTAssertTrue(alternate.exists)
        alternate.tap()
        XCTAssertTrue(mode.waitForExistence(timeout: 8))
        XCTAssertEqual(mode.label, "Agent")
        primary.tap()
        XCTAssertTrue(mode.waitForExistence(timeout: 8))
        XCTAssertEqual(mode.label, "Chat")
        XCTAssertTrue(app.staticTexts["Run complete"].exists)
    }

    @MainActor
    func testWorkspaceSidebarTogglesWithoutLeavingChat() throws {
        guard ProcessInfo.processInfo.environment["BOARDGPT_SMOKE_SIDEBAR"] == "1" else {
            throw XCTSkip("This check requires an iPad and an isolated bridge with the sidebar fixture.")
        }
        let app = XCUIApplication()
        app.launchArguments.append("--boardgpt-live-smoke")
        app.launch()

        let project = app.buttons["project-sidebar_fixture"]
        XCTAssertTrue(project.waitForExistence(timeout: 12))
        project.tap()
        let chat = app.buttons["chat-sidebar_chat"]
        XCTAssertTrue(chat.waitForExistence(timeout: 8))
        let olderChat = app.buttons["chat-older_chat"]
        if olderChat.exists { XCTAssertLessThan(chat.frame.minY, olderChat.frame.minY) }
        chat.tap()
        let timeline = app.webViews.firstMatch
        XCTAssertTrue(timeline.waitForExistence(timeout: 8))
        let initialWidth = timeline.frame.width
        XCTAssertGreaterThan(initialWidth, 0)
        let composer = app.descendants(matching: .any)["chat-composer"].firstMatch
        composer.tap()
        composer.typeText("Unsent sidebar draft")

        let sidebar = app.buttons["workspace-sidebar-toggle"]
        XCTAssertEqual(app.buttons.matching(identifier: "workspace-sidebar-toggle").count, 1)
        XCTAssertTrue(sidebar.exists)
        XCTAssertEqual(sidebar.label, "Hide sidebar")
        sidebar.tap()
        XCTAssertEqual(sidebar.label, "Show sidebar")
        XCTAssertGreaterThan(timeline.frame.width, initialWidth + 100)
        XCTAssertEqual(composer.value as? String, "Unsent sidebar draft")
        let file = app.webViews.links["Open notes"]
        if file.exists {
            file.tap()
            XCTAssertTrue(app.navigationBars["notes.tex"].waitForExistence(timeout: 8))
            XCTAssertEqual(sidebar.label, "Show sidebar")
            sidebar.tap()
            XCTAssertEqual(sidebar.label, "Hide sidebar")
            sidebar.tap()
            app.buttons["Done"].tap()
            XCTAssertTrue(timeline.waitForExistence(timeout: 8))
            XCTAssertEqual(sidebar.label, "Show sidebar")
        }
        sidebar.tap()
        XCTAssertTrue(chat.isHittable)
        XCTAssertEqual(composer.value as? String, "Unsent sidebar draft")
    }

    @MainActor
    func testNotebookManagementMenus() throws {
        guard ProcessInfo.processInfo.environment["BOARDGPT_SMOKE_MANAGEMENT"] == "1" else {
            throw XCTSkip("This check requires an isolated bridge with disposable chats and projects.")
        }
        let app = XCUIApplication()
        app.launchArguments.append("--boardgpt-live-smoke")
        app.launch()

        let project = app.buttons["project-sidebar_fixture"]
        XCTAssertTrue(project.waitForExistence(timeout: 12))
        project.tap()
        let root = app.buttons["chat-sidebar_chat"]
        XCTAssertTrue(root.waitForExistence(timeout: 8))
        root.tap()
        root.press(forDuration: 1.2)
        let rename = app.buttons["Rename chat"].firstMatch
        XCTAssertTrue(rename.waitForExistence(timeout: 5))
        rename.tap()
        let field = app.textFields["Chat title"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: "Fixture chat".count) + "New fixture title")
        app.navigationBars["Rename chat"].buttons["Save"].tap()
        XCTAssertTrue(app.navigationBars["New fixture title"].waitForExistence(timeout: 8))
        XCTAssertEqual(root.label, "New fixture title")
        app.buttons["discussion-tree-sidebar_chat"].tap()
        let child = app.buttons["chat-discussion_fixture"]
        XCTAssertTrue(child.waitForExistence(timeout: 8))
        child.press(forDuration: 1.2)
        let action = app.buttons["Delete discussion"].firstMatch
        XCTAssertTrue(action.waitForExistence(timeout: 5))
        action.tap()
        XCTAssertTrue(app.staticTexts["Delete conversation?"].waitForExistence(timeout: 5))
        app.buttons["Delete discussion"].firstMatch.tap()
        XCTAssertTrue(child.waitForNonExistence(timeout: 8))
        XCTAssertTrue(root.exists)

        app.buttons["Workspace fixture"].firstMatch.tap()
        XCTAssertTrue(project.waitForExistence(timeout: 8))
        let other = app.buttons["project-pdf_fixture"]
        other.press(forDuration: 1.2)
        XCTAssertTrue(app.buttons["Delete project"].firstMatch.waitForExistence(timeout: 5))
        app.buttons["Delete project"].firstMatch.tap()
        app.buttons["Delete project"].firstMatch.tap()
        XCTAssertTrue(other.waitForNonExistence(timeout: 8))
        XCTAssertTrue(project.exists)
    }

    @MainActor
    func testCompactTitlesSearchAndRecentAnswers() throws {
        guard ProcessInfo.processInfo.environment["BOARDGPT_SMOKE_RECENT_ANSWERS"] == "1" else {
            throw XCTSkip("This check requires the recent answers bridge fixture.")
        }
        let app = XCUIApplication()
        app.launchArguments.append("--boardgpt-live-smoke")
        app.launch()
        XCUIDevice.shared.orientation = .portrait
        XCUIDevice.shared.orientation = .landscapeLeft

        let project = app.buttons["project-sidebar_fixture"]
        XCTAssertTrue(project.waitForExistence(timeout: 12))
        project.tap()
        let root = app.buttons["chat-sidebar_chat"]
        XCTAssertTrue(root.waitForExistence(timeout: 8), app.debugDescription)
        XCTAssertLessThan(root.frame.height, 60)
        let discussion = app.buttons["chat-sidebar_discussion"]
        XCTAssertFalse(discussion.exists)

        let search = app.textFields["chat-title-search"]
        search.tap()
        search.typeText("missing")
        XCTAssertTrue(app.staticTexts["No matching chats"].waitForExistence(timeout: 5))
        let clear = app.buttons["Clear search"]
        clear.tap()
        XCTAssertTrue(root.exists)
        search.typeText("\u{20}nOtAtIoN")
        XCTAssertTrue(discussion.waitForExistence(timeout: 5))
        XCTAssertFalse(root.exists)
        discussion.tap()
        XCTAssertTrue(app.navigationBars["Notation discussion"].waitForExistence(timeout: 8))

        app.buttons["workspace-actions"].tap()
        app.buttons["Recent answers"].tap()
        let latest = app.buttons["recent-answer-recent_fixture_reply"]
        XCTAssertTrue(latest.waitForExistence(timeout: 8))
        latest.tap()
        XCTAssertTrue(app.navigationBars["Appendix discussion"].waitForExistence(timeout: 8))
        let timeline = app.webViews.firstMatch
        let reply = timeline.staticTexts["The newest result is the boundary term."]
        XCTAssertTrue(reply.waitForExistence(timeout: 8))
        XCTAssertTrue(timeline.frame.intersects(reply.frame))
    }

    @MainActor
    func testSelectedPassageCanBeQuotedInCurrentChat() {
        let app = XCUIApplication()
        app.launchArguments.append("--boardgpt-ui-sample")
        app.launch()
        app.buttons["Open sample conversation"].tap()

        let timeline = app.webViews.firstMatch
        let passage = timeline.staticTexts.containing(
            NSPredicate(format: "label BEGINSWITH %@", "Start by defining")
        ).firstMatch
        XCTAssertTrue(passage.waitForExistence(timeout: 8))
        passage.press(forDuration: 1.2)

        let addQuote = timeline.buttons["Add to chat"]
        XCTAssertTrue(addQuote.waitForExistence(timeout: 8))
        XCTAssertTrue(timeline.buttons["Copy"].exists)
        XCTAssertTrue(timeline.buttons["Ask in side chat"].exists)
        XCTAssertTrue(timeline.buttons["Select All"].exists)
        XCTAssertLessThan(abs(addQuote.frame.midY - passage.frame.midY), 150)
        keepScreenshot("Selection actions next to highlighted text")
        addQuote.tap()

        let quote = app.buttons["Quoted passage"]
        XCTAssertTrue(quote.waitForExistence(timeout: 8))
        XCTAssertTrue(app.navigationBars["Least squares"].exists)
        XCTAssertFalse(timeline.buttons["View source"].exists)
        let composer = app.descendants(matching: .any)["chat-composer"].firstMatch
        composer.tap()
        composer.typeText("Explain this step.")
        app.buttons["Send"].tap()
        XCTAssertTrue(timeline.staticTexts["Explain this step."].waitForExistence(timeout: 8))
        XCTAssertFalse(quote.exists)
    }

    @MainActor
    func testSamplePassageOpensAndReopensDiscussion() throws {
        let app = XCUIApplication()
        app.launchEnvironment["BOARDGPT_INK_TEST_NAMESPACE"] = UUID().uuidString
        app.launch()
        app.buttons["Open sample conversation"].tap()

        let passage = app.webViews.staticTexts.containing(
            NSPredicate(format: "label BEGINSWITH %@", "Start by defining")
        ).firstMatch
        XCTAssertTrue(passage.waitForExistence(timeout: 8))
        passage.press(forDuration: 1.2)

        let start = app.webViews.buttons["Ask in side chat"]
        XCTAssertTrue(start.waitForExistence(timeout: 8))
        start.tap()

        let viewSource = app.webViews.buttons["View source"]
        XCTAssertTrue(viewSource.waitForExistence(timeout: 8))
        viewSource.tap()

        let saved = app.webViews.buttons.containing(
            NSPredicate(format: "label BEGINSWITH %@", "Open discussion on")
        ).firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout: 8))
        saved.press(forDuration: 1.2)
        let openSelection = app.webViews.buttons["Open discussion"]
        XCTAssertTrue(openSelection.waitForExistence(timeout: 8))
        openSelection.tap()
        XCTAssertTrue(viewSource.waitForExistence(timeout: 8))
        viewSource.tap()

        XCTAssertTrue(saved.waitForExistence(timeout: 8))
        saved.tap()
        XCTAssertTrue(viewSource.waitForExistence(timeout: 8))

        let composer = app.descendants(matching: .any)["chat-composer"].firstMatch
        composer.tap()
        composer.typeText("Why do the terms match?")
        app.buttons["Send"].tap()

        let reply = app.webViews.staticTexts.containing(
            NSPredicate(format: "label BEGINSWITH %@", "Both terms in the differential")
        ).firstMatch
        XCTAssertTrue(reply.waitForExistence(timeout: 8))
        reply.press(forDuration: 1.2)
        XCTAssertTrue(start.waitForExistence(timeout: 8))
        start.tap()

        XCTAssertTrue(viewSource.waitForExistence(timeout: 8))
        XCTAssertFalse(reply.exists)
        viewSource.tap()
        XCTAssertTrue(reply.waitForExistence(timeout: 8))
    }

    @MainActor
    func testSampleInkPersistsAfterRelaunch() throws {
        let app = XCUIApplication()
        app.launchArguments += ["--boardgpt-ui-sample", "--boardgpt-ink-test"]
        app.launchEnvironment["BOARDGPT_INK_TEST_NAMESPACE"] = UUID().uuidString
        let mode = app.descendants(matching: .any)["chat-ink-mode"].firstMatch
        let canvas = app.descendants(matching: .any)["chat-ink-canvas"].firstMatch
        let firstMessage = app.webViews.staticTexts["How do we derive the normal equations?"]
        let secondMessage = app.webViews.staticTexts.containing(
            NSPredicate(format: "label BEGINSWITH %@", "Start by defining")
        ).firstMatch

        app.launch()
        app.buttons["Open sample conversation"].tap()
        XCTAssertTrue(mode.waitForExistence(timeout: 10))
        mode.tap()
        XCTAssertTrue(canvas.waitForExistence(timeout: 10))
        let handle = app.descendants(matching: .any)["ink-toolbar-handle"].firstMatch
        XCTAssertTrue(handle.waitForExistence(timeout: 5))
        let grip = handle.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        grip.press(forDuration: 0.1, thenDragTo: canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.98)))

        // The initial timeline opens at the newest reply. Scroll the live transcript with a finger in Draw mode.
        scrollToInkPageTop(canvas, firstMessage: firstMessage)
        let pageAtTop = canvas.frame
        let firstFrame = firstMessage.frame
        let secondFrame = secondMessage.frame
        XCTAssertTrue(pageAtTop.contains(firstFrame))
        XCTAssertTrue(pageAtTop.contains(secondFrame))
        XCTAssertEqual(canvas.value as? String, "0 strokes")

        app.buttons["Pen"].tap()
        let settings = app.buttons["Stroke settings"]
        if !settings.exists { app.buttons["Pen"].tap() }
        settings.tap()
        app.buttons["Fountain nib"].tap()
        app.buttons["Done"].tap()
        XCTAssertTrue((settings.value as? String)?.contains("Fountain nib") == true)
        let broad = app.buttons["ink-width-3"]
        broad.tap()
        XCTAssertTrue(broad.isSelected)
        let red = app.buttons["Red ink"]
        red.tap()
        XCTAssertTrue(red.isSelected)
        let finger = app.buttons["Draw with finger"]
        if !finger.isSelected { finger.tap() }
        if broad.exists { app.buttons["Pen"].tap() }
        let origin = app.coordinate(withNormalizedOffset: .zero)
        let start = origin.withOffset(CGVector(dx: firstFrame.midX, dy: firstFrame.midY))
        let end = origin.withOffset(CGVector(dx: secondFrame.minX + 20, dy: secondFrame.midY))
        start.press(forDuration: 0.15, thenDragTo: end)
        let inkSaved = NSPredicate(format: "value == %@", "1 strokes")
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: inkSaved, object: canvas)], timeout: 6),
                       .completed, "Canvas reports \(canvas.value ?? "no ink state")")

        keepScreenshot("Ink across replies")

        app.buttons["Draw with finger"].tap()
        canvas.swipeUp()
        XCTAssertLessThan(firstMessage.frame.minY, firstFrame.minY - 30)
        scrollToInkPageTop(canvas, firstMessage: firstMessage)
        XCTAssertEqual(firstMessage.frame.minY, firstFrame.minY, accuracy: 2)
        keepScreenshot("Ink after scrolling back")

        mode.tap()
        let composer = app.descendants(matching: .any)["chat-composer"].firstMatch
        composer.tap()
        composer.typeText("Is this the same after adding a reply?")
        app.buttons["Send"].tap()
        XCTAssertTrue(app.webViews.staticTexts["Is this the same after adding a reply?"].waitForExistence(timeout: 8))
        mode.tap()
        XCTAssertEqual(canvas.value as? String, "1 strokes")
        XCTAssertEqual(firstMessage.frame.minY, firstFrame.minY, accuracy: 2)

        app.terminate()
        app.launch()
        app.buttons["Open sample conversation"].tap()
        XCTAssertTrue(mode.waitForExistence(timeout: 10))
        mode.tap()
        XCTAssertTrue(canvas.waitForExistence(timeout: 8))
        XCTAssertEqual(canvas.value as? String, "1 strokes")
        if !settings.exists { app.buttons["Pen"].tap() }
        XCTAssertTrue(red.isSelected)
        XCTAssertTrue((settings.value as? String)?.contains("Fountain nib") == true)
        XCTAssertTrue(broad.isSelected)
        scrollToInkPageTop(canvas, firstMessage: firstMessage)
        XCTAssertEqual(firstMessage.frame.minY, firstFrame.minY, accuracy: 2)
        keepScreenshot("Ink after relaunch")

        mode.tap()
        secondMessage.press(forDuration: 1.2)
        let startDiscussion = app.webViews.buttons["Ask in side chat"]
        XCTAssertTrue(startDiscussion.waitForExistence(timeout: 8))
        startDiscussion.tap()
        let viewSource = app.webViews.buttons["View source"]
        XCTAssertTrue(viewSource.waitForExistence(timeout: 8))
        mode.tap()
        XCTAssertEqual(canvas.value as? String, "0 strokes")
        mode.tap()
        viewSource.tap()
        XCTAssertTrue(firstMessage.waitForExistence(timeout: 8))
        mode.tap()
        XCTAssertEqual(canvas.value as? String, "1 strokes")
    }

    private func scrollToInkPageTop(_ canvas: XCUIElement, firstMessage: XCUIElement) {
        for _ in 0..<6 where !canvas.frame.contains(firstMessage.frame) || firstMessage.frame.isEmpty {
            canvas.swipeDown()
        }
        canvas.swipeDown()
    }

    private func keepScreenshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    func testSavedLivePairingSurvivesRelaunch() throws {
        guard ProcessInfo.processInfo.environment["BOARDGPT_SMOKE_SAVED_PAIRING"] == "1" else {
            throw XCTSkip("This check requires an iPad already paired to ResOS.")
        }
        let app = XCUIApplication()
        for _ in 0..<2 {
            app.launch()
            XCTAssertTrue(app.buttons["workspace-sidebar-toggle"].waitForExistence(timeout: 10))
            let project = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "project-")).firstMatch
            XCTAssertTrue(project.waitForExistence(timeout: 15))
            app.terminate()
        }
    }

    @MainActor
    func testLiveRepositoryWorkspace() throws {
        guard ProcessInfo.processInfo.environment["BOARDGPT_SMOKE_REPO"] == "1" else {
            throw XCTSkip("This check requires an isolated ResOS bridge with a boardgpt-example checkout.")
        }
        let app = XCUIApplication()
        app.launchArguments.append("--boardgpt-live-smoke")
        app.launch()

        app.buttons["workspace-actions"].tap()
        let addProject = app.buttons["Add project"]
        XCTAssertTrue(addProject.waitForExistence(timeout: 15))
        addProject.tap()
        let path = app.textFields["repository-path"]
        if path.waitForExistence(timeout: 3) {
            path.tap()
            path.typeText("boardgpt-example")
            app.buttons["Link repository"].tap()
        } else {
            let folder = app.buttons["boardgpt-example"]
            XCTAssertTrue(folder.waitForExistence(timeout: 10))
            folder.tap()
            app.buttons["Use this folder"].tap()
        }

        let createChat = app.buttons["New chat"].firstMatch
        XCTAssertTrue(createChat.waitForExistence(timeout: 12))
        createChat.tap()
        XCTAssertTrue(app.staticTexts["Start a conversation"].waitForExistence(timeout: 12))

        let files = app.buttons["Files"].firstMatch
        if !files.isHittable {
            app.navigationBars.buttons["boardgpt-example"].firstMatch.tap()
        }
        XCTAssertTrue(files.waitForExistence(timeout: 5))
        files.tap()
        let notes = app.buttons["notes"]
        XCTAssertTrue(notes.waitForExistence(timeout: 10))
        notes.tap()
        app.buttons["derivation.tex"].tap()
        XCTAssertTrue(app.staticTexts["BoardGPT preview fixture"].waitForExistence(timeout: 10))
        app.buttons["Done"].tap()
        app.buttons["Chats"].tap()
        XCTAssertTrue(app.buttons["New chat"].firstMatch.waitForExistence(timeout: 5))
    }

    @MainActor
    func testLiveFolderPickerCreatesAProjectAndFile() throws {
        guard ProcessInfo.processInfo.environment["BOARDGPT_SMOKE_FOLDER"] == "1" else {
            throw XCTSkip("This check requires an isolated bridge with writable shared folders.")
        }
        let app = XCUIApplication()
        app.launchArguments.append("--boardgpt-live-smoke")
        app.launch()

        app.buttons["workspace-actions"].tap()
        let addProject = app.buttons["Add project"]
        XCTAssertTrue(addProject.waitForExistence(timeout: 15))
        addProject.tap()
        let createEntry = app.buttons["Create entry"].firstMatch
        XCTAssertTrue(createEntry.waitForExistence(timeout: 10))
        createEntry.tap()
        app.buttons["New folder"].tap()
        let name = "Notes-\(UUID().uuidString.prefix(8))"
        app.textFields["Name"].tap()
        app.textFields["Name"].typeText(name)
        app.buttons["Create"].tap()

        let useFolder = app.buttons["Use this folder"]
        XCTAssertTrue(useFolder.waitForExistence(timeout: 10))
        useFolder.tap()
        let files = app.buttons["Files"].firstMatch
        XCTAssertTrue(files.waitForExistence(timeout: 10))
        files.tap()
        XCTAssertTrue(createEntry.waitForExistence(timeout: 10))
        createEntry.tap()
        app.buttons["New file"].tap()
        app.textFields["Name"].tap()
        app.textFields["Name"].typeText("draft.tex")
        app.buttons["Create"].tap()
        let file = app.buttons["draft.tex"]
        XCTAssertTrue(file.waitForExistence(timeout: 10))
        file.tap()
        XCTAssertTrue(app.navigationBars["draft.tex"].waitForExistence(timeout: 10))
    }

    @MainActor
    func testDocumentReaderFindsAndPreviewsExcerpt() throws {
        guard ProcessInfo.processInfo.environment["BOARDGPT_SMOKE_READER"] == "1" else {
            throw XCTSkip("This check requires a bridge with the document reader fixture.")
        }
        let app = XCUIApplication()
        app.launchArguments.append("--boardgpt-live-smoke")
        app.launch()

        let project = app.buttons["project-reader_fixture"]
        XCTAssertTrue(project.waitForExistence(timeout: 15))
        project.tap()
        let files = app.buttons["Files"].firstMatch
        XCTAssertTrue(files.waitForExistence(timeout: 8), app.debugDescription)
        files.tap()

        let source = app.buttons["notes.tex"]
        XCTAssertTrue(source.waitForExistence(timeout: 8))
        source.tap()
        let findFile = app.buttons["Find in file"]
        XCTAssertTrue(findFile.waitForExistence(timeout: 8))
        findFile.tap()
        let fileQuery = app.textFields["Find in file"]
        fileQuery.tap()
        fileQuery.typeText("eigenvalue")
        app.buttons["Find next"].tap()
        let askSource = app.buttons["Ask about selection"]
        XCTAssertTrue(askSource.waitForExistence(timeout: 8))
        askSource.tap()
        let sourceExcerpt = app.buttons.containing(NSPredicate(format: "label CONTAINS %@", "notes.tex, line 2")).firstMatch
        XCTAssertTrue(sourceExcerpt.waitForExistence(timeout: 8))
        sourceExcerpt.tap()
        XCTAssertTrue(app.staticTexts["eigenvalue"].waitForExistence(timeout: 8))
        app.buttons["Done"].tap()
        let backToFile = app.navigationBars.buttons["notes.tex"]
        XCTAssertTrue(backToFile.waitForExistence(timeout: 8))
        backToFile.tap()
        app.buttons["Done"].tap()

        let pdf = app.buttons["paper.pdf"]
        XCTAssertTrue(pdf.waitForExistence(timeout: 8))
        pdf.tap()
        let findPDF = app.buttons["Find in PDF"]
        XCTAssertTrue(findPDF.waitForExistence(timeout: 8))
        findPDF.tap()
        let pdfQuery = app.textFields["Find in PDF"]
        pdfQuery.tap()
        pdfQuery.typeText("beta")
        app.buttons["Find"].tap()
        let result = app.buttons.containing(NSPredicate(format: "label CONTAINS %@", "Page 2")).firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 8))
        result.tap()
        let ask = app.buttons["Ask about selection"]
        XCTAssertTrue(ask.waitForExistence(timeout: 8))
        ask.tap()
        let pdfExcerpt = app.buttons.containing(NSPredicate(format: "label CONTAINS %@", "paper.pdf, page 2")).firstMatch
        XCTAssertTrue(pdfExcerpt.waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["Remove paper.pdf, page 2"].exists)
    }

    @MainActor
    func testProjectFilePreviewsAndRevisionConflict() throws {
        guard ProcessInfo.processInfo.environment["BOARDGPT_SMOKE_FILE_ACTIONS"] == "1" else {
            throw XCTSkip("This check requires the isolated file actions bridge fixture.")
        }
        let app = XCUIApplication()
        app.launchArguments.append("--boardgpt-live-smoke")
        app.launch()
        let project = app.buttons["project-file_actions_fixture"]
        XCTAssertTrue(project.waitForExistence(timeout: 15))
        project.tap()
        app.buttons["Files"].firstMatch.tap()

        let markdown = app.buttons["notes.md"]
        XCTAssertTrue(markdown.waitForExistence(timeout: 8))
        markdown.tap()
        let preview = app.buttons["Preview"]
        XCTAssertTrue(preview.waitForExistence(timeout: 8))
        preview.tap()
        XCTAssertTrue(app.webViews.staticTexts["Fixture heading"].waitForExistence(timeout: 8))
        app.buttons["Source"].tap()
        app.buttons["File actions"].tap()
        app.buttons["Edit"].tap()
        let draft = app.textViews["project-text-draft"]
        XCTAssertTrue(draft.waitForExistence(timeout: 8))
        draft.tap()
        draft.typeText("local draft ")
        let save = app.buttons["Save"]
        let keyboardDismiss = app.keyboards.buttons["Hide keyboard"]
        if keyboardDismiss.exists { keyboardDismiss.tap() }
        XCTAssertTrue(save.isEnabled)
        save.tap()

        let review = app.buttons["Review Linux version"]
        XCTAssertTrue(review.waitForExistence(timeout: 8))
        XCTAssertTrue((draft.value as? String)?.contains("local draft") == true)
        review.tap()
        XCTAssertTrue(app.navigationBars["Linux version"].waitForExistence(timeout: 8))
        app.buttons["Use This Revision"].tap()
        XCTAssertTrue((draft.value as? String)?.contains("local draft") == true)
        save.tap()
        XCTAssertTrue(app.buttons["Preview"].waitForExistence(timeout: 8))
        app.buttons["Done"].tap()

        let source = app.buttons["paper.tex"]
        XCTAssertTrue(source.waitForExistence(timeout: 8))
        source.tap()
        let compiled = app.buttons["Open compiled PDF"]
        XCTAssertTrue(compiled.waitForExistence(timeout: 8))
        compiled.tap()
        XCTAssertTrue(app.buttons["Pages"].waitForExistence(timeout: 8))
        app.buttons["PDF actions"].tap()
        app.buttons["Save annotated PDF to project"].tap()
        let destination = app.textFields["Project-relative PDF path"]
        XCTAssertTrue(destination.waitForExistence(timeout: 8))
        XCTAssertEqual(destination.value as? String, "paper annotated.pdf")
        app.buttons["Save"].tap()
        XCTAssertTrue(app.alerts["PDF saved to project"].waitForExistence(timeout: 8))
        app.alerts["PDF saved to project"].buttons["OK"].tap()
        app.navigationBars["paper.pdf"].buttons["Done"].tap()
        XCTAssertTrue(app.navigationBars["paper.pdf"].waitForNonExistence(timeout: 8))
        app.navigationBars["paper.tex"].buttons["Done"].tap()

        let image = app.buttons["figure.png"]
        XCTAssertTrue(image.waitForExistence(timeout: 8))
        image.tap()
        XCTAssertTrue(app.images["Image preview"].waitForExistence(timeout: 8))
        app.buttons["Done"].tap()

        let file = app.buttons["binary.bin"]
        XCTAssertTrue(file.waitForExistence(timeout: 8))
        file.tap()
        XCTAssertTrue(app.buttons["Share"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["Open In"].exists)
    }

    @MainActor
    func testLiveProjectPDFMarkupAndLinkedChat() throws {
        guard ProcessInfo.processInfo.environment["BOARDGPT_SMOKE_PDF"] == "1" else {
            throw XCTSkip("This check requires an isolated ResOS bridge with the PDF fixture project.")
        }
        let app = XCUIApplication()
        app.launchArguments.append("--boardgpt-live-smoke")
        app.launchEnvironment["BOARDGPT_INK_TEST_NAMESPACE"] = UUID().uuidString
        app.launch()
        let project = app.buttons["project-pdf_fixture"]
        XCTAssertTrue(project.waitForExistence(timeout: 15))
        project.tap()
        let files = app.buttons["Files"].firstMatch
        XCTAssertTrue(files.waitForExistence(timeout: 8))
        files.tap()
        let paper = app.buttons["paper + draft.pdf"]
        XCTAssertTrue(paper.waitForExistence(timeout: 8))
        paper.tap()

        let canvas = app.descendants(matching: .any)["pdf-drawing-canvas"].firstMatch
        let pages = app.buttons["Pages"]
        XCTAssertTrue(pages.waitForExistence(timeout: 10))
        pages.tap()
        app.buttons["Page actions"].tap()
        app.buttons["Extract pages"].tap()
        XCTAssertTrue(app.navigationBars["Extract pages"].waitForExistence(timeout: 8))
        let extractPage = app.switches["Page 2"]
        extractPage.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        XCTAssertTrue(app.buttons["Save copy"].isEnabled)
        app.navigationBars["Extract pages"].buttons.firstMatch.tap()
        app.buttons["Page actions"].tap()
        app.buttons["Reorder pages"].tap()
        XCTAssertTrue(app.navigationBars["Reorder pages"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["Edit"].exists)
        app.navigationBars["Reorder pages"].buttons.firstMatch.tap()
        app.buttons["Page 2"].tap()
        app.navigationBars["paper + draft.pdf"].buttons["Draw"].tap()
        XCTAssertTrue(canvas.waitForExistence(timeout: 10))
        let next = app.buttons["Next page"]
        XCTAssertEqual(app.staticTexts["pdf-page-number"].label, "Page 2 of 2")
        XCTAssertEqual(canvas.value as? String, "0 strokes")
        let pen = app.buttons["Pen"]
        if !pen.isSelected { pen.tap() }
        let finger = app.buttons["Draw with finger"]
        if !finger.isSelected { finger.tap() }
        XCTAssertTrue(finger.isSelected)
        let start = canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.28, dy: 0.30))
        let end = canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.67, dy: 0.46))
        start.press(forDuration: 0.15, thenDragTo: end)
        let drawn = NSPredicate(format: "value == %@", "1 strokes")
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: drawn, object: canvas)], timeout: 6),
                       .completed, "Canvas reports \(canvas.value ?? "no ink state")")
        keepScreenshot("Annotated PDF page")
        app.buttons["Previous page"].tap()
        XCTAssertEqual(canvas.value as? String, "0 strokes")
        next.tap()
        XCTAssertEqual(canvas.value as? String, "1 strokes")

        app.buttons["Ask about this page"].tap()
        let context = app.staticTexts["Page 2 of paper + draft.pdf"]
        XCTAssertTrue(context.waitForExistence(timeout: 12))
        let composer = app.descendants(matching: .any)["chat-composer"].firstMatch
        composer.tap()
        composer.typeText("Explain the marked step.")
        app.buttons["Send"].tap()
        let prompt = app.webViews.staticTexts.containing(
            NSPredicate(format: "label CONTAINS %@", "Explain the marked step.")
        ).firstMatch
        XCTAssertTrue(prompt.waitForExistence(timeout: 15))

        app.buttons["Open linked PDF"].tap()
        let pageNumber = app.staticTexts["pdf-page-number"]
        XCTAssertTrue(pageNumber.waitForExistence(timeout: 8))
        XCTAssertEqual(pageNumber.label, "Page 2 of 2")
        app.navigationBars["paper + draft.pdf"].buttons["Draw"].tap()
        XCTAssertTrue(canvas.waitForExistence(timeout: 8))
        XCTAssertEqual(canvas.value as? String, "1 strokes")
    }

    @MainActor
    func testLiveResOSPassageDiscussion() throws {
        let environment = ProcessInfo.processInfo.environment
        guard let projectID = environment["BOARDGPT_SMOKE_PROJECT"],
              let chatID = environment["BOARDGPT_SMOKE_CHAT"] else {
            throw XCTSkip("The live smoke test requires an empty conversation in a ResOS test project.")
        }
        let app = XCUIApplication()
        app.launchArguments.append("--boardgpt-live-smoke")
        app.launch()

        let project = app.buttons["project-" + projectID]
        XCTAssertTrue(project.waitForExistence(timeout: 15))
        project.tap()
        let chat = app.buttons["chat-" + chatID]
        XCTAssertTrue(chat.waitForExistence(timeout: 10))
        chat.tap()
        XCTAssertTrue(app.staticTexts["Start a conversation"].waitForExistence(timeout: 10))

        let composer = app.descendants(matching: .any)["chat-composer"].firstMatch
        composer.tap()
        composer.typeText("For a BoardGPT integration test, reply with exactly: The passage contains alpha.")
        app.buttons["Send"].tap()
        let anchor = app.webViews.staticTexts["The passage contains alpha."]
        XCTAssertTrue(anchor.waitForExistence(timeout: 45))

        anchor.press(forDuration: 1.2)
        let start = app.webViews.buttons["Ask in side chat"]
        XCTAssertTrue(start.waitForExistence(timeout: 8))
        start.tap()
        let viewSource = app.webViews.buttons["View source"]
        XCTAssertTrue(viewSource.waitForExistence(timeout: 12))

        composer.tap()
        composer.typeText("For the BoardGPT discussion integration test, reply with exactly: Live discussion reply received.")
        app.buttons["Send"].tap()
        let reply = app.webViews.staticTexts["Live discussion reply received."]
        XCTAssertTrue(reply.waitForExistence(timeout: 45))

        viewSource.tap()
        let saved = app.webViews.buttons.containing(
            NSPredicate(format: "label BEGINSWITH %@", "Open discussion on")
        ).firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout: 10))
        saved.tap()
        XCTAssertTrue(reply.waitForExistence(timeout: 12))
    }

    @MainActor
    func testLiveResOSReopensSelectedDiscussion() throws {
        let environment = ProcessInfo.processInfo.environment
        guard let projectID = environment["BOARDGPT_SMOKE_PROJECT"],
              let chatID = environment["BOARDGPT_SMOKE_CHAT"],
              let quote = environment["BOARDGPT_SMOKE_QUOTE"] else {
            throw XCTSkip("A paired test project and an existing single-word discussion anchor are required.")
        }
        let app = XCUIApplication()
        app.launchArguments.append("--boardgpt-live-smoke")
        app.launch()

        let project = app.buttons["project-" + projectID]
        XCTAssertTrue(project.waitForExistence(timeout: 15))
        project.tap()
        let parent = app.buttons["chat-" + chatID]
        XCTAssertTrue(parent.waitForExistence(timeout: 12))
        parent.tap()

        let marked = app.webViews.buttons["Open discussion on " + quote]
        XCTAssertTrue(marked.waitForExistence(timeout: 12))
        marked.press(forDuration: 1.2)

        let openSelection = app.webViews.buttons["Open discussion"]
        XCTAssertTrue(openSelection.waitForExistence(timeout: 8))
        openSelection.tap()
        XCTAssertTrue(app.webViews.buttons["View source"].waitForExistence(timeout: 12))
        XCTAssertTrue(app.webViews.buttons["View screenshot"].firstMatch.waitForExistence(timeout: 8))
    }

    @MainActor
    func testLiveRunStreamsFromDiscussionTree() throws {
        let environment = ProcessInfo.processInfo.environment
        guard let projectID = environment["BOARDGPT_SMOKE_PROJECT"],
              let parentID = environment["BOARDGPT_SMOKE_CHAT"],
              let childID = environment["BOARDGPT_SMOKE_DISCUSSION"] else {
            throw XCTSkip("A live project with a saved discussion is required.")
        }
        let app = XCUIApplication()
        app.launchArguments.append("--boardgpt-live-smoke")
        app.launch()

        let project = app.buttons["project-" + projectID]
        XCTAssertTrue(project.waitForExistence(timeout: 15))
        project.tap()
        let child = app.buttons["chat-" + childID]
        let tree = app.buttons["discussion-tree-" + parentID]
        XCTAssertTrue(tree.waitForExistence(timeout: 12))
        XCTAssertFalse(child.exists)
        tree.tap()
        XCTAssertTrue(child.waitForExistence(timeout: 8))
        child.tap()
        XCTAssertTrue(app.webViews.buttons["View source"].waitForExistence(timeout: 8))

        let tag = "Stream " + UUID().uuidString.prefix(6)
        let composer = app.descendants(matching: .any)["chat-composer"].firstMatch
        composer.tap()
        composer.typeText("Write 60 numbered lines. Begin each line with \(tag) followed by its line number, then a sentence about reproducible research. Start immediately. No tools needed.")
        app.buttons["Send"].tap()

        let streamedText = app.webViews.staticTexts.matching(
            NSPredicate(format: "label MATCHES %@", "(?s).*" + tag + " [0-9]+.*")
        ).firstMatch
        XCTAssertTrue(streamedText.waitForExistence(timeout: 45))
        XCTAssertTrue(app.staticTexts["Running on Linux"].exists, "The first line should arrive while the run is active.")
        XCTAssertTrue(app.staticTexts["Running on Linux"].waitForNonExistence(timeout: 65))
        XCTAssertTrue(streamedText.exists)
        XCTAssertFalse(app.webViews.buttons["Context used"].exists)
    }

    @MainActor
    func testLiveResOSScreenshotInDiscussion() throws {
        let environment = ProcessInfo.processInfo.environment
        guard let projectID = environment["BOARDGPT_SMOKE_PROJECT"],
              let chatID = environment["BOARDGPT_SMOKE_DISCUSSION"],
              let code = environment["BOARDGPT_SMOKE_IMAGE_CODE"] else {
            throw XCTSkip("The live screenshot test requires a seeded image and a ResOS test discussion.")
        }
        let app = XCUIApplication()
        app.launchArguments += ["--boardgpt-live-smoke", "--boardgpt-live-smoke-image"]
        app.launch()

        let project = app.buttons["project-" + projectID]
        XCTAssertTrue(project.waitForExistence(timeout: 15))
        project.tap()
        let discussion = app.buttons["chat-" + chatID]
        if let parentID = environment["BOARDGPT_SMOKE_CHAT"] {
            let tree = app.buttons["discussion-tree-" + parentID]
            if tree.waitForExistence(timeout: 5) { tree.tap() }
        }
        XCTAssertTrue(discussion.waitForExistence(timeout: 10))
        discussion.tap()
        XCTAssertTrue(app.webViews.buttons["View source"].waitForExistence(timeout: 12))
        XCTAssertTrue(app.images["Screenshot preview"].waitForExistence(timeout: 12))

        let composer = app.descendants(matching: .any)["chat-composer"].firstMatch
        composer.tap()
        composer.typeText("Read the large code in the attached screenshot. Reply with only that code.")
        app.buttons["Send"].tap()
        let result = app.webViews.staticTexts.containing(
            NSPredicate(format: "label CONTAINS %@", code)
        ).firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 60))

        let attachment = app.webViews.buttons["View screenshot"].firstMatch
        XCTAssertTrue(attachment.waitForExistence(timeout: 10))
        attachment.tap()
        XCTAssertTrue(app.images["Attached screenshot"].waitForExistence(timeout: 10))
        app.buttons["Done"].tap()
        XCTAssertTrue(result.waitForExistence(timeout: 10))
    }

    @MainActor
    func testLaunchPerformance() throws {
        if #available(macOS 10.15, iOS 13.0, tvOS 13.0, watchOS 7.0, *) {
            // This measures how long it takes to launch your application.
            measure(metrics: [XCTApplicationLaunchMetric()]) {
                XCUIApplication().launch()
            }
        }
    }
}
