import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return true
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }

  override func application(_ application: NSApplication, open urls: [URL]) {
    super.application(application, open: urls)
    urls.forEach { AbcInbox.shared.open($0) }
  }
}

/// Holds ABC files that other apps open with this one until Dart is listening.
class AbcInbox {
  static let shared = AbcInbox()
  private var channel: FlutterMethodChannel?
  private var waiting: [FlutterStandardTypedData] = []
  private var listening = false

  func connect(_ messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "org.tunepal/files", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      guard call.method == "ready" else {
        result(FlutterMethodNotImplemented)
        return
      }
      self.listening = true
      result(self.waiting)
      self.waiting = []
    }
    self.channel = channel
  }

  func open(_ url: URL) {
    guard url.isFileURL else { return }
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
    guard let data = try? Data(contentsOf: url) else { return }
    let file = FlutterStandardTypedData(bytes: data)
    if listening {
      channel?.invokeMethod("opened", arguments: file)
    } else {
      waiting.append(file)
    }
  }
}
