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

        let start = app.webViews.buttons["Start discussion"]
        XCTAssertTrue(start.waitForExistence(timeout: 8))
        start.tap()

        let viewSource = app.webViews.buttons["View source"]
        XCTAssertTrue(viewSource.waitForExistence(timeout: 8))
        viewSource.tap()

        let saved = app.webViews.buttons.containing(
            NSPredicate(format: "label BEGINSWITH %@", "Open discussion on")
        ).firstMatch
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
        let start = app.webViews.buttons["Start discussion"]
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
    func testLaunchPerformance() throws {
        if #available(macOS 10.15, iOS 13.0, tvOS 13.0, watchOS 7.0, *) {
            // This measures how long it takes to launch your application.
            measure(metrics: [XCTApplicationLaunchMetric()]) {
                XCUIApplication().launch()
            }
        }
    }
}
