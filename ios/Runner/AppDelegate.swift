import AVFoundation
import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    AbcInbox.shared.connect(engineBridge.applicationRegistrar.messenger())
    let channel = FlutterMethodChannel(
      name: "org.tunepal/audio",
      binaryMessenger: engineBridge.applicationRegistrar.messenger())
    channel.setMethodCallHandler { call, result in
      let session = AVAudioSession.sharedInstance()
      switch call.method {
      case "requestMicrophone":
        session.requestRecordPermission { granted in
          DispatchQueue.main.async {
            if granted {
              // Measurement mode turns off voice processing, which would
              // distort an instrument
              try? session.setCategory(.playAndRecord, mode: .measurement, options: [.defaultToSpeaker])
              try? session.setActive(true)
            }
            result(granted)
          }
        }
      case "keepAwake":
        UIApplication.shared.isIdleTimerDisabled = call.arguments as? Bool ?? false
        result(nil)
      case "preparePlayback":
        try? session.setCategory(.playback, mode: .default)
        try? session.setActive(true)
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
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
