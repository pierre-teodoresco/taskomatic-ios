import XCTest

final class TaskomaticUITests: XCTestCase {
  override func setUpWithError() throws { continueAfterFailure = false }
  @MainActor
  func testTaskCanBeCreatedCompletedRestoredAndSurvivesRelaunch() throws {
    let app = XCUIApplication()
    app.launchArguments = [
      "--ui-testing", "--reset-test-store", "-AppleLanguages", "(fr)", "-AppleLocale", "fr_FR",
    ]
    app.launch()
    let quickAdd = app.textFields["quickAdd"]
    XCTAssertTrue(quickAdd.waitForExistence(timeout: 10))
    quickAdd.tap()
    quickAdd.typeText("Acheter du café")
    app.buttons["quickAddSubmit"].tap()
    XCTAssertTrue(app.buttons["taskTitle.Acheter du café"].waitForExistence(timeout: 3))
    app.buttons["complete.Acheter du café"].tap()
    app.buttons["filter.completed"].tap()
    XCTAssertTrue(app.buttons["taskTitle.Acheter du café"].waitForExistence(timeout: 3))
    app.buttons["restore.Acheter du café"].tap()
    app.buttons["filter.active"].tap()
    XCTAssertTrue(app.buttons["taskTitle.Acheter du café"].waitForExistence(timeout: 3))
    app.terminate()
    app.launchArguments.removeAll { $0 == "--reset-test-store" }
    app.launch()
    XCTAssertTrue(app.buttons["taskTitle.Acheter du café"].waitForExistence(timeout: 5))
  }

  @MainActor
  func testRowSwipesCompleteAndDeleteLikeMail() throws {
    let app = XCUIApplication()
    app.launchArguments = [
      "--ui-testing", "--reset-test-store", "-AppleLanguages", "(fr)", "-AppleLocale", "fr_FR",
    ]
    app.launch()
    let quickAdd = app.textFields["quickAdd"]
    XCTAssertTrue(quickAdd.waitForExistence(timeout: 10))
    for title in ["Sortir le chien", "Appeler le garage"] {
      quickAdd.tap()
      quickAdd.typeText(title)
      app.buttons["quickAddSubmit"].tap()
      XCTAssertTrue(app.buttons["taskTitle.\(title)"].waitForExistence(timeout: 3))
    }

    // A full swipe to the right completes the task, as in Mail.
    fullSwipe(app.buttons["taskTitle.Sortir le chien"], toRight: true)
    XCTAssertTrue(app.buttons["taskTitle.Sortir le chien"].waitForNonExistence(timeout: 3))
    app.buttons["filter.completed"].tap()
    XCTAssertTrue(app.buttons["taskTitle.Sortir le chien"].waitForExistence(timeout: 3))
    // On a completed task the same swipe restores it.
    fullSwipe(app.buttons["taskTitle.Sortir le chien"], toRight: true)
    XCTAssertTrue(app.buttons["taskTitle.Sortir le chien"].waitForNonExistence(timeout: 3))
    app.buttons["filter.active"].tap()
    XCTAssertTrue(app.buttons["taskTitle.Sortir le chien"].waitForExistence(timeout: 3))

    // A full swipe to the left deletes the task and offers an undo.
    fullSwipe(app.buttons["taskTitle.Appeler le garage"], toRight: false)
    XCTAssertTrue(app.buttons["taskTitle.Appeler le garage"].waitForNonExistence(timeout: 3))
    let undo = app.buttons["undoAction"]
    XCTAssertTrue(undo.waitForExistence(timeout: 3))
    undo.tap()
    XCTAssertTrue(app.buttons["taskTitle.Appeler le garage"].waitForExistence(timeout: 3))

    // A short swipe reveals the trailing action, which deletes when tapped.
    app.buttons["taskTitle.Appeler le garage"].swipeLeft()
    let delete = app.buttons["swipe.delete"]
    XCTAssertTrue(delete.waitForExistence(timeout: 3))
    delete.tap()
    XCTAssertTrue(app.buttons["taskTitle.Appeler le garage"].waitForNonExistence(timeout: 3))
    app.terminate()
    app.launchArguments.removeAll { $0 == "--reset-test-store" }
    app.launch()
    XCTAssertTrue(app.buttons["taskTitle.Sortir le chien"].waitForExistence(timeout: 5))
    XCTAssertFalse(app.buttons["taskTitle.Appeler le garage"].exists)
  }

