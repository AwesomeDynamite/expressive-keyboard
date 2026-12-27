//
//  Expressive_KeyboardUITests.swift
//  Expressive-KeyboardUITests
//
//  Checks the main screens still work: the first-launch setup guide, adding, editing,
//  and deleting a word, resetting the word bank, and the Customize preview.
//  Each test starts from a fresh install (see the launch options in Expressive_KeyboardApp).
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
        XCTAssertTrue(app.staticTexts["How the Keyboard Works"].waitForExistence(timeout: 3))
        continueButton.tap()
        // Devices that support Apple Intelligence get an On-Device AI step next.
        if app.staticTexts["On-Device AI"].waitForExistence(timeout: 2) {
            continueButton.tap()
        }
        XCTAssertTrue(app.staticTexts["A Few Tips"].waitForExistence(timeout: 3))
        continueButton.tap()
        XCTAssertTrue(app.staticTexts["Getting Around"].waitForExistence(timeout: 3))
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
        // Drag inside the editor, just under its title bar, which stays put while the form
        // scrolls. (Swiping the text field only moves its cursor, rows scroll out of view,
        // and on iPad the sheet sits over the sidebar's list.)
        let titleBar = app.navigationBars["Edit Word"]
        XCTAssertTrue(titleBar.waitForExistence(timeout: 5))
        var drags = 0
        while !(delete.exists && delete.isHittable) && drags < 10 {
            let start = titleBar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 4))
            let end = titleBar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 1.2))
            start.press(forDuration: 0.05, thenDragTo: end)
            drags += 1
        }
        XCTAssertTrue(delete.waitForExistence(timeout: 5))
        delete.tap()
        // Deleting asks first.
        let confirm = app.buttons["confirmDelete"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()

        XCTAssertTrue(searchResult("delete me").waitForNonExistence(timeout: 5))
    }

    @MainActor
    func testRecoveringAndDeletingFromRecentlyDeleted() throws {
        app.launch()
        addWord("bring back")
        addWord("gone for good")
        deleteFromEditor("bring back")
        deleteFromEditor("gone for good")

        // Relaunch (keeping the data) so the search isn't active.
        app.terminate()
        app.launchArguments = ["-skipOnboarding"]
        app.launch()

        let recentlyDeleted = sidebarItem("Recently Deleted")
        recentlyDeleted.scrollIntoView(swipingOn: app.collectionViews.firstMatch)
        recentlyDeleted.tap()

        // Recover: the sheet closes and the word leaves Recently Deleted.
        let bringBack = deletedTile("bring back")
        XCTAssertTrue(bringBack.waitForExistence(timeout: 5))
        bringBack.tap()
        let recover = app.buttons["recoverDeletedItem"]
        XCTAssertTrue(recover.waitForExistence(timeout: 5))
        recover.tap()
        XCTAssertTrue(recover.waitForNonExistence(timeout: 5), "The sheet should close")
        XCTAssertTrue(bringBack.waitForNonExistence(timeout: 5), "The word should leave Recently Deleted")

        // Delete Now: same, and the other word is gone for good.
        let goneForGood = deletedTile("gone for good")
        XCTAssertTrue(goneForGood.waitForExistence(timeout: 5))
        goneForGood.tap()
        let deleteNow = app.buttons["deleteDeletedItemNow"]
        XCTAssertTrue(deleteNow.waitForExistence(timeout: 5))
        deleteNow.tap()
        XCTAssertTrue(deleteNow.waitForNonExistence(timeout: 5), "The sheet should close")
        XCTAssertTrue(goneForGood.waitForNonExistence(timeout: 5))

        // The recovered word is back in the word bank.
        app.terminate()
        app.launch()
        search("bring back")
        XCTAssertTrue(searchResult("bring back").waitForExistence(timeout: 5))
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

        openResetPage()
        let reset = app.buttons["reset-wordBank"]
        reset.scrollIntoView(swipingOn: visibleList)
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
    func testResetEverythingStartsOverLikeANewInstall() throws {
        app.launch()
        openResetPage()
        let reset = app.buttons["reset-everything"]
        reset.scrollIntoView(swipingOn: visibleList)
        reset.tap()
        let confirm = app.buttons["confirmReset"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()

        // The privacy agreement and then the setup guide come back, like on first launch.
        let agree = app.buttons["privacyAgree"]
        XCTAssertTrue(agree.waitForExistence(timeout: 5), "Reset Everything should show the privacy agreement again")
        agree.tap()
        XCTAssertTrue(app.buttons["onboardingContinue"].waitForExistence(timeout: 5), "The setup guide should follow")
    }

    @MainActor
    func testResettingSettingsRestoresDefaults() throws {
        app.launch()

        openScreen("Customize")
        // The default size depends on the device (Large on iPhone, Extra large on iPad and
        // iPhone Duo), so note whichever is selected, then pick another.
        let sizes = ["Small", "Medium", "Large", "Extra large", "Extra extra large"]
        XCTAssertTrue(app.buttons["Small"].waitForExistence(timeout: 5))
        let defaultSize = try XCTUnwrap(sizes.first { app.buttons[$0].isSelected }, "A size should be selected")
        let small = app.buttons["Small"]
        small.tap()
        XCTAssertTrue(small.isSelected)

        openResetPage()
        let reset = app.buttons["reset-settings"]
        reset.scrollIntoView(swipingOn: visibleList)
        reset.tap()
        let confirm = app.buttons["confirmReset"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()

        openScreen("Customize")
        XCTAssertTrue(app.buttons[defaultSize].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons[defaultSize].isSelected, "\(defaultSize) is the default button size here")
        XCTAssertFalse(small.isSelected)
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
        return visibleList
    }

    /// The list on screen; the rightmost one if a sidebar shows beside it.
    private var visibleList: XCUIElement {
        let lists = app.collectionViews.allElementsBoundByIndex.filter { $0.exists && !$0.frame.isEmpty }
        return lists.max { $0.frame.maxX < $1.frame.maxX } ?? app.collectionViews.firstMatch
    }

    /// Settings › Reset.
    private func openResetPage() {
        openScreen("Settings")
        let link = app.buttons["resetLink"]
        link.scrollIntoView(swipingOn: settingsForm)
        link.tap()
        XCTAssertTrue(app.navigationBars["Reset"].waitForExistence(timeout: 5))
    }

    private func deletedTile(_ text: String) -> XCUIElement {
        app.buttons.containing(NSPredicate(format: "label BEGINSWITH %@", text)).firstMatch
    }

    /// Opens a word from search and deletes it in the editor.
    private func deleteFromEditor(_ text: String) {
        search(text)
        let result = searchResult(text)
        XCTAssertTrue(result.waitForExistence(timeout: 5))
        result.tap()
        XCTAssertTrue(app.textFields["wordTextField"].waitForExistence(timeout: 5))
        let delete = app.buttons["deleteWordButton"]
        let titleBar = app.navigationBars["Edit Word"]
        XCTAssertTrue(titleBar.waitForExistence(timeout: 5))
        var drags = 0
        while !(delete.exists && delete.isHittable) && drags < 10 {
            let start = titleBar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 4))
            let end = titleBar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 1.2))
            start.press(forDuration: 0.05, thenDragTo: end)
            drags += 1
        }
        delete.tap()
        let confirm = app.buttons["confirmDelete"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        XCTAssertTrue(result.waitForNonExistence(timeout: 5))
    }

    private func searchResult(_ text: String) -> XCUIElement {
        app.buttons["searchResult-\(text)"]
    }

    /// On iPhone the search field hides above the list until you pull the list down.
    /// On iPad it's on the sidebar's Search page.
    @discardableResult
    private func revealSearchField() -> Bool {
        if searchField.waitForExistence(timeout: 3) { return true }
        let searchPage = sidebarItem("Search")
        if searchPage.exists {
            searchPage.tap()
            if searchField.waitForExistence(timeout: 3) { return true }
        }
        for _ in 0..<3 {
            app.collectionViews.firstMatch.swipeDown()
            if searchField.waitForExistence(timeout: 2) { return true }
        }
        return false
    }

    /// Types into the Word Bank search, replacing whatever was there.
    private func search(_ text: String) {
        XCTAssertTrue(revealSearchField())
        focusSearchField()
        // Clear with the field's own button; deleting character by character can leave
        // stray letters if the cursor isn't at the end. On iPad clearing also ends the
        // search, so focus the field again afterward.
        let clear = searchField.buttons["Clear text"]
        if clear.exists {
            clear.tap()
            focusSearchField()
        }
        searchField.typeText(text)
    }

    /// Taps the search field until it has keyboard focus.
    private func focusSearchField() {
        for _ in 0..<4 {
            if searchField.hasFocus { return }
            searchField.tap()
            if searchField.waitForFocus(timeout: 1) { return }
        }
        XCTFail("The search field never got keyboard focus")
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
    /// on the side) or the sidebar (iPad).
    private func openScreen(_ name: String) {
        let tab = app.tabBars.buttons[name]
        if tab.waitForExistence(timeout: 3) {
            tab.tap()
            return
        }
        // The iPad sidebar's Customize and Settings rows.
        let sidebarRow = app.buttons["sidebar-\(name.lowercased())"]
        if sidebarRow.exists {
            sidebarRow.tap()
            return
        }
        let item = sidebarItem(name)
        if item.exists {
            item.tap()
        } else if name != "Word Bank" {
            XCTFail("Couldn't find \(name)")
        }
        // On iPad the word bank's pages are in the sidebar, so there's no "Word Bank" item.
    }

    /// A row in the iPad sidebar (or a button elsewhere) whose label starts with `name`.
    private func sidebarItem(_ name: String) -> XCUIElement {
        let predicate = NSPredicate(format: "label BEGINSWITH %@", name)
        let queries = [
            app.buttons.matching(predicate),
            app.buttons.containing(predicate),
            app.cells.matching(predicate),
            app.cells.containing(predicate),
            app.staticTexts.matching(predicate),
        ]
        // Give the screen a moment to settle, then take the first kind that's there.
        _ = queries[0].firstMatch.waitForExistence(timeout: 2)
        for query in queries where query.firstMatch.exists {
            return query.firstMatch
        }
        return queries[0].firstMatch
    }
}

private extension XCUIElement {
    /// Waits until the element can be tapped.
    func waitForHittable(timeout: TimeInterval = 5) -> Bool {
        let predicate = NSPredicate(format: "hittable == true")
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: self)
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
    }

    /// Whether the element has keyboard focus.
    var hasFocus: Bool {
        (value(forKey: "hasKeyboardFocus") as? Bool) ?? false
    }

    /// Waits until the element has keyboard focus.
    func waitForFocus(timeout: TimeInterval) -> Bool {
        let predicate = NSPredicate(format: "hasKeyboardFocus == true")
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
