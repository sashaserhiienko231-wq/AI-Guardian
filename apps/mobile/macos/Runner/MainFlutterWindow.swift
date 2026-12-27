import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  /// The state of the clipboard right after a password was copied.
  private var secret: Int?

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    self.contentViewController = flutterViewController
    self.titlebarAppearsTransparent = true
    self.minSize = NSSize(width: 380, height: 520)
    self.setContentSize(NSSize(width: 1280, height: 800))
    self.center()
    // Opens again where the person has left it.
    self.setFrameAutosaveName("main")

    RegisterGeneratedPlugins(registry: flutterViewController)
    connect(flutterViewController.engine.binaryMessenger)

    super.awakeFromNib()
  }

  private func connect(_ messenger: FlutterBinaryMessenger) {
    func channel(_ name: String, _ handler: @escaping FlutterMethodCallHandler) {
      FlutterMethodChannel(name: "ai_guardian/\(name)", binaryMessenger: messenger)
        .setMethodCallHandler(handler)
    }
    channel("window") { [weak self] call, result in
      guard call.method == "paintTitleBar",
        let values = call.arguments as? [String: Any],
        let background = values["background"] as? Int
      else { return result(FlutterMethodNotImplemented) }
      self?.paintTitleBar(background)
      result(nil)
    }
    channel("process_scanner") { call, result in
      guard call.method == "scanProcesses" else { return result(FlutterMethodNotImplemented) }
      result(MainFlutterWindow.runningPrograms())
    }
    channel("clipboard") { [weak self] call, result in
      let values = call.arguments as? [String: Any]
      switch call.method {
      case "readImage":
        result(MainFlutterWindow.clipboardImage())
      case "copySecret":
        self?.copySecret(
          values?["text"] as? String ?? "", seconds: values?["seconds"] as? Double ?? 0)
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    NotificationCenter.default.addObserver(
      forName: NSApplication.willTerminateNotification, object: nil, queue: .main
    ) { [weak self] _ in self?.forgetSecret() }
  }

  private func paintTitleBar(_ argb: Int) {
    let parts = [16, 8, 0].map { CGFloat((argb >> $0) & 0xFF) / 255 }
    backgroundColor = NSColor(srgbRed: parts[0], green: parts[1], blue: parts[2], alpha: 1)
    // Also for the menus and the dialogs, which belong to the system.
    NSApp.appearance = NSAppearance(named: parts.reduce(0, +) < 1.5 ? .darkAqua : .aqua)
  }

  /// The place of every running program. Dart looks for unusual ones:
  /// lib/services/process_rules.dart.
  private static func runningPrograms() -> [String: Any]? {
    let expected = proc_listallpids(nil, 0)
    guard expected > 0 else { return nil }
    // Some may start between the two calls.
    var ids = [pid_t](repeating: 0, count: Int(expected) + 64)
    let count = proc_listallpids(&ids, Int32(ids.count * MemoryLayout<pid_t>.size))
    guard count > 0 else { return nil }
    var programs: [[String: Any]] = []
    var unreadable = 0
    var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
    for id in ids.prefix(Int(count)) where id > 0 && id != getpid() {
      guard proc_pidpath(id, &buffer, UInt32(buffer.count)) > 0 else {
        // Otherwise it has just ended.
        if errno != ESRCH { unreadable += 1 }
        continue
      }
      let path = String(cString: buffer)
      programs.append([
        "pid": Int(id), "name": (path as NSString).lastPathComponent, "path": path,
      ])
    }
    return ["processes": programs, "unreadable": unreadable]
  }

  private static func clipboardImage() -> FlutterStandardTypedData? {
    guard let tiff = NSImage(pasteboard: .general)?.tiffRepresentation,
      let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])
    else { return nil }
    return FlutterStandardTypedData(bytes: png)
  }

  private func copySecret(_ text: String, seconds: Double) {
    let clipboard = NSPasteboard.general
    clipboard.prepareForNewContents(with: .currentHostOnly)
    clipboard.setString(text, forType: .string)
    // Programs that remember everything that was copied leave this out.
    clipboard.setString("", forType: .init("org.nspasteboard.ConcealedType"))
    let copy = clipboard.changeCount
    secret = copy
    DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
      if self?.secret == copy { self?.forgetSecret() }
    }
  }

  /// Leaves alone what the person has copied since.
  private func forgetSecret() {
    if let secret, NSPasteboard.general.changeCount == secret {
      NSPasteboard.general.clearContents()
    }
    secret = nil
  }
}
