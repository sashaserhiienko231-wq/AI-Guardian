import Vision
import XCTest

final class EnterTest: XCTestCase {
  let safari = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")
  let environment = ProcessInfo.processInfo.environment

  /// Keeps a picture and tells what a person can read on it.
  func reads(_ name: String) -> String {
    let screen = XCUIScreen.main.screenshot()
    let file = URL(fileURLWithPath: environment["PICTURES"]!).appendingPathComponent("safari-iphone-\(name).png")
    try? screen.pngRepresentation.write(to: file)
    let request = VNRecognizeTextRequest()
    request.recognitionLanguages = ["uk-UA", "en-US"]
    do { try VNImageRequestHandler(cgImage: screen.image.cgImage!).perform([request]) } catch { return "error \(error)" }
    return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: " | ")
  }

  func testEnter() {
    continueAfterFailure = true
    safari.launch()
    for round in 0..<3 {
      for fix in [0, 1] {
        let name = "enter-fix\(fix)-\(round)"
        XCUIDevice.shared.system.open(URL(string: "\(environment["SERVER"]!)/?fix=\(fix)&n=\(round)&\(UUID())#/link")!)
        let button = safari.webViews.buttons.matching(NSPredicate(format: "label CONTAINS 'екранного диктора'")).firstMatch
        print("CHECK", name, "open", button.waitForExistence(timeout: 120))
        sleep(4)
        print("CHECK", name, "frame", button.frame, "web", safari.webViews.firstMatch.frame)
        var keyboard = false
        for _ in 0..<3 where !keyboard {
          safari.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 207, dy: 249)).tap()
          keyboard = safari.keyboards.firstMatch.waitForExistence(timeout: 8)
        }
        print("CHECK", name, "keyboard", keyboard)
        if !keyboard {
          print("CHECK", name, "reads", reads(name + "-nokeyboard"))
          continue
        }
        safari.typeText("https://paypa1-secure.com/login\n")
        sleep(6)
        print("CHECK", name, "reads", reads(name))
        print("CHECK", name, "frame", button.frame, "hittable", button.isHittable)
        button.tap()
        sleep(3)
        print("CHECK", name, "names", safari.webViews.descendants(matching: .any).allElementsBoundByIndex.map { $0.label }.filter { !$0.isEmpty }.prefix(40))
        _ = reads(name + "-described")
        sleep(6)
      }
    }
  }
}
