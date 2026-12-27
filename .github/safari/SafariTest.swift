import XCTest

final class SafariTest: XCTestCase {
  let safari = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")
  let environment = ProcessInfo.processInfo.environment

  func picture(_ name: String) {
    let file = URL(fileURLWithPath: environment["PICTURES"]!).appendingPathComponent("safari-iphone-\(name).png")
    try? XCUIScreen.main.screenshot().pngRepresentation.write(to: file)
  }

  func testEnter() {
    continueAfterFailure = true
    safari.launch()
    for round in 0..<4 {
      for fix in [0, 1] {
        let name = "enter-fix\(fix)-\(round)"
        XCUIDevice.shared.system.open(URL(string: "\(environment["SERVER"]!)/?fix=\(fix)&n=\(round)&\(UUID())#/link")!)
        let button = safari.webViews.buttons.matching(NSPredicate(format: "label CONTAINS 'екранного диктора'")).firstMatch
        print("CHECK", name, "open", button.waitForExistence(timeout: 120))
        sleep(4)
        safari.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 207, dy: 249)).tap()
        print("CHECK", name, "keyboard", safari.keyboards.firstMatch.waitForExistence(timeout: 20))
        // Half of the rounds send the address and Enter at once, like the lasting check.
        if round % 2 == 0 {
          safari.typeText("https://paypa1-secure.com/login\n")
        } else {
          safari.typeText("https://paypa1-secure.com/login")
          sleep(3)
          safari.typeText("\n")
        }
        sleep(6)
        picture(name)
        print("CHECK", name, "still there", safari.keyboards.firstMatch.exists)
        sleep(8)
      }
    }
  }
}
