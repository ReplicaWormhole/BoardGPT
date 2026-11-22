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
        XCTAssertTrue(app.staticTexts["How do we derive the normal equations?"].exists)

        let composer = app.descendants(matching: .any)["chat-composer"].firstMatch
        XCTAssertTrue(composer.exists)
        composer.tap()
        composer.typeText("Why are the terms equal?")
        app.buttons["Send"].tap()
        XCTAssertTrue(app.staticTexts["Why are the terms equal?"].exists)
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
