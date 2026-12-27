import XCTest

/// Uses the browser version in the Safari of an iPhone with a finger and its keyboard.
/// Playwright drives only WebKit, the engine of Safari, which has no such keyboard.
final class SafariTest: XCTestCase {
  let safari = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")
  let environment = ProcessInfo.processInfo.environment

  /// Loads a page from the start. Until a screen reader presses the button that only it can
  /// find, the page is a picture without names.
  func open(_ page: String) -> XCUIElement {
    XCUIDevice.shared.system.open(URL(string: "\(environment["SERVER"]!)/?\(UUID())#\(page)")!)
    let button = safari.webViews.buttons.matching(NSPredicate(format: "label CONTAINS 'екранного диктора'")).firstMatch
    XCTAssert(button.waitForExistence(timeout: 120), "\(page) does not open")
    return button
  }

  func shows(_ text: String) -> Bool {
    safari.webViews.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", text, text))
      .firstMatch.waitForExistence(timeout: 30)
  }

  /// Finds the field like a screen reader, then opens the page anew, touches the same place
  /// and types. The page describes itself only at the end, to tell what it understood.
  func type(_ text: String, into kind: XCUIElement.ElementType, of page: String) {
    open(page).tap()
    let field = safari.webViews.descendants(matching: kind).firstMatch
    XCTAssert(field.waitForExistence(timeout: 30), "\(page) has no field")
    let place = CGVector(dx: field.frame.midX, dy: field.frame.midY)
    let button = open(page)
    sleep(3)
    safari.coordinate(withNormalizedOffset: .zero).withOffset(place).tap()
    XCTAssert(safari.keyboards.firstMatch.waitForExistence(timeout: 30), "No keyboard for \(page)")
    safari.typeText(text)
    sleep(2)
    picture(String(page.dropFirst()))
    button.tap()
  }

  func picture(_ name: String) {
    let file = URL(fileURLWithPath: environment["PICTURES"]!).appendingPathComponent("safari-iphone-\(name).png")
    try? XCUIScreen.main.screenshot().pngRepresentation.write(to: file)
  }

  func testTyping() {
    continueAfterFailure = false
    safari.launch()
    type("https://paypa1-secure.com/login\n", into: .textField, of: "/link")
    XCTAssert(shows("Підозріло"), "No warning about the imitated address")
    type("Your parcel is waiting", into: .textView, of: "/email")
    XCTAssert(shows("Your parcel is waiting"), "The message was lost")
    type("What is phishing", into: .textView, of: "/assistant")
    XCTAssert(shows("What is phishing"), "The question was lost")
  }
}
