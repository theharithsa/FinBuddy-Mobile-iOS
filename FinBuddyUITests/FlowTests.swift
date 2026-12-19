import XCTest

@MainActor final class FlowTests: XCTestCase {
    let app = XCUIApplication()

    override func setUp() async throws {
        continueAfterFailure = false
        app.launchArguments = ["-uiTesting","-fresh","-AppleLanguages","(en)","-AppleLocale","en_IN"]
        if ProcessInfo.processInfo.environment["FB_VERIFY_RUM"] == "1" {
            app.launchArguments.append("-verifyRUM")
        }
        if ProcessInfo.processInfo.environment["FB_MASK_DEBUG"] == "1" {
            app.launchEnvironment["DTXDebugMasking"] = "true"
            app.launchEnvironment["DTXDebugFrameHighlight"] = "true"
        }
        app.launch()
        XCTAssertTrue(button("googleSignIn").waitForExistence(timeout:25))
        XCTAssertTrue(button("googleSignIn").wait(for:\.isHittable,toEqual:true,timeout:8))
    }
    override func tearDown() async throws {
        if app.launchArguments.contains("-verifyRUM") && app.state == .runningForeground {
            XCUIDevice.shared.press(.home)
            try await Task.sleep(for: .seconds(7))
        }
    }
    private func button(_ id: String) -> XCUIElement {
        app.buttons.matching(identifier:id).firstMatch
    }
    private func tap(_ id:String) {
        let b = button(id)
        XCTAssertTrue(b.exists || b.waitForExistence(timeout:6),"Missing button \(id)")
        if !b.isHittable { app.swipeUp() }
        b.tap()
    }
    private func expect(_ text:String) {
        XCTAssertTrue(app.staticTexts[text].firstMatch.waitForExistence(timeout:6),"Missing text \(text)")
    }
    private func snap(_ name:String) {
        _ = app.wait(for:.runningForeground,timeout:2)
        Thread.sleep(forTimeInterval:0.72)
        let attachment = XCTAttachment(screenshot:app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
    private func type(_ id:String,_ value:String) {
        let field = app.textFields[id].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout:4))
        field.tap()
        field.typeText(value)
        if button("Done").isHittable { button("Done").tap() }
    }
    func testProfileSwitchAndRestore() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["FB_FIREBASE_EMULATORS"] == "1")
        app.terminate()
        app.launchArguments.append("-demoProfiles")
        app.launch()
        let profile = button("profile")
        XCTAssertTrue(profile.waitForExistence(timeout:40))
        XCTAssertTrue(profile.label.contains("Personal"))
        expect("₹51,310")
        snap("Personal")
        tap("profile")
        XCTAssertTrue(button("profileChoice2").waitForExistence(timeout:12))
        snap("Profiles")
        tap("profileChoice1")
        expect("₹24,000")
        XCTAssertTrue(profile.label.contains("Our home"))
        snap("Shared")
        tap("profile")
        XCTAssertTrue(button("inviteProfile").waitForExistence(timeout:5))
        tap("inviteProfile")
        XCTAssertTrue(app.textFields["inviteEmail"].waitForExistence(timeout:5))
        snap("Invite")
        app.navigationBars.buttons.element(boundBy:0).tap()
        tap("addProfile")
        snap("AddProfile")
        let field = app.textFields["profileName"].firstMatch
        field.tap()
        let keyboardTip = button("Continue")
        if keyboardTip.waitForExistence(timeout:1.2) && keyboardTip.isHittable { keyboardTip.tap() }
        field.typeText("Sunrise")
        XCTAssertEqual(field.value as? String,"Sunrise")
        if button("Done").isHittable { button("Done").tap() }
        tap("createProfile")
        XCTAssertTrue(button("firstIncome").waitForExistence(timeout:10))
        XCTAssertTrue(profile.label.contains("Sunrise"))
        if app.launchArguments.contains("-verifyRUM") {
            XCUIDevice.shared.press(.home)
            Thread.sleep(forTimeInterval:7)
        }
        app.terminate()
        app.launchArguments.removeAll { $0 == "-fresh" }
        app.launch()
        XCTAssertTrue(profile.waitForExistence(timeout:20))
        XCTAssertTrue(profile.wait(for:\.isHittable,toEqual:true,timeout:8))
        XCTAssertTrue(profile.label.contains("Sunrise"))
        tap("profile")
        tap("profileChoice0")
        expect("₹51,310")
        XCTAssertTrue(profile.label.contains("Personal"))
        tap("profile")
        tap("leave")
        // A swipe while the confirmation dialog is animating dismisses it.
        let confirmation = button("confirmLeave")
        XCTAssertTrue(confirmation.waitForExistence(timeout:6))
        XCTAssertTrue(confirmation.wait(for:\.isHittable,toEqual:true,timeout:6))
        confirmation.tap()
        tap("local")
        XCTAssertTrue(button("firstIncome").waitForExistence(timeout:8))
        XCTAssertFalse(profile.label.contains("Personal"))
        XCTAssertFalse(app.staticTexts["Maya"].exists)
        snap("Local")
    }

    func testIconOptions() throws {
        tap("sample")
        tap("tab3")
        tap("Settings")
        let ruby = button("badgeRuby")
        XCTAssertTrue(ruby.waitForExistence(timeout:6))
        if !ruby.isHittable || ruby.frame.maxY > app.frame.height - 60 { app.swipeUp() }
        snap("Icons")
        XCTAssertTrue(button("badgeClassic").exists)
        let midnight = button("badgeMidnight")
        XCTAssertTrue(midnight.exists)
        for target in [midnight,ruby] {
            if target.isSelected { continue }
            target.tap()
            // SpringBoard owns the acknowledgement even though a remote agent draws it.
            let springboard = XCUIApplication(bundleIdentifier:"com.apple.springboard")
            let ok = springboard.alerts.buttons["OK"].firstMatch
            if ok.waitForExistence(timeout:6) { ok.tap() }
            else if app.alerts.buttons["OK"].firstMatch.exists { app.alerts.buttons["OK"].firstMatch.tap() }
            XCTAssertTrue(target.wait(for:\.isSelected,toEqual:true,timeout:6))
            if target.identifier == "badgeMidnight" { snap("MidnightSelected") } else { snap("RubySelected") }
        }
    }

    func testGoogleWelcomeWithoutCredentialFields() {
        XCTAssertTrue(button("googleSignIn").waitForExistence(timeout:8))
        XCTAssertTrue(button("googleSignIn").label.contains("Continue with Google"))
        XCTAssertTrue(button("local").exists)
        XCTAssertFalse(app.secureTextFields.firstMatch.exists)
        XCTAssertFalse(button("connect").exists)
        snap("Welcome")
    }

    func testAppearanceAndPrivateSettings() {
        tap("sample")
        tap("tab3")
        tap("Settings")
        for name in ["Ocean","Rose"] { tap("accentChoice"); tap(name) }
        for name in ["Rounded","Serif","System"] { tap("fontChoice"); tap(name) }
        tap("privateMode")
        XCTAssertTrue(button("confirmPrivateMode").waitForExistence(timeout:6))
    }

    func testSampleExpenseAndPayment() {
        snap("Welcome")
        tap("sample")
        expect("₹45,560")
        snap("Home")
        tap("Hide amounts")
        XCTAssertFalse(app.staticTexts["₹45,560"].exists)
        tap("Show amounts")
        tap("addExpense")
        snap("Expense")
        type("amount","360")
        tap("category")
        tap("Food & Dining")
        let note = app.textViews["note"].firstMatch
        if note.exists {
            note.tap()
            note.typeText("Lunch at Udupi")
            if button("Done").isHittable { tap("Done") }
        } else { type("note","Lunch at Udupi") }
        tap("save")
        expect("₹45,200")
        tap("unpaidBill")
        snap("Payment")
        tap("pay")
        let due = button("metric2")
        XCTAssertTrue(due.waitForExistence(timeout: 5))
        XCTAssertTrue(due.label.contains("₹22,500") || app.staticTexts["₹22,500"].exists)
        expect("₹45,200")
        snap("Settled")
        tap("tab1")
        expect("₹16,300")
        snap("Expenses")
        tap("tab2")
        expect("₹2,25,000")
        snap("Savings")
        tap("plan")
        expect("₹76,622.97")
        snap("FinVision")
        Thread.sleep(forTimeInterval:1.5)
    }
    func testDevicePersistenceAndSampleIsolation() {
        tap("local")
        tap("firstIncome")
        type("amount","50000")
        type("name","Salary")
        tap("save")
        expect("₹50,000")
        XCUIDevice.shared.press(.home)
        app.terminate()
        app.launchArguments.removeAll { $0 == "-fresh" }
        app.launch()
        XCTAssertTrue(app.staticTexts["₹50,000"].firstMatch.waitForExistence(timeout: 25),
                      "Private balance should be restored after relaunch.")
        tap("profile")
        tap("leave")
        tap("Continue")
        tap("sample")
        expect("₹45,560")
        tap("profile")
        tap("leave")
        tap("Continue")
        tap("local")
        expect("₹50,000")
        XCTAssertFalse(app.staticTexts["₹45,560"].exists)
    }
    func testCompactBalanceAndQuickLinks() {
        tap("sample")
        expect("₹45,560")
        app.swipeUp()
        let compact = button("compactBalance")
        XCTAssertTrue(compact.waitForExistence(timeout: 4))
        snap("CompactBalance")
        compact.tap()
        XCTAssertTrue(compact.waitForNonExistence(timeout: 4))
        tap("metric0")
        expect("Income")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        tap("metric2")
        expect("Bills & EMIs")
        snap("Bills")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        tap("metric1")
        expect("Expenses")
    }

    func testSummaryAndPrivacyAtCurrentTextSize() {
        tap("sample")
        expect("₹45,560")
        snap("Summary")
        tap("Hide amounts")
        XCTAssertFalse(app.staticTexts["₹45,560"].exists)
        snap("Hidden")
        tap("Show amounts")
        tap("tab2")
        expect("₹2,25,000")
        snap("Holdings")
        tap("tab3")
        snap("Tools")
    }

    func testLiquidGlassTabs() {
        tap("sample")
        let tabs = (0..<4).map { button("tab\($0)") }
        XCTAssertTrue(tabs[0].waitForExistence(timeout: 8))
        for (index, name) in ["Home", "Expenses", "Savings", "More"].enumerated() {
            let item = tabs[index]
            XCTAssertEqual(item.label, name)
            XCTAssertTrue(item.isHittable)
            XCTAssertGreaterThanOrEqual(item.frame.width, 44)
            XCTAssertGreaterThanOrEqual(item.frame.height, 44)
        }
        XCTAssertTrue(tabs[0].isSelected)
        snap("HomeTabs")
        tabs[0].press(forDuration: 0.65, thenDragTo: tabs[2], withVelocity: .slow, thenHoldForDuration: 0.45)
        XCTAssertTrue(tabs[2].wait(for: \.isSelected, toEqual: true, timeout: 5))
        expect("₹2,25,000")
        snap("SavingsTabs")
        for index in [3, 1, 0] {
            tabs[index].tap()
            XCTAssertTrue(tabs[index].wait(for: \.isSelected, toEqual: true, timeout: 5))
        }
        XCTAssertFalse(tabs[1].isSelected)
        XCTAssertTrue(button("addExpense").isHittable)
        expect("₹45,560")
    }

    func testNavigationAndMonth() {
        tap("sample")
        tap("month")
        tap("This month")
        tap("tab3")
        snap("More")
        tap("Budgets")
        expect("Budgets")
        snap("Budgets")
        app.navigationBars.buttons.element(boundBy:0).tap()
        tap("Settings")
        expect("Settings")
        snap("Settings")
    }

    func testExpenseMaintenanceAndFilters() {
        tap("sample")
        tap("tab1")
        tap("Filter expenses")
        expect("Filters")
        tap("Reset filters")
        app.buttons.matching(NSPredicate(format:"label BEGINSWITH 'Show '")).firstMatch.tap()
        tap("entry-expenses")
        tap("save")
        expect("₹12,740")
        tap("entry-expenses")
        tap("Delete expense")
        tap("Delete")
        XCTAssertFalse(app.staticTexts["₹12,740"].firstMatch.waitForExistence(timeout: 1))
    }

    func testPrivacyControls() async throws {
        tap("sample")
        tap("tab3")
        tap("Settings")
        let usage = app.switches["monitorUsage"].firstMatch
        let replay = app.switches["monitorReplay"].firstMatch
        XCTAssertTrue(usage.waitForExistence(timeout: 5))
        XCTAssertTrue(replay.exists)
        guard app.launchArguments.contains("-verifyRUM") else {
            XCTAssertEqual(usage.value as? String, "0")
            XCTAssertEqual(replay.value as? String, "0")
            return
        }
        XCTAssertEqual(usage.value as? String, "1")
        XCTAssertEqual(replay.value as? String, "1")
        if !usage.isHittable || usage.frame.maxY > app.frame.height-80 { app.swipeUp() }
        usage.coordinate(withNormalizedOffset: CGVector(dx: 0.9,dy: 0.5)).tap()
        waitForPreference(usage)
        XCTAssertEqual(usage.value as? String, "0")
        XCTAssertEqual(replay.value as? String, "0")
        XCTAssertFalse(replay.isEnabled)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        tap("tab0")
        tap("Hide amounts")
        tap("Show amounts")
        tap("tab2")
        expect("₹2,25,000")
        tap("tab3")
        tap("Settings")
        XCTAssertEqual(usage.value as? String, "0")
    }

    private func waitForPreference(_ usage: XCUIElement) {
        let back = app.navigationBars.buttons.element(boundBy: 0)
        XCTAssertTrue(back.waitForExistence(timeout: 45))
        XCTAssertTrue(usage.waitForExistence(timeout: 45))
        XCTAssertTrue(usage.wait(for: \.isEnabled, toEqual: true, timeout: 45))
    }

    func testReplayOptOutKeepsUsage() throws {
        try XCTSkipUnless(app.launchArguments.contains("-verifyRUM"), "Requires supervised monitoring test")
        tap("sample")
        tap("tab3")
        tap("Settings")
        let usage = app.switches["monitorUsage"].firstMatch
        let replay = app.switches["monitorReplay"].firstMatch
        XCTAssertTrue(replay.waitForExistence(timeout: 5))
        XCTAssertEqual(replay.value as? String, "1")
        if !replay.isHittable || replay.frame.maxY > app.frame.height-80 { app.swipeUp() }
        replay.coordinate(withNormalizedOffset: CGVector(dx: 0.9,dy: 0.5)).tap()
        waitForPreference(usage)
        XCTAssertEqual(usage.value as? String, "1")
        XCTAssertEqual(replay.value as? String, "0")
        XCTAssertTrue(replay.isEnabled)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        tap("tab0")
        tap("Hide amounts")
        tap("Show amounts")
        tap("tab2")
        expect("₹2,25,000")
        tap("tab3")
        tap("Settings")
        XCTAssertEqual(replay.value as? String, "0")
        XCTAssertEqual(usage.value as? String, "1")
    }

    private func changePrivateMode(entering: Bool) {
        let mode = button("privateMode")
        XCTAssertTrue(mode.waitForExistence(timeout: 12))
        XCTAssertTrue(mode.wait(for: \.isEnabled, toEqual: true, timeout: 12))
        mode.tap()
        if entering { snap("PrivateDetails") }
        let change = button("confirmPrivateMode")
        XCTAssertTrue(change.waitForExistence(timeout: 6))
        XCTAssertTrue(change.label.contains(entering ? "Open Private Mode" : "Leave Private Mode"))
        change.tap()
    }

    func testPrivateModeFromSettings() {
        tap("sample")
        expect("₹45,560")
        tap("tab3")
        tap("Settings")
        snap("PrivateOption")
        changePrivateMode(entering: true)
        XCTAssertTrue(button("firstIncome").waitForExistence(timeout: 45))
        XCTAssertFalse(app.staticTexts["₹45,560"].exists)
        snap("PrivateHome")
        tap("firstIncome")
        type("amount","31000")
        type("name","Offline income")
        tap("save")
        expect("₹31,000")
        tap("addExpense")
        type("amount","725")
        tap("category")
        tap("Food & Dining")
        let note = app.textViews["note"].firstMatch
        if note.exists {
            note.tap()
            note.typeText("Offline lunch")
            if button("Done").isHittable { tap("Done") }
        } else { type("note","Offline lunch") }
        tap("save")
        expect("₹30,275")
        snap("PrivateBalance")
        app.terminate()
        app.launchArguments.removeAll { $0 == "-fresh" }
        app.launch()
        expect("₹30,275")
        tap("tab3")
        tap("Settings")
        let privateMode = button("privateMode")
        XCTAssertTrue(privateMode.waitForExistence(timeout: 5))
        XCTAssertEqual(privateMode.value as? String,"On")
        for id in ["monitorUsage","monitorReplay"] {
            let setting = app.switches[id].firstMatch
            XCTAssertTrue(setting.waitForExistence(timeout: 5))
            let monitored = app.launchArguments.contains("-verifyRUM")
            XCTAssertEqual(setting.value as? String, monitored ? "1" : "0")
            if monitored { XCTAssertTrue(setting.isEnabled) }
        }
        XCTAssertFalse(button("Developer options").exists)
        snap("PrivateSettings")
        changePrivateMode(entering: false)
        tap("sample")
        XCTAssertTrue(app.staticTexts["₹45,560"].firstMatch.waitForExistence(timeout: 45))
        XCTAssertFalse(app.staticTexts["₹30,275"].exists)
    }
}
