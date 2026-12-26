import XCTest

/// Runs only on an explicitly prepared, disposable simulator. A companion
/// process copies synthetic inbox mail and synchronization markers into the
/// test runner's private temporary folder. Nothing is injected into the app.
@MainActor
final class LocalPairJourney: XCTestCase {
    private let app = XCUIApplication()
    private var testInterruptions: Bool {
        ProcessInfo.processInfo.environment["TW_TEST_INTERRUPTION"] == "1"
    }
    private let pipe = FileManager.default.temporaryDirectory.appending(path: "twogether-test")

    private func marker(_ name: String, _ value: String = "ready") throws {
        try Data(value.utf8).write(to: pipe.appending(path: name), options: .atomic)
    }

    private func read(_ name: String) async throws -> String {
        let path = pipe.appending(path: name)
        for _ in 0..<320 {
            if let data = try? Data(contentsOf: path), !data.isEmpty {
                try? FileManager.default.removeItem(at: path)
                return String(decoding: data, as: UTF8.self)
            }
            try await Task.sleep(for: .milliseconds(125))
        }
        throw NSError(domain: "Local test companion did not respond", code: 1)
    }

    private func capture(_ name: String) throws {
        let shot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        try shot.pngRepresentation.write(to: pipe.appending(path: name + ".png"), options: .atomic)
    }

