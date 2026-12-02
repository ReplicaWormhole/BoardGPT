import XCTest

final class InkSelectionUITests: XCTestCase {
    @MainActor
    func testMoveCopyCropAndUndoChatInk() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments.append("--boardgpt-ui-sample")
        app.launchEnvironment["BOARDGPT_INK_TEST_NAMESPACE"] = UUID().uuidString
        app.launch()
        app.buttons["Open sample conversation"].tap()
        let draw = app.buttons["chat-ink-mode"]
        XCTAssertTrue(draw.waitForExistence(timeout: 8))
        draw.tap()

        let canvas = app.descendants(matching: .any)["chat-ink-canvas"].firstMatch
        XCTAssertTrue(canvas.waitForExistence(timeout: 5))
        let finger = app.buttons["Draw with finger"]
        if !finger.isSelected { finger.tap() }
        let pen = app.buttons["Pen"]
        if !pen.isSelected { pen.tap() }
        func point(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
            canvas.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y))
        }
        func drag(_ x: CGFloat, _ y: CGFloat, to endX: CGFloat, _ endY: CGFloat) {
            point(x, y).press(forDuration: 0.1, thenDragTo: point(endX, endY))
        }

        let handle = app.descendants(matching: .any)["ink-toolbar-handle"].firstMatch
        let y: CGFloat = handle.frame.midY < canvas.frame.midY ? 0.58 : 0.32
        drag(0.25, y, to: 0.48, y)
        XCTAssertEqual(canvas.value as? String, "1 strokes")
        finger.tap()
        let select = app.buttons["Select"]
        let eraser = app.buttons["Eraser"]
        let boxed = app.buttons["Boxed"]
        let freeform = app.buttons["Freeform"]
        XCTAssertEqual(select.frame.minX, eraser.frame.maxX, accuracy: 2)
        select.tap()
        XCTAssertTrue(boxed.waitForExistence(timeout: 5))
        XCTAssertTrue(boxed.isSelected)
        XCTAssertTrue(freeform.exists)
        drag(0.20, y - 0.04, to: 0.52, y + 0.04)
        drag(0.34, y, to: 0.34, y + 0.16)

        point(0.34, y).tap()
        let copy = app.menuItems["Copy"]
        XCTAssertFalse(copy.exists)
        drag(0.20, y + 0.12, to: 0.52, y + 0.20)
        point(0.34, y + 0.16).tap()
        XCTAssertTrue(copy.waitForExistence(timeout: 5))
        copy.tap()
        point(0.72, y).press(forDuration: 0.65)
        let paste = app.menuItems["Paste"]
        XCTAssertTrue(paste.waitForExistence(timeout: 5))
        paste.tap()
        XCTAssertEqual(canvas.value as? String, "2 strokes")

        point(0.72, y).tap()
        let crop = app.menuItems["Crop"]
        XCTAssertTrue(crop.waitForExistence(timeout: 5))
        crop.tap()
        drag(0.55, y - 0.06, to: 0.77, y + 0.06)
        XCTAssertEqual(canvas.value as? String, "2 strokes")
        point(0.81, y).tap()
        XCTAssertFalse(copy.exists)

        drag(0.55, y - 0.06, to: 0.78, y + 0.06)
        point(0.72, y).tap()
        XCTAssertTrue(crop.waitForExistence(timeout: 5))
        crop.tap()
        drag(0.88, y - 0.06, to: 0.95, y + 0.06)
        XCTAssertEqual(canvas.value as? String, "2 strokes")

        let undo = app.buttons["Undo stroke"]
        undo.tap()
        XCTAssertEqual(canvas.value as? String, "2 strokes")
        undo.tap()
        XCTAssertEqual(canvas.value as? String, "1 strokes")
        undo.tap()
        drag(0.20, y - 0.04, to: 0.52, y + 0.04)
        point(0.34, y).tap()
        XCTAssertTrue(copy.waitForExistence(timeout: 5))
        copy.tap()
        point(0.72, y).press(forDuration: 0.65)
        XCTAssertTrue(paste.waitForExistence(timeout: 5))
        paste.tap()

        freeform.tap()
        XCTAssertTrue(freeform.isSelected)
        drag(0.56, y + 0.02, to: 0.84, y - 0.17)
        point(0.72, y).tap()
        XCTAssertFalse(copy.exists)
        select.tap()
        XCTAssertFalse(freeform.exists)
        select.tap()
        XCTAssertTrue(freeform.isSelected)

        app.terminate()
        app.launch()
        app.buttons["Open sample conversation"].tap()
        XCTAssertTrue(draw.waitForExistence(timeout: 8))
        draw.tap()
        XCTAssertTrue(canvas.waitForExistence(timeout: 5))
        XCTAssertEqual(canvas.value as? String, "2 strokes")
        XCTAssertTrue(freeform.isSelected)
    }
}

