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
    func testSamplePassageOpensAndReopensDiscussion() throws {
        let app = XCUIApplication()
        app.launch()
        app.buttons["Open sample conversation"].tap()

        let passage = app.webViews.staticTexts.containing(
            NSPredicate(format: "label BEGINSWITH %@", "Start by defining")
        ).firstMatch
        XCTAssertTrue(passage.waitForExistence(timeout: 8))
        passage.press(forDuration: 1.2)

        let start = app.buttons["Start discussion"]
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
        let openSelection = app.buttons["Open discussion"]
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
        app.launchArguments.append("--boardgpt-ink-test")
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

        // The initial timeline opens at the newest reply. Scroll the live transcript with a finger in Draw mode.
        scrollToInkPageTop(canvas, firstMessage: firstMessage)
        let pageAtTop = canvas.frame
        let firstFrame = firstMessage.frame
        let secondFrame = secondMessage.frame
        XCTAssertTrue(pageAtTop.contains(firstFrame))
        XCTAssertTrue(pageAtTop.contains(secondFrame))
        XCTAssertEqual(canvas.value as? String, "0 strokes")

        app.buttons["Pen"].tap()
        let tipAndSize = app.buttons["Tip and size"]
        tipAndSize.tap()
        app.buttons["Fountain nib"].tap()
        XCTAssertTrue((tipAndSize.value as? String)?.contains("Fountain nib") == true)
        tipAndSize.tap()
        app.buttons["Broad"].tap()
        XCTAssertTrue((tipAndSize.value as? String)?.contains("Broad") == true)
        let red = app.buttons["Red ink"]
        red.tap()
        XCTAssertTrue(red.isSelected)
        app.buttons["Draw with finger"].tap()
        let origin = app.coordinate(withNormalizedOffset: .zero)
        let start = origin.withOffset(CGVector(dx: firstFrame.midX, dy: firstFrame.midY))
        let end = origin.withOffset(CGVector(dx: secondFrame.minX + 20, dy: secondFrame.midY))
        start.press(forDuration: 0.15, thenDragTo: end)
        let inkSaved = NSPredicate(format: "value == %@", "1 strokes")
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: inkSaved, object: canvas)], timeout: 6), .completed)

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
        XCTAssertTrue(red.isSelected)
        XCTAssertTrue((tipAndSize.value as? String)?.contains("Fountain nib") == true)
        scrollToInkPageTop(canvas, firstMessage: firstMessage)
        XCTAssertEqual(firstMessage.frame.minY, firstFrame.minY, accuracy: 2)
        keepScreenshot("Ink after relaunch")

        mode.tap()
        secondMessage.press(forDuration: 1.2)
        let startDiscussion = app.buttons["Start discussion"]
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
        let start = app.buttons["Start discussion"]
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

        let openSelection = app.buttons["Open discussion"]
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

        let contextButtons = app.webViews.buttons.matching(NSPredicate(format: "label == %@", "Context used"))
        let earlierRuns = contextButtons.count
        let tag = "Stream " + UUID().uuidString.prefix(6)
        let composer = app.descendants(matching: .any)["chat-composer"].firstMatch
        composer.tap()
        composer.typeText("Write 60 numbered lines. Begin each line with \(tag) followed by its line number, then a sentence about reproducible research. Start immediately. No tools needed.")
        app.buttons["Send"].tap()

        let streamedText = app.webViews.staticTexts.matching(
            NSPredicate(format: "label MATCHES %@", "(?s).*" + tag + " [0-9]+.*")
        ).firstMatch
        XCTAssertTrue(streamedText.waitForExistence(timeout: 45))
        XCTAssertTrue(app.buttons["Run activity"].exists, "The first line should arrive while the run is active.")

        let isSaved = NSPredicate { _, _ in contextButtons.count > earlierRuns }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: isSaved, object: nil)], timeout: 65), .completed)
        let savedContext = contextButtons.allElementsBoundByIndex.last
        XCTAssertTrue(savedContext?.exists == true)
        savedContext?.tap()
        XCTAssertTrue(app.navigationBars["Run details"].waitForExistence(timeout: 8))
        let budget = app.descendants(matching: .any).matching(
            NSPredicate(format: "label BEGINSWITH %@", "Text budget")
        ).firstMatch
        XCTAssertTrue(budget.waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["Source passage"].exists || app.staticTexts["Source passage"].exists)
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