  @MainActor
  private func fullSwipe(_ element: XCUIElement, toRight: Bool) {
    XCTAssertTrue(element.waitForExistence(timeout: 3))
    let start = element.coordinate(withNormalizedOffset: CGVector(dx: toRight ? 0.1 : 0.9, dy: 0.5))
    let end = start.withOffset(CGVector(dx: toRight ? 420 : -420, dy: 0))
    start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .fast, thenHoldForDuration: 0)
  }

  @MainActor
  func testTappingThePageDismissesQuickAddKeyboardAndKeepsTheDraft() throws {
    let app = XCUIApplication()
    app.launchArguments = [
      "--ui-testing", "--reset-test-store", "-AppleLanguages", "(fr)", "-AppleLocale", "fr_FR",
    ]
    app.launch()
    let quickAdd = app.textFields["quickAdd"]
    XCTAssertTrue(quickAdd.waitForExistence(timeout: 10))
    quickAdd.tap()
    quickAdd.typeText("Préparer le voyage")
    XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 3))

    // Touch the page gutter immediately above the composer, outside any control.
    app.coordinate(withNormalizedOffset: .zero)
      .withOffset(CGVector(dx: 12, dy: quickAdd.frame.minY - 40)).tap()
    XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 3))
    XCTAssertEqual(quickAdd.value as? String, "Préparer le voyage")
    XCTAssertFalse(app.buttons["taskTitle.Préparer le voyage"].exists)

    // Tap after the draft so typing continues at its end.
    quickAdd.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.5)).tap()
    XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 3))
    quickAdd.typeText(" cet été")
    // Page controls must still work while dismissing the keyboard.
    app.buttons["filter.completed"].tap()
    XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 3))
    XCTAssertTrue(app.buttons["filter.completed"].isSelected)
    XCTAssertEqual(quickAdd.value as? String, "Préparer le voyage cet été")
    app.buttons["filter.active"].tap()
    XCTAssertFalse(app.buttons["taskTitle.Préparer le voyage cet été"].exists)

    app.buttons["quickAddSubmit"].tap()
    XCTAssertTrue(app.buttons["taskTitle.Préparer le voyage cet été"].waitForExistence(timeout: 3))
    XCTAssertEqual(
      app.buttons.matching(identifier: "taskTitle.Préparer le voyage cet été").count, 1)
  }

  @MainActor
  func testRecurringTaskCanBeEditedAndWaitsAfterCompletion() throws {
    let app = XCUIApplication()
    app.launchArguments = [
      "--ui-testing", "--reset-test-store", "-AppleLanguages", "(fr)", "-AppleLocale", "fr_FR",
    ]
    app.launch()
    app.buttons["newTaskDetails"].tap()
    let title = app.descendants(matching: .any)["editorTitle"].firstMatch
    XCTAssertTrue(title.waitForExistence(timeout: 5))
    title.tap()
    title.typeText("Arroser les plantes")
    let note = app.descendants(matching: .any)["editorNote"].firstMatch
    note.tap()
    note.typeText("Un peu d’eau suffit")
    app.swipeUp()
    app.buttons["editRecurrence"].tap()
    app.buttons["repeat.weekly"].tap()
    app.buttons["saveTask"].tap()
    XCTAssertTrue(app.buttons["taskTitle.Arroser les plantes"].waitForExistence(timeout: 4))
    app.buttons["complete.Arroser les plantes"].tap()
    // The waiting section sits below the home dashboard; lists load rows only when visible.
    app.swipeUp()
    XCTAssertTrue(app.buttons["restore.Arroser les plantes"].waitForExistence(timeout: 3))
    let attachment = XCTAttachment(screenshot: app.screenshot())
    attachment.name = "French recurring task waiting"
    attachment.lifetime = .keepAlways
    add(attachment)
  }

  @MainActor
  func testEditorDiscardAndDeletionRequireExplicitChoices() throws {
    let app = XCUIApplication()
    app.launchArguments = [
      "--ui-testing", "--reset-test-store", "-AppleLanguages", "(fr)", "-AppleLocale", "fr_FR",
    ]
    app.launch()
    let quick = app.textFields["quickAdd"]
    XCTAssertTrue(quick.waitForExistence(timeout: 5))
    quick.tap()
    quick.typeText("À conserver")
    app.buttons["quickAddSubmit"].tap()
    app.buttons["taskTitle.À conserver"].tap()
    let title = app.descendants(matching: .any)["editorTitle"].firstMatch
    title.tap()
    title.typeText(" modifiée")
    app.buttons["Annuler"].tap()
    app.buttons["Abandonner"].tap()
    XCTAssertTrue(app.buttons["taskTitle.À conserver"].waitForExistence(timeout: 3))
    XCTAssertFalse(app.buttons["taskTitle.À conserver modifiée"].exists)
    app.buttons["taskTitle.À conserver"].tap()
    app.buttons["deleteTask"].tap()
    XCTAssertTrue(app.buttons["Supprimer"].waitForExistence(timeout: 3))
    let cancel = app.sheets.buttons["Annuler"].firstMatch
    if cancel.exists {
      cancel.tap()
    } else {
      // iOS 26 presents this as a popover; tapping outside is its native cancellation.
      app.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.20)).tap()
    }
    XCTAssertTrue(app.buttons["Supprimer"].waitForNonExistence(timeout: 3))
    app.buttons["saveTask"].tap()
    XCTAssertTrue(app.buttons["taskTitle.À conserver"].waitForExistence(timeout: 3))
    app.buttons["taskTitle.À conserver"].tap()
    app.buttons["deleteTask"].tap()
    app.buttons["Supprimer"].tap()
    XCTAssertTrue(app.textFields["quickAdd"].waitForExistence(timeout: 3))
    app.terminate()
    app.launchArguments.removeAll { $0 == "--reset-test-store" }
    app.launch()
    XCTAssertTrue(app.textFields["quickAdd"].waitForExistence(timeout: 5))
    XCTAssertFalse(app.buttons["taskTitle.À conserver"].exists)
  }

  @MainActor
  func testCustomRecurrenceCanBeAdjustedAndSaved() throws {
    let app = XCUIApplication()
    app.launchArguments = [
      "--ui-testing", "--reset-test-store", "-AppleLanguages", "(fr)", "-AppleLocale", "fr_FR",
    ]
    app.launch()
    app.buttons["newTaskDetails"].tap()
    let title = app.descendants(matching: .any)["editorTitle"].firstMatch
    XCTAssertTrue(title.waitForExistence(timeout: 5))
    title.tap()
    title.typeText("Nettoyer les filtres")
    app.buttons["editRecurrence"].tap()
    app.switches["customRecurrence"].tap()
    let stepper = app.steppers["recurrenceInterval"]
    XCTAssertTrue(stepper.waitForExistence(timeout: 3))
    stepper.buttons["recurrenceInterval-Increment"].tap()
    stepper.buttons["recurrenceInterval-Increment"].tap()
    stepper.buttons["recurrenceInterval-Decrement"].tap()
    app.segmentedControls["recurrenceUnit"].buttons["mois"].tap()
    XCTAssertTrue(stepper.label.contains("Tous les 2 mois"), stepper.debugDescription)
    app.buttons["OK"].tap()
    app.buttons["saveTask"].tap()
    XCTAssertTrue(app.buttons["taskTitle.Nettoyer les filtres"].waitForExistence(timeout: 3))
    app.terminate()
    app.launchArguments.removeAll { $0 == "--reset-test-store" }
    app.launch()
    XCTAssertTrue(app.buttons["taskTitle.Nettoyer les filtres"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.buttons["taskTitle.Nettoyer les filtres"].label.contains("Tous les 2 mois"))
  }

  @MainActor
  func testUnsavedEditorChangesCanBeKeptAfterCancelling() throws {
    let app = XCUIApplication()
    app.launchArguments = [
      "--ui-testing", "--reset-test-store", "-AppleLanguages", "(fr)", "-AppleLocale", "fr_FR",
    ]
    app.launch()
    app.buttons["newTaskDetails"].tap()
    let title = app.descendants(matching: .any)["editorTitle"].firstMatch
    XCTAssertTrue(title.waitForExistence(timeout: 5))
    title.tap()
    title.typeText("Une idée à garder")
    app.buttons["Annuler"].tap()
    let keepEditing = app.buttons["Continuer la saisie"]
    XCTAssertTrue(keepEditing.waitForExistence(timeout: 3))
    keepEditing.tap()
    XCTAssertEqual(title.value as? String, "Une idée à garder")
    app.buttons["saveTask"].tap()
    XCTAssertTrue(app.buttons["taskTitle.Une idée à garder"].waitForExistence(timeout: 3))
  }

  @MainActor
  func testDetailsKeepsQuickDraftOnCancelAndShowsCreatedTaskFromArchive() throws {
    let app = XCUIApplication()
    app.launchArguments = [
      "--ui-testing", "--reset-test-store", "-AppleLanguages", "(fr)", "-AppleLocale", "fr_FR",
    ]
    app.launch()
    let draft = app.textFields["quickAdd"]
    XCTAssertTrue(draft.waitForExistence(timeout: 5))
    draft.tap()
    draft.typeText("Préparer les vacances")
    app.buttons["newTaskDetails"].tap()
    app.buttons["Annuler"].tap()
    XCTAssertTrue(draft.waitForExistence(timeout: 3))
    XCTAssertEqual(draft.value as? String, "Préparer les vacances")
    app.buttons["filter.completed"].tap()
    app.buttons["newTaskDetails"].tap()
    app.buttons["saveTask"].tap()
    XCTAssertTrue(app.buttons["taskTitle.Préparer les vacances"].waitForExistence(timeout: 3))
    XCTAssertTrue(app.buttons["filter.active"].isSelected)
    XCTAssertNotEqual(draft.value as? String, "Préparer les vacances")
  }

  @MainActor
  func testRecurrenceCanBeSelectedAcrossTheEntireRow() throws {
    let app = XCUIApplication()
    app.launchArguments = [
      "--ui-testing", "--reset-test-store", "-AppleLanguages", "(fr)", "-AppleLocale", "fr_FR",
    ]
    app.launch()
    app.buttons["newTaskDetails"].tap()
    openRecurrence(in: app)
    let weekly = app.buttons["repeat.weekly"]
    XCTAssertTrue(weekly.waitForExistence(timeout: 5))
    // Hit the empty trailing portion of the card, independently of the label's bounds.
    app.coordinate(withNormalizedOffset: .zero)
      .withOffset(CGVector(dx: app.frame.maxX - 32, dy: weekly.frame.midY)).tap()
    XCTAssertTrue(app.buttons["editRecurrence"].waitForExistence(timeout: 3))

    openRecurrence(in: app)
    XCTAssertTrue(weekly.waitForExistence(timeout: 3))
    XCTAssertTrue(weekly.isSelected)
    XCTAssertFalse(app.buttons["repeat.monthly"].isSelected)
    let attachment = XCTAttachment(screenshot: app.screenshot())
    attachment.name = "Selected recurrence uses the accent color"
    attachment.lifetime = .keepAlways
    add(attachment)

    // The leading padding of another option is also part of its touch target.
    let monthly = app.buttons["repeat.monthly"]
    app.coordinate(withNormalizedOffset: .zero)
      .withOffset(CGVector(dx: 28, dy: monthly.frame.midY)).tap()
    XCTAssertTrue(app.buttons["editRecurrence"].waitForExistence(timeout: 3))
    openRecurrence(in: app)
    XCTAssertTrue(monthly.waitForExistence(timeout: 3))
    XCTAssertTrue(monthly.isSelected)
    XCTAssertFalse(weekly.isSelected)
  }

  /// The recurrence row sits below the organization section, often under the keyboard.
  @MainActor
  private func openRecurrence(in app: XCUIApplication) {
    let row = app.buttons["editRecurrence"]
    XCTAssertTrue(row.waitForExistence(timeout: 5))
    let keyboard = app.keyboards.firstMatch
    func visible() -> Bool {
      row.isHittable && (!keyboard.exists || row.frame.maxY < keyboard.frame.minY - 8)
    }
    for _ in 0..<6 where !visible() {
      // A slow drag above the keyboard scrolls the form; a flick can bounce back.
      let origin = app.coordinate(withNormalizedOffset: .zero)
      let start = keyboard.exists ? keyboard.frame.minY - 90 : app.frame.height * 0.7
      origin.withOffset(CGVector(dx: app.frame.midX, dy: start))
        .press(
          forDuration: 0.1,
          thenDragTo: origin.withOffset(CGVector(dx: app.frame.midX, dy: start - 250)),
          withVelocity: .slow, thenHoldForDuration: 0.3)
    }
    XCTAssertTrue(visible())
    // XCUI's own scroll-to-visible fights the keyboard here; tap where the row is drawn.
    row.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
  }

  @MainActor
  func testLanguageAndAppearanceCanBeChanged() throws {
    let app = XCUIApplication()
    app.launchArguments = [
      "--ui-testing", "--reset-test-store", "-AppleLanguages", "(fr)", "-AppleLocale", "fr_FR",
    ]
    app.launch()
    app.buttons["openSettings"].tap()
    let language = app.buttons["languagePicker"]
    XCTAssertTrue(language.waitForExistence(timeout: 5))
    language.tap()
    app.buttons["English"].tap()
    app.buttons["Dark"].tap()
    app.buttons["closeSettings"].tap()
    XCTAssertTrue(app.staticTexts["Your tasks"].waitForExistence(timeout: 3))
    let attachment = XCTAttachment(screenshot: app.screenshot())
    attachment.name = "English dark appearance"
    attachment.lifetime = .keepAlways
    add(attachment)
    app.terminate()
    app.launchArguments.removeAll { $0 == "--reset-test-store" }
    app.launch()
    XCTAssertTrue(app.staticTexts["Your tasks"].waitForExistence(timeout: 5))
  }

  @MainActor
  func testSettingsThemeChangesRepeatedlyWithoutClosingTheSheet() throws {
    let app = XCUIApplication()
    app.launchArguments = [
      "--ui-testing", "--reset-test-store", "-AppleLanguages", "(fr)", "-AppleLocale", "fr_FR",
    ]
    app.launch()
    app.buttons["openSettings"].tap()
    let systemBrightness = try XCTUnwrap(settingsBackgroundBrightness(in: app))
    app.buttons["Sombre"].tap()
    app.buttons["closeSettings"].tap()
    app.buttons["openSettings"].tap()

    let changes = [
      ("Clair", false), ("Sombre", true), ("Clair", false), ("Sombre", true),
      (systemBrightness < 0.5 ? "Clair" : "Sombre", systemBrightness >= 0.5),
      ("Système", systemBrightness < 0.5),
    ]
    for (label, dark) in changes {
      app.segmentedControls["appearancePicker"].buttons[label].tap()
      let appearanceChanged = XCTNSPredicateExpectation(
        predicate: NSPredicate { _, _ in
          guard let brightness = self.settingsBackgroundBrightness(in: app) else { return false }
          return dark ? brightness < 0.25 : brightness > 0.75
        }, object: nil)
      let result = XCTWaiter.wait(for: [appearanceChanged], timeout: 5)
      let attachment = XCTAttachment(screenshot: app.screenshot())
      attachment.name = "Settings after selecting \(label)"
      attachment.lifetime = .keepAlways
      add(attachment)
      XCTAssertEqual(result, .completed, "The open settings sheet must immediately become \(label)")
      XCTAssertTrue(app.buttons["closeSettings"].exists)
    }
  }

  @MainActor
  private func settingsBackgroundBrightness(in app: XCUIApplication) -> Double? {
    // Sample the visible sheet gutter, outside cards and text. Assert the rendered
    // appearance rather than the saved preference or selected segment.
    guard let image = app.screenshot().image.cgImage,
      let pixel = image.cropping(
        to: CGRect(
          x: CGFloat(image.width) * 0.03, y: CGFloat(image.height) * 0.5, width: 1, height: 1))
    else { return nil }
    var rgba = [UInt8](repeating: 0, count: 4)
    let sampled = rgba.withUnsafeMutableBytes { bytes in
      guard
        let context = CGContext(
          data: bytes.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
          space: CGColorSpaceCreateDeviceRGB(),
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
      else { return false }
      context.draw(pixel, in: CGRect(x: 0, y: 0, width: 1, height: 1))
      return true
    }
    guard sampled else { return nil }
    return (Double(rgba[0]) + Double(rgba[1]) + Double(rgba[2])) / (3 * 255)
  }

  @MainActor
  func testLocalNotificationArrivesWhileSettingsRemainOpen() throws {
    let app = XCUIApplication()
    app.launchArguments = [
      "--ui-testing", "--reset-test-store", "-AppleLanguages", "(fr)", "-AppleLocale", "fr_FR",
    ]
    addUIInterruptionMonitor(withDescription: "Notification permission") { alert in
      for title in ["Allow", "Autoriser", "Allow Notifications"] where alert.buttons[title].exists {
        alert.buttons[title].tap()
        return true
      }
      return false
    }
    app.launch()
    app.buttons["openSettings"].tap()
    app.switches["remindersToggle"].tap()
    app.tap()
    let testButton = app.buttons["testNotification"]
    XCTAssertTrue(testButton.waitForExistence(timeout: 8))
    testButton.tap()
    let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    let banner = springboard.descendants(matching: .any)
      .matching(NSPredicate(format: "label CONTAINS %@", "Tes rappels sont prêts")).firstMatch
    XCTAssertTrue(banner.waitForExistence(timeout: 12))
    XCTAssertEqual(app.state, .runningForeground)
    let attachment = XCTAttachment(screenshot: springboard.screenshot())
    attachment.name = "Test reminder with settings still open"
    attachment.lifetime = .keepAlways
    add(attachment)

    // The preview must remain in Notification Center after a foreground refresh.
    app.terminate()
    app.launchArguments.removeAll { $0 == "--reset-test-store" }
    app.launch()
    XCUIDevice.shared.press(.home)
    springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.01))
      .press(
        forDuration: 0.1,
        thenDragTo:
          springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.8)))
    XCTAssertTrue(banner.waitForExistence(timeout: 5))
    XCUIDevice.shared.press(.home)
    app.activate()
  }

  @MainActor
  func testLocalNotificationArrivesWhileTheAppIsInTheBackground() throws {
    let app = XCUIApplication()
    app.launchArguments = [
      "--ui-testing", "--reset-test-store", "-AppleLanguages", "(fr)", "-AppleLocale", "fr_FR",
    ]
    addUIInterruptionMonitor(withDescription: "Notification permission") { alert in
      for title in ["Allow", "Autoriser", "Allow Notifications"] where alert.buttons[title].exists {
        alert.buttons[title].tap()
        return true
      }
      return false
    }
    app.launch()
    app.buttons["openSettings"].tap()
    app.switches["remindersToggle"].tap()
    app.tap()
    let testButton = app.buttons["testNotification"]
    XCTAssertTrue(testButton.waitForExistence(timeout: 8))
    testButton.tap()
    XCUIDevice.shared.press(.home)
    let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    let banner = springboard.descendants(matching: .any)
      .matching(NSPredicate(format: "label CONTAINS %@", "Tes rappels sont prêts")).firstMatch
    XCTAssertTrue(banner.waitForExistence(timeout: 12))
    let attachment = XCTAttachment(screenshot: springboard.screenshot())
    attachment.name = "Local reminder delivered with app backgrounded"
    attachment.lifetime = .keepAlways
    add(attachment)
    app.activate()
  }
}
