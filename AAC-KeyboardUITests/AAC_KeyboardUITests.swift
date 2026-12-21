//
//  AAC_KeyboardUITests.swift
//  AAC-KeyboardUITests
//
//  Checks the main screens still work: the first-launch setup guide, adding, editing,
//  and deleting a word, resetting the word bank, and the Customize preview.
//  Each test starts from a fresh install (see the launch options in AAC_KeyboardApp).
//

import XCTest

final class MainScreensUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-resetForUITests", "-skipOnboarding"]
    }

    override func tearDownWithError() throws {
        app = nil
    }

    // MARK: - First launch

    @MainActor
    func testSetupGuideShowsOnFirstLaunchAndThenGoesAway() throws {
        app.launchArguments = ["-resetForUITests"]
        app.launch()

        // The privacy agreement comes first, with a link to the policy before Agree.
        let agree = app.buttons["privacyAgree"]
        XCTAssertTrue(agree.waitForExistence(timeout: 5), "The privacy agreement should show on first launch")
        XCTAssertTrue(app.links["agreementPrivacyPolicyLink"].exists || app.buttons["agreementPrivacyPolicyLink"].exists)
        agree.tap()

        let continueButton = app.buttons["onboardingContinue"]
        XCTAssertTrue(continueButton.waitForExistence(timeout: 5), "The setup guide should show on first launch")
        XCTAssertTrue(app.staticTexts["Welcome to Expressive Keyboard"].waitForExistence(timeout: 3))

        // Step through to the end.
        XCTAssertTrue(continueButton.waitForHittable())
        continueButton.tap()
        XCTAssertTrue(app.staticTexts["Add the Keyboard"].waitForExistence(timeout: 3))
        continueButton.tap()
        XCTAssertTrue(app.staticTexts["Turn On Full Access"].waitForExistence(timeout: 3))
        continueButton.tap()
        XCTAssertTrue(app.staticTexts["Try It Out"].waitForExistence(timeout: 3))
        continueButton.tap()
        XCTAssertTrue(app.staticTexts["A Few Tips"].waitForExistence(timeout: 3))
        XCTAssertEqual(continueButton.label, "Get Started")
        continueButton.tap()

        XCTAssertTrue(revealSearchField(), "The Word Bank should show after the guide")

        // It doesn't come back on the next launch.
        app.terminate()
        app.launchArguments = []
        app.launch()
        XCTAssertTrue(revealSearchField())
        XCTAssertFalse(app.buttons["onboardingContinue"].exists)
        XCTAssertFalse(app.buttons["privacyAgree"].exists)
    }

    @MainActor
    func testSetupGuideCanBeSkipped() throws {
        app.launchArguments = ["-resetForUITests"]
        app.launch()

        let agree = app.buttons["privacyAgree"]
        XCTAssertTrue(agree.waitForExistence(timeout: 5))
        agree.tap()

        let skip = app.buttons["onboardingSkip"]
        XCTAssertTrue(skip.waitForExistence(timeout: 5))
        skip.tap()
        XCTAssertTrue(revealSearchField())
    }

    // MARK: - Words

    @MainActor
    func testAddingAWord() throws {
        app.launch()
        addWord("purple dinosaur")

        // Searching now finds it in the word bank.
        XCTAssertTrue(searchResult("purple dinosaur").waitForExistence(timeout: 5))
    }

    @MainActor
    func testEditingAWord() throws {
        app.launch()
        addWord("old name")

        let result = searchResult("old name")
        XCTAssertTrue(result.waitForExistence(timeout: 5))
        result.tap()

        let textField = app.textFields["wordTextField"]
        XCTAssertTrue(textField.waitForExistence(timeout: 5))
        XCTAssertEqual(textField.value as? String, "old name")
        textField.replaceText(with: "new name")
        app.buttons["saveButton"].tap()

        search("new name")
        XCTAssertTrue(searchResult("new name").waitForExistence(timeout: 5))
        search("old name")
        XCTAssertFalse(searchResult("old name").waitForExistence(timeout: 2))
    }

    @MainActor
    func testCancellingAnEditAsksBeforeDiscarding() throws {
        app.launch()
        addWord("keep me")

        let result = searchResult("keep me")
        XCTAssertTrue(result.waitForExistence(timeout: 5))
        result.tap()

        let textField = app.textFields["wordTextField"]
        XCTAssertTrue(textField.waitForExistence(timeout: 5))
        textField.replaceText(with: "changed")
        app.buttons["cancelButton"].firstMatch.tap()

        // Cancelling with changes asks first; discarding keeps the original word.
        let discard = app.buttons["discardChanges"].firstMatch
        XCTAssertTrue(discard.waitForExistence(timeout: 5))
        discard.tap()
        XCTAssertTrue(textField.waitForNonExistence(timeout: 5), "The editor should close")

        search("keep me")
        XCTAssertTrue(searchResult("keep me").waitForExistence(timeout: 5))
    }

    @MainActor
    func testDeletingAWord() throws {
        app.launch()
        addWord("delete me")

        let result = searchResult("delete me")
        XCTAssertTrue(result.waitForExistence(timeout: 5))
        result.tap()

        // The button is at the bottom of the editor, which only loads rows as they scroll in.
        XCTAssertTrue(app.textFields["wordTextField"].waitForExistence(timeout: 5))
        let delete = app.buttons["deleteWordButton"]
        delete.scrollIntoView(swipingOn: app.collectionViews.containing(.textField, identifier: "wordTextField").firstMatch)
        XCTAssertTrue(delete.waitForExistence(timeout: 5))
        delete.tap()
        // Deleting asks first.
        let confirm = app.buttons["confirmDelete"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()

        XCTAssertTrue(searchResult("delete me").waitForNonExistence(timeout: 5))
    }

    // MARK: - Resetting

    @MainActor
    func testResettingTheWordBankRemovesCustomWords() throws {
        app.launch()
        addWord("reset me")
        XCTAssertTrue(searchResult("reset me").waitForExistence(timeout: 5))

        // Relaunch (keeping the data) so the search field isn't active.
        app.terminate()
        app.launchArguments = ["-skipOnboarding"]
        app.launch()

        openScreen("Settings")
        let reset = app.buttons["reset-wordBank"]
        reset.scrollIntoView(swipingOn: settingsForm)
        reset.tap()
        let confirm = app.buttons["confirmReset"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()

        openScreen("Word Bank")
        search("reset me")
        XCTAssertFalse(searchResult("reset me").waitForExistence(timeout: 2))
        XCTAssertTrue(app.buttons["Add “reset me” as a New Word"].exists)
    }

    @MainActor
    func testResettingSettingsRestoresDefaults() throws {
        app.launch()

        openScreen("Customize")
        let extraLarge = app.buttons["Extra large"]
        XCTAssertTrue(extraLarge.waitForExistence(timeout: 5))
        extraLarge.tap()
        XCTAssertTrue(extraLarge.isSelected)

        openScreen("Settings")
        let reset = app.buttons["reset-settings"]
        reset.scrollIntoView(swipingOn: settingsForm)
        reset.tap()
        let confirm = app.buttons["confirmReset"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()

        openScreen("Customize")
        XCTAssertTrue(app.buttons["Large"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Large"].isSelected, "Large is the default button size")
        XCTAssertFalse(app.buttons["Extra large"].isSelected)
    }

    // MARK: - Customize

    @MainActor
    func testCustomizeShowsALivePreview() throws {
        app.launch()
        openScreen("Customize")

        XCTAssertTrue(app.otherElements["Keyboard preview"].waitForExistence(timeout: 5)
                      || app.descendants(matching: .any)["Keyboard preview"].waitForExistence(timeout: 1))
        XCTAssertTrue(app.switches["Show Pictures"].exists || app.switches["Show Pictures"].waitForExistence(timeout: 2))

        // The preview's space key is part of the live keyboard.
        XCTAssertTrue(app.buttons["Space"].exists)
    }

    // MARK: - Helpers

    private var searchField: XCUIElement {
        app.searchFields["Find or add a word"]
    }

    /// Something inside the Settings form, to swipe on. Swiping the middle of the window
    /// would miss the form when the sidebar shows beside it (iPad, unfolded iPhone Duo).
    private var settingsForm: XCUIElement {
        XCTAssertTrue(app.buttons["Keyboard Setup Guide"].waitForExistence(timeout: 5))
        // The form is the rightmost list (the sidebar's list is on the left).
        let lists = app.collectionViews.allElementsBoundByIndex.filter { $0.exists && !$0.frame.isEmpty }
        return lists.max { $0.frame.maxX < $1.frame.maxX } ?? app.collectionViews.firstMatch
    }

    private func searchResult(_ text: String) -> XCUIElement {
        app.buttons["searchResult-\(text)"]
    }

    /// On iPhone the search field hides above the list until you pull the list down.
    @discardableResult
    private func revealSearchField() -> Bool {
        if searchField.waitForExistence(timeout: 3) { return true }
        for _ in 0..<3 {
            app.collectionViews.firstMatch.swipeDown()
            if searchField.waitForExistence(timeout: 2) { return true }
        }
        return false
    }

    /// Types into the Word Bank search, replacing whatever was there.
    private func search(_ text: String) {
        XCTAssertTrue(revealSearchField())
        searchField.tap()
        // Clear with the field's own button; deleting character by character can leave
        // stray letters if the cursor isn't at the end.
        let clear = searchField.buttons["Clear text"]
        if clear.exists { clear.tap() }
        searchField.typeText(text)
    }

    /// Adds a word through the search's "Add as a New Word" button and saves it.
    private func addWord(_ text: String) {
        search(text)
        let add = app.buttons["Add “\(text)” as a New Word"]
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        add.tap()

        let textField = app.textFields["wordTextField"]
        XCTAssertTrue(textField.waitForExistence(timeout: 5))
        XCTAssertEqual(textField.value as? String, text, "The new word starts with the search text")
        let save = app.buttons["saveButton"]
        XCTAssertTrue(save.isEnabled)
        save.tap()
        XCTAssertTrue(save.waitForNonExistence(timeout: 5), "The editor should close after saving")
    }

    /// Opens a screen from the tab bar (iPhone, including the iPhone Duo, whose tabs can sit
    /// on the side) or the sidebar buttons (iPad).
    private func openScreen(_ name: String) {
        let tab = app.tabBars.buttons[name]
        let button = app.buttons[name].firstMatch
        if tab.waitForExistence(timeout: 3) {
            tab.tap()
        } else if button.exists {
            button.tap()
        } else if name != "Word Bank" {
            XCTFail("Couldn't find \(name)")
        }
        // On iPad the word bank is the sidebar, which is always showing, so there's no
        // "Word Bank" button to tap.
    }
}

private extension XCUIElement {
    /// Waits until the element can be tapped.
    func waitForHittable(timeout: TimeInterval = 5) -> Bool {
        let predicate = NSPredicate(format: "hittable == true")
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: self)
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
    }

    /// Clears a text field and types new text.
    func replaceText(with text: String) {
        tap()
        if let current = value as? String, !current.isEmpty, current != placeholderValue {
            typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count))
        }
        typeText(text)
    }

    /// Swipes up on `anchor` (a list, or something in it) until this element is on screen.
    func scrollIntoView(swipingOn anchor: XCUIElement, maxSwipes: Int = 10) {
        var swipes = 0
        while !(exists && isHittable) && swipes < maxSwipes {
            anchor.swipeUp()
            swipes += 1
        }
    }
}

final class LaunchPerformanceUITests: XCTestCase {
    @MainActor
    func testLaunchPerformance() throws {
        measure(metrics: [XCTApplicationLaunchMetric()]) {
            let app = XCUIApplication()
            app.launchArguments = ["-skipOnboarding"]
            app.launch()
        }
    }
}
