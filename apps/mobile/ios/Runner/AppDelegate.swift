import Flutter
import UIKit
import UniformTypeIdentifiers
import UserNotifications
import workmanager_apple

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Without a delegate nothing appears while the application is in front.
    UNUserNotificationCenter.current().delegate = self
    // iOS starts the application for the regular check of the mail only when the
    // handler is known before this method ends. Dart decides whether there is a
    // check at all: lib/services/mail_notifier.dart.
    WorkmanagerPlugin.setPluginRegistrantCallback { registry in
      GeneratedPluginRegistrant.register(with: registry)
    }
    WorkmanagerPlugin.registerPeriodicTask(
      withIdentifier: "mail-check", earliestBeginInSeconds: NSNumber(value: 15 * 60))
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    FlutterMethodChannel(
      name: "ai_guardian/clipboard",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    ).setMethodCallHandler { call, result in
      guard call.method == "copySecret",
        let values = call.arguments as? [String: Any],
        let text = values["text"] as? String,
        let seconds = values["seconds"] as? Double
      else { return result(FlutterMethodNotImplemented) }
      // The system erases it on time, also when the application is closed.
      UIPasteboard.general.setItems(
        [[UTType.utf8PlainText.identifier: text]],
        options: [.localOnly: true, .expirationDate: Date(timeIntervalSinceNow: seconds)])
      result(nil)
    }
  }
}