extension InkSelectionUITests {
    @MainActor
    func testResizeCutPasteAndUndoChatInk() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments.append("--boardgpt-ui-sample")
        app.launchEnvironment["BOARDGPT_INK_TEST_NAMESPACE"] = UUID().uuidString
        XCUIDevice.shared.orientation = .landscapeLeft
        app.launch()
        app.buttons["Open sample conversation"].tap()
        let draw = app.buttons["chat-ink-mode"]
        XCTAssertTrue(draw.waitForExistence(timeout: 8))
        draw.tap()

        let canvas = app.descendants(matching: .any)["chat-ink-canvas"].firstMatch
        XCTAssertTrue(canvas.waitForExistence(timeout: 5))
        let finger = app.buttons["Draw with finger"]
        if !finger.isSelected { finger.tap() }
        func point(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
            canvas.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y))
        }
        let pen = app.buttons["Pen"]
        if !pen.isSelected { pen.tap() }
        let strokeEnd = point(0.39, 0.48)
        point(0.24, 0.36).press(forDuration: 0.1, thenDragTo: strokeEnd)
        XCTAssertEqual(canvas.value as? String, "1 strokes")
        finger.tap()

        app.buttons["Select"].tap()
        let boxed = app.buttons["Boxed"]
        if !boxed.isSelected { boxed.tap() }
        point(0.20, 0.32).press(forDuration: 0.1, thenDragTo: point(0.43, 0.52))
        // The lower right handle is six points beyond the stroke bounds.
        let handle = strokeEnd.withOffset(CGVector(dx: 8, dy: 8))
        handle.press(forDuration: 0.1, thenDragTo: point(0.57, 0.64))
        point(0.50, 0.58).tap()
        // This position is outside the original stroke selection.
        let cut = app.menuItems["Cut"]
        XCTAssertTrue(cut.waitForExistence(timeout: 5))
        cut.tap()
        XCTAssertEqual(canvas.value as? String, "0 strokes")

        point(0.72, 0.48).press(forDuration: 0.65)
        let paste = app.menuItems["Paste"]
        XCTAssertTrue(paste.waitForExistence(timeout: 5))
        paste.tap()
        XCTAssertEqual(canvas.value as? String, "1 strokes")

        let undo = app.buttons["Undo stroke"]
        undo.tap()
        XCTAssertEqual(canvas.value as? String, "0 strokes")
        undo.tap()
        XCTAssertEqual(canvas.value as? String, "1 strokes")
        undo.tap()
        XCTAssertEqual(canvas.value as? String, "1 strokes")

        draw.tap()
        let passage = app.webViews.staticTexts.containing(
            NSPredicate(format: "label BEGINSWITH %@", "Start by defining")
        ).firstMatch
        XCTAssertTrue(passage.waitForExistence(timeout: 8))
        passage.press(forDuration: 1.2)
        let discussion = app.webViews.buttons["Ask in side chat"]
        XCTAssertTrue(discussion.waitForExistence(timeout: 5))
        discussion.tap()
        XCTAssertTrue(app.webViews.buttons["View source"].waitForExistence(timeout: 8))
        draw.tap()
        let select = app.buttons["Select"]
        if !select.isSelected { select.tap() }
        XCTAssertEqual(canvas.value as? String, "0 strokes")
        point(0.72, 0.48).press(forDuration: 0.65)
        XCTAssertTrue(paste.waitForExistence(timeout: 5))
        paste.tap()
        XCTAssertEqual(canvas.value as? String, "1 strokes")
    }
}