    private func tap(_ name: String) {
        let button = app.buttons[name].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 12), name)
        button.tap()
    }

    private func fill(_ target: XCUIElement, with value: String) {
        XCTAssertTrue(target.waitForExistence(timeout: 12))
        target.tap()
        target.typeText(value)
    }

    private func tab(_ name: String) {
        // iPad uses a floating adaptive control outside the phone tab bar.
        let visibleLabel = NSPredicate(format: "label == %@ OR identifier == %@", name, name)
        let button = app.descendants(matching: .any).matching(visibleLabel).firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 8), name)
        button.tap()
    }

    private func text(_ fragment: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", fragment)).firstMatch
    }

    private func launch(_ dark: Bool = false, large: Bool = false) {
        app.launchEnvironment["TZ"] = "Australia/Brisbane"
        app.launchArguments = ["-appearance", dark ? "Dark" : "Light"]
        if large { app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"] }
        app.launch()
    }

    func testMeasuredHistory() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["TW_MEASURE"] == "1",
                          "Requires the isolated timing driver")
        continueAfterFailure = false
        try FileManager.default.createDirectory(at: pipe, withIntermediateDirectories: true)
        try marker("active")
        launch()
        tap("I already have an account")
        fill(app.textFields["Email"], with: "fern@example.test")
        tap("Send code")
        let token = try await read("verification")
        fill(app.secureTextFields["Email code"], with: token)
        tap("Continue")
        let compose = app.descendants(matching: .any)["composer"].firstMatch
        XCTAssertTrue(compose.waitForExistence(timeout: 12))
        for round in 1...4 {
            app.terminate()
            _ = try await read("ready-\(round)")
            app.launchEnvironment["TW_MEASURE_PASS"] = String(round)
            launch()
            XCTAssertTrue(compose.waitForExistence(timeout: 12))
            XCTAssertFalse(text("I kept the last postcard").exists)
            fill(compose, with: "The morning ferry")
            tap(app.buttons["Send"].exists ? "Send" : "Send my note")
            XCTAssertTrue(text("I kept the last postcard").waitForExistence(timeout: 12))
            tab("Memories")
            // The first older ferry card moves down one row after every pass.
            // A LazyVStack cannot promise it exists before the first scroll.
            XCTAssertTrue(app.switches.firstMatch.waitForExistence(timeout: 8))
            XCTAssertTrue(text("The morning ferry").waitForExistence(timeout: 12))
            for _ in 0..<3 { app.swipeUp(velocity: .slow) }
            app.swipeDown(velocity: .slow)
            tab("Today")
            XCTAssertTrue(text("I kept the last postcard").waitForExistence(timeout: 8))
            try marker("completed-\(round)")
            _ = try await read("counts-\(round)")
        }
        tab("Us")
        tap("Sign out")
        XCTAssertTrue(app.buttons["Show me how"].waitForExistence(timeout: 12))
    }

    func testTwoWayLetters() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["TW_LOCAL_JOURNEY"] == "1",
                          "Requires a disposable server and Kotlin companion")
        continueAfterFailure = false
        defer { XCUIDevice.shared.orientation = .portrait }
        try FileManager.default.createDirectory(at: pipe, withIntermediateDirectories: true)
        try marker("active")
        launch()
        XCTAssertTrue(app.buttons["Show me how"].waitForExistence(timeout: 15))
        try capture("welcome")
        tap("Show me how")
        try capture("example-locked")
        tap("Open both notes")
        try capture("example-revealed")
        tap("Get started")
        fill(app.textFields["First name"], with: "Fern")
        fill(app.textFields["Email"], with: "fern@example.test")
        tap("Send code")
        let secure = app.secureTextFields["Email code"]
        XCTAssertTrue(secure.waitForExistence(timeout: 10))
        let oneTime = try await read("verification")
        fill(secure, with: oneTime)
        tap("Continue")
        let compose = app.descendants(matching: .any)["composer"].firstMatch
        for turn in 1...2 {
            XCTAssertTrue(app.buttons["Create an invitation"].waitForExistence(timeout: 15))
            if testInterruptions && turn == 1 {
                tap("Your account")
                XCTAssertTrue(app.buttons["Edit my name"].waitForExistence(timeout: 6))
                try capture("account")
                tap("Done")
            }
            try capture("pair-\(turn)")
            tap("Create an invitation")
            let invitation = app.staticTexts["invitation"]
            XCTAssertTrue(invitation.waitForExistence(timeout: 12))
            let code = invitation.label.filter { !$0.isWhitespace }
            XCTAssertEqual(code.count, 10)
            try marker("invite-\(turn)", code)
            _ = try await read("joined-\(turn)")
            XCTAssertTrue(compose.waitForExistence(timeout: 12))
            if turn == 2 {
                _ = try await read("sealed-2")
                XCTAssertFalse(text("rosemary").exists)
                launch(large: true)
                XCTAssertTrue(compose.waitForExistence(timeout: 12))
                try capture("today-large")
                launch(true)
                XCTAssertTrue(compose.waitForExistence(timeout: 12))
                XCUIDevice.shared.orientation = .landscapeLeft
                try await Task.sleep(for: .milliseconds(750))
                XCTAssertGreaterThan(app.frame.width, app.frame.height)
                try capture("landscape")
                XCUIDevice.shared.orientation = .portrait
                try await Task.sleep(for: .milliseconds(750))
                XCTAssertGreaterThan(app.frame.height, app.frame.width)
                XCTAssertTrue(compose.waitForExistence(timeout: 10))
                XCTAssertFalse(text("rosemary").exists)
            }
            try capture("today-\(turn)")
            if turn == 1 {
                tab("Us")
                tap("Personal reminder")
                XCTAssertTrue(app.buttons["Set one reminder"].waitForExistence(timeout: 8))
                try capture("reminder")
                tap("Done")
                tab("Today")
                XCTAssertTrue(compose.waitForExistence(timeout: 8))
            }
            fill(compose, with: "A warm loaf on the walk home")
            XCTAssertTrue(app.buttons["Send"].waitForExistence(timeout: 5))
            XCTAssertFalse(app.buttons["Send my note"].exists)
            if turn == 1 {
                try capture("typing")
                app.terminate()
                if testInterruptions {
                    try marker("revoke")
                    _ = try await read("revoked")
                }
                launch()
                XCTAssertTrue(compose.waitForExistence(timeout: 12))
                XCTAssertTrue((compose.value as? String)?.contains("warm loaf") == true)
                if testInterruptions {
                    tap("record-note")
                    XCTAssertTrue(text("Microphone access is off").waitForExistence(timeout: 5))
                    try capture("denied")
                    tap("Dismiss message")
                    try marker("disconnect")
                    _ = try await read("offline")
                    tap("Send my note")
                    XCTAssertTrue(app.buttons["Retry sending"].waitForExistence(timeout: 10))
                    XCTAssertFalse(text("rosemary").exists)
                    try capture("pending")
                    app.terminate()
                    launch()
                    XCTAssertTrue(app.buttons["Retry sending"].waitForExistence(timeout: 12))
                    XCTAssertTrue((compose.value as? String)?.contains("warm loaf") == true)
                    try capture("offline-restored")
                    try marker("reconnect")
                    _ = try await read("online")
                }
            }
            if turn == 1 && testInterruptions {
                tap("Retry sending")
            } else if turn == 2 && app.buttons["Send"].exists {
                try capture("typing-dark")
                tap("Send")
            } else {
                tap("Send my note")
            }
            if turn == 1 {
                XCTAssertTrue(text("Sent and sealed").waitForExistence(timeout: 10))
                XCTAssertFalse(text("rosemary").exists)
                try capture("waiting")
                try marker("sealed-1")
                _ = try await read("replied-1")
            }
            XCTAssertTrue(text("rosemary").waitForExistence(timeout: 12))
            XCTAssertTrue(text("warm loaf").exists)
            // Synchronize on the committed response, never on the tap.
            if turn == 2 { try marker("replied-2") }
            try capture("reveal-\(turn)")
            tap("Favourite")
            XCTAssertTrue(app.buttons["Favourited"].waitForExistence(timeout: 8))
            tab("Memories")
            XCTAssertTrue(text("rosemary").waitForExistence(timeout: 12))
            try capture("memories-\(turn)")
            tap("Our Sunday Letter")
            let weekly = app.descendants(matching: .any)["sunday-text"].firstMatch
            XCTAssertTrue(weekly.waitForExistence(timeout: 8))
            XCTAssertTrue((weekly.value as? String)?.contains("warm loaf") == true)
            XCTAssertFalse((weekly.value as? String)?.contains("rosemary") == true)
            try capture("sunday-\(turn)")
            if turn == 1 {
                fill(weekly, with: "For our Sunday walk.\n\n")
                if app.buttons["Finish editing"].exists { tap("Finish editing") }
                tap("letter-done")
                tap("Our Sunday Letter")
                XCTAssertTrue(weekly.waitForExistence(timeout: 8))
                XCTAssertTrue((weekly.value as? String)?.contains("Sunday walk") == true)
            }
            tap("Review for sharing")
            XCTAssertTrue(app.buttons["Open share sheet"].waitForExistence(timeout: 8))
            let edit = app.buttons["Back to editing"].firstMatch
            XCTAssertTrue(edit.waitForExistence(timeout: 6))
            XCTAssertTrue(edit.isHittable, "Editing must be reachable without scrolling past the letter")
            try capture("review-\(turn)")
            edit.tap()
            tap("letter-done")
            tab("Us")
            try capture("us-\(turn)")
            _ = try await read("checked-\(turn)")
            if turn == 1 {
                XCTAssertTrue(app.buttons["Change date"].waitForExistence(timeout: 18))
                try capture("shared-visit")
                tap("Remove date")
                tap("Remove for both")
                XCTAssertTrue(app.buttons["Plan a visit"].waitForExistence(timeout: 10))
            } else {
                XCTAssertTrue(app.buttons["Plan a visit"].exists)
            }
            tap("unpair-start")
            tap("Unpair both accounts")
            XCTAssertTrue(app.buttons["Create an invitation"].waitForExistence(timeout: 12))
            try marker("ended-\(turn)")
            _ = try await read("denied-\(turn)")
        }
        tap("Sign out")
        XCTAssertTrue(app.buttons["Show me how"].waitForExistence(timeout: 12))
        if testInterruptions {
            app.terminate()
            try marker("restore-microphone-prompt")
            _ = try await read("prompt-restored")
        }
        try marker("finished")
    }
}
