import XCTest

/// Uses the browser version in the Safari of an iPhone with a finger and its keyboard.
/// Playwright drives only WebKit, the engine of Safari, which has no such keyboard.
final class SafariTest: XCTestCase {
  let safari = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")
  let environment = ProcessInfo.processInfo.environment

  /// Loads a page from the start. Until a screen reader presses the button that only it can
  /// find, the page is a picture without names.
  func open(_ query: String, _ page: String) -> XCUIElement {
    XCUIDevice.shared.system.open(URL(string: "\(environment["SERVER"]!)/?\(query)&\(UUID())#\(page)")!)
    let button = safari.webViews.buttons.matching(NSPredicate(format: "label CONTAINS 'екранного диктора'")).firstMatch
    XCTAssert(button.waitForExistence(timeout: 120), "\(page) does not open")
    return button
  }

  func shows(_ text: String) -> Bool {
    safari.webViews.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", text, text))
      .firstMatch.waitForExistence(timeout: 30)
  }

  func picture(_ name: String) {
    let file = URL(fileURLWithPath: environment["PICTURES"]!).appendingPathComponent("safari-iphone-\(name).png")
    try? XCUIScreen.main.screenshot().pngRepresentation.write(to: file)
  }

  func testPlaces() {
    continueAfterFailure = true
    safari.launch()
    var places: [(String, Int, CGRect)] = []
    for page in ["/link", "/email", "/assistant", "/settings", "/password"] {
      open("fix=0", page).tap()
      _ = safari.webViews.descendants(matching: .textField).firstMatch.waitForExistence(timeout: 10)
      let web = safari.webViews
      let fields = web.textFields.allElementsBoundByIndex + web.secureTextFields.allElementsBoundByIndex + web.textViews.allElementsBoundByIndex
      for (index, field) in fields.enumerated() {
        print("CHECK", page, index, field.elementType.rawValue, field.frame)
        if field.frame.midY < 740 && field.frame.height > 10 { places.append((page, index, field.frame)) }
      }
    }
    for fix in [0, 3] {
      for (page, index, frame) in places {
        let name = "\(page.dropFirst())-\(index)-fix\(fix)"
        _ = open("fix=\(fix)&n=\(index)", page)
        sleep(3)
        safari.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: frame.midX, dy: frame.midY)).tap()
        let keyboard = safari.keyboards.firstMatch.waitForExistence(timeout: 15)
        print("CHECK", name, "keyboard", keyboard, safari.keyboards.firstMatch.frame)
        guard keyboard else { picture(name + "-none"); continue }
        safari.typeText("test one")
        sleep(2)
        picture(name + "-open")
        if page == "/link" {
          safari.typeText("\n")
        } else {
          safari.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 200, dy: 140)).tap()
        }
        sleep(4)
        picture(name + "-shut")
        print("CHECK", name, "still there", safari.keyboards.firstMatch.exists)
      }
    }
  }
}
