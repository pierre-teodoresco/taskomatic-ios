import XCTest

/// End-to-end flows for domains, the inbox, the weekly review and the anticipation view.
final class AnticipationUITests: XCTestCase {
  override func setUpWithError() throws { continueAfterFailure = false }

  @MainActor
  private func launch(reset: Bool = true) -> XCUIApplication {
    let app = XCUIApplication()
    app.launchArguments =
      ["--ui-testing", "-AppleLanguages", "(fr)", "-AppleLocale", "fr_FR"]
      + (reset ? ["--reset-test-store"] : [])
    app.launch()
    XCTAssertTrue(app.textFields["quickAdd"].waitForExistence(timeout: 10))
    return app
  }

  @MainActor
  private func quickAdd(_ title: String, in app: XCUIApplication) {
    let field = app.textFields["quickAdd"]
    field.tap()
    field.typeText(title)
    app.buttons["quickAddSubmit"].tap()
    XCTAssertTrue(app.buttons["taskTitle.\(title)"].waitForExistence(timeout: 3))
  }

  @MainActor
  private func element(_ identifier: String, in app: XCUIApplication) -> XCUIElement {
    app.descendants(matching: .any)[identifier].firstMatch
  }

  /// The open menu is the most recent presentation, so its item is the last element with
  /// this label (a filter chip behind the sheet can share it).
  @MainActor
  private func menuItem(_ label: String, in app: XCUIApplication) -> XCUIElement {
    let matches = app.buttons.matching(NSPredicate(format: "label == %@", label))
    XCTAssertTrue(matches.firstMatch.waitForExistence(timeout: 3))
    return matches.element(boundBy: matches.count - 1)
  }

  @MainActor
  func testIdeaIsCapturedThenOrganizedIntoADomainTaskWithANextAction() throws {
    let app = launch()
    let field = app.textFields["quickAdd"]
    field.tap()
    field.typeText("Week-end à deux")
    // The lightbulb keeps the draft as an idea instead of a task.
    app.buttons["quickIdea"].tap()
    XCTAssertFalse(app.buttons["taskTitle.Week-end à deux"].waitForExistence(timeout: 1))

    app.buttons["open.inbox"].tap()
    let idea = app.buttons["idea.Week-end à deux"]
    XCTAssertTrue(idea.waitForExistence(timeout: 3))
    idea.tap()

    let next = element("editorNextAction", in: app)
    XCTAssertTrue(next.waitForExistence(timeout: 3))
    next.tap()
    next.typeText("Comparer trois destinations depuis Toulouse")
    element("domainPicker", in: app).tap()
    menuItem("Couple", in: app).tap()
    app.swipeUp()
    app.buttons["organizeIdea"].tap()

    XCTAssertTrue(idea.waitForNonExistence(timeout: 3))
    app.navigationBars.buttons.element(boundBy: 0).tap()
    app.buttons["domainFilter.Couple"].tap()
    let task = app.buttons["taskTitle.Week-end à deux"]
    XCTAssertTrue(task.waitForExistence(timeout: 3))
    XCTAssertTrue(task.label.contains("Comparer trois destinations depuis Toulouse"), task.label)
    app.buttons["domainFilter.Maison"].tap()
    XCTAssertTrue(task.waitForNonExistence(timeout: 3))
  }

  @MainActor
  func testWeeklyReviewPrioritiesAppearOnHomeAndPersist() throws {
    let app = launch()
    quickAdd("Appeler la banque", in: app)
    quickAdd("Ranger le garage", in: app)

    app.buttons["openReview"].tap()
    let next = app.buttons["reviewNext"]
    XCTAssertTrue(next.waitForExistence(timeout: 3))
    next.tap()
    next.tap()
    next.tap()
    let choice = app.buttons["choosePriority.Appeler la banque"]
    XCTAssertTrue(choice.waitForExistence(timeout: 3))
    choice.tap()
    XCTAssertTrue(app.staticTexts["1 sur 3 choisies"].waitForExistence(timeout: 3))
    next.tap()

    XCTAssertTrue(app.buttons["priority.Appeler la banque"].waitForExistence(timeout: 3))
    XCTAssertFalse(app.buttons["priority.Ranger le garage"].exists)
    app.terminate()
    let relaunched = launch(reset: false)
    XCTAssertTrue(
      relaunched.buttons["priority.Appeler la banque"].waitForExistence(timeout: 5))
  }

  @MainActor
  func testDatedTaskShowsInAnticipationAndAsToPrepare() throws {
    let app = launch()
    app.buttons["newTaskDetails"].tap()
    let title = element("editorTitle", in: app)
    XCTAssertTrue(title.waitForExistence(timeout: 5))
    title.tap()
    title.typeText("Renouveler le passeport")
    let toggle = app.switches["dueToggle"]
    if !toggle.exists { app.swipeUp() }
    toggle.switches.firstMatch.tap()
    // Due in a week by default; preparing two weeks ahead opens the window now.
    element("leadPicker", in: app).tap()
    menuItem("2 semaines avant", in: app).tap()
    app.buttons["saveTask"].tap()

    let row = app.buttons["taskTitle.Renouveler le passeport"]
    XCTAssertTrue(row.waitForExistence(timeout: 3))
    app.buttons["open.anticipation"].tap()
    let entry = app.buttons["attention.Renouveler le passeport"]
    XCTAssertTrue(entry.waitForExistence(timeout: 3))
    XCTAssertTrue(entry.label.contains("À préparer"), entry.label)
    XCTAssertTrue(app.staticTexts["Dans les 7 prochains jours"].exists)
  }

  @MainActor
  func testCustomDomainCanBeCreatedAndReceiveATask() throws {
    let app = launch()
    app.buttons["open.domains"].tap()
    app.buttons["addDomain"].tap()
    let name = app.textFields["domainName"]
    XCTAssertTrue(name.waitForExistence(timeout: 3))
    name.tap()
    name.typeText("Voiture")
    app.buttons["car"].tap()
    app.buttons["saveDomain"].tap()

    let domain = app.buttons["domain.Voiture"]
    XCTAssertTrue(domain.waitForExistence(timeout: 3))
    domain.tap()
    app.buttons["domainAddTask"].tap()
    let title = element("editorTitle", in: app)
    XCTAssertTrue(title.waitForExistence(timeout: 5))
    title.typeText("Contrôle technique")
    app.buttons["saveTask"].tap()
    XCTAssertTrue(app.buttons["taskTitle.Contrôle technique"].waitForExistence(timeout: 3))
    app.buttons["domainMarkReviewed"].tap()
    XCTAssertTrue(app.staticTexts["1 tâche active"].waitForExistence(timeout: 3))
  }
}
