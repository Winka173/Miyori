import AVFoundation
import Flutter
import UIKit
import StoreKit
import UserNotifications
import WidgetKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var documentExport: PackageDocumentExport?
  private var snapshotShields: [UIWindow: UIView] = [:]
  private let privacyKey = "miyoriAppLock"

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    UNUserNotificationCenter.current().delegate = self
    NotificationCenter.default.addObserver(
      self, selector: #selector(hideSnapshot(_:)), name: UIScene.willDeactivateNotification, object: nil
    )
    NotificationCenter.default.addObserver(
      self, selector: #selector(revealWindow(_:)), name: UIScene.didActivateNotification, object: nil
    )
    if var folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
      try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      var values = URLResourceValues()
      values.isExcludedFromBackup = true
      try? folder.setResourceValues(values)
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let messenger = engineBridge.applicationRegistrar.messenger()
    FlutterMethodChannel(name: "miyori/privacy", binaryMessenger: messenger).setMethodCallHandler { [weak self] call, result in
      guard call.method == "protect", let enabled = call.arguments as? Bool, let self else {
        result(FlutterMethodNotImplemented)
        return
      }
      UserDefaults.standard.set(enabled, forKey: self.privacyKey)
      result(nil)
    }
    FlutterMethodChannel(name: "miyori/share_in", binaryMessenger: messenger).setMethodCallHandler { call, result in
      do {
        switch call.method {
        case "take":
          result(try ShareInbox.take())
        case "finish":
          guard let id = call.arguments as? String else { throw ShareInbox.Failure.unsupported }
          try ShareInbox.finish(id)
          result(nil)
        case "clear":
          try ShareInbox.clear()
          result(nil)
        default:
          result(FlutterMethodNotImplemented)
        }
      } catch {
        result(FlutterError(code: "share_unavailable", message: "Miyori couldn’t open the local share inbox.", details: nil))
      }
    }
    FlutterMethodChannel(name: "miyori/documents", binaryMessenger: messenger).setMethodCallHandler { [weak self] call, result in
      guard call.method == "save" else { result(FlutterMethodNotImplemented); return }
      guard let args = call.arguments as? [String: String], let path = args["path"] else {
        result(FlutterError(code: "invalid_package", message: "The encrypted package is unavailable.", details: nil))
        return
      }
      self?.savePackage(path, result: result)
    }
    FlutterMethodChannel(name: "miyori/billing", binaryMessenger: messenger).setMethodCallHandler { call, result in
      guard ["verifyApple", "restoreApple"].contains(call.method),
            let args = call.arguments as? [String: String], let product = args["product"] else {
        result(FlutterMethodNotImplemented)
        return
      }
      Task { @MainActor in
        do {
          if call.method == "restoreApple" { try await AppStore.sync() }
          for await status in StoreKit.Transaction.currentEntitlements {
            if case .verified(let purchase) = status,
               purchase.productID == product,
               purchase.productType == .nonConsumable,
               purchase.revocationDate == nil {
              result(true)
              return
            }
          }
          result(false)
        } catch {
          result(FlutterError(code: "store_unavailable", message: "The App Store could not restore purchases.", details: nil))
        }
      }
    }
    FlutterMethodChannel(name: "miyori/widgets", binaryMessenger: messenger).setMethodCallHandler { call, result in
      guard call.method == "update" else { result(FlutterMethodNotImplemented); return }
      let arguments = call.arguments as? [String: Any]
      let shared = UserDefaults(suiteName: "group.com.apps.winka.miyori")
      shared?.removeObject(forKey: "togetherStart")
      shared?.set(arguments?["snapshot"] as? String, forKey: "widgetSnapshot")
      WidgetCenter.shared.reloadAllTimelines()
      result(nil)
    }
    let audio = FlutterMethodChannel(name: "miyori/audio", binaryMessenger: messenger)
    audio.setMethodCallHandler { call, result in
      let session = AVAudioSession.sharedInstance()
      switch call.method {
      case "take":
        let record = (call.arguments as? [String: Any])?["record"] as? Bool == true
        try? session.setCategory(
          record ? .playAndRecord : .playback,
          options: record ? [.defaultToSpeaker, .allowBluetooth] : [])
        try? session.setActive(true)
        result(nil)
      case "give":
        // The player may have closed the session without telling the music app,
        // so it is opened again and closed with the notice.
        try? session.setActive(true)
        try? session.setActive(false, options: .notifyOthersOnDeactivation)
        try? session.setCategory(.ambient)
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    NotificationCenter.default.addObserver(
      forName: AVAudioSession.interruptionNotification, object: nil, queue: .main
    ) { note in
      let type = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
      if type == AVAudioSession.InterruptionType.began.rawValue {
        audio.invokeMethod("lost", arguments: nil)
      }
    }
    FlutterMethodChannel(name: "miyori/media", binaryMessenger: messenger).setMethodCallHandler { call, result in
      guard let args = call.arguments as? [String: String],
            let source = args["source"], let target = args["target"] else {
        result(FlutterMethodNotImplemented); return
      }
      if call.method == "compressVideo" {
        let asset = AVURLAsset(url: URL(fileURLWithPath: source))
        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPreset1280x720),
              session.supportedFileTypes.contains(.mp4) else {
          result(FlutterError(code: "export_failed", message: "This video cannot be optimized.", details: nil))
          return
        }
        session.outputURL = URL(fileURLWithPath: target)
        session.outputFileType = .mp4
        session.shouldOptimizeForNetworkUse = true
        session.metadata = []
        let expire = DispatchWorkItem { session.cancelExport() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 180, execute: expire)
        session.exportAsynchronously {
          expire.cancel()
          DispatchQueue.main.async {
            if session.status == .completed {
              result(true)
            } else {
              result(FlutterError(code: "export_failed", message: "This video could not be optimized on the device.", details: nil))
            }
          }
        }
        return
      }
      guard call.method == "videoThumbnail" else {
        result(FlutterMethodNotImplemented); return
      }
      DispatchQueue.global(qos: .utility).async {
        let asset = AVURLAsset(url: URL(fileURLWithPath: source))
        let generator = AVAssetImageGenerator(asset: asset)
        generator.maximumSize = CGSize(width: 480, height: 480)
        generator.appliesPreferredTrackTransform = true
        let frame = try? generator.copyCGImage(at: .zero, actualTime: nil)
        let output = frame.flatMap { UIImage(cgImage: $0).jpegData(compressionQuality: 0.78) }
        let written: Bool
        do {
          if let output {
            try output.write(to: URL(fileURLWithPath: target), options: .atomic)
            written = true
          } else { written = false }
        } catch { written = false }
        DispatchQueue.main.async { result(written) }
      }
    }
  }

  @objc private func hideSnapshot(_ notification: Notification) {
    guard UserDefaults.standard.bool(forKey: privacyKey),
          let scene = notification.object as? UIWindowScene else { return }
    for window in scene.windows where snapshotShields[window] == nil {
      let cover = UIView(frame: window.bounds)
      cover.autoresizingMask = [.flexibleWidth, .flexibleHeight]
      cover.backgroundColor = .systemBackground
      let brand = UILabel()
      brand.text = "Miyori"
      brand.font = .preferredFont(forTextStyle: .largeTitle)
      brand.translatesAutoresizingMaskIntoConstraints = false
      cover.addSubview(brand)
      NSLayoutConstraint.activate([
        brand.centerXAnchor.constraint(equalTo: cover.centerXAnchor),
        brand.centerYAnchor.constraint(equalTo: cover.centerYAnchor)
      ])
      window.addSubview(cover)
      snapshotShields[window] = cover
    }
  }

  @objc private func revealWindow(_ notification: Notification) {
    guard let scene = notification.object as? UIWindowScene else { return }
    for window in scene.windows {
      snapshotShields.removeValue(forKey: window)?.removeFromSuperview()
    }
  }

  private func savePackage(_ path: String, result: @escaping FlutterResult) {
    let source = URL(fileURLWithPath: path).resolvingSymlinksInPath()
    let temporary = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
      .resolvingSymlinksInPath().path ?? FileManager.default.temporaryDirectory.resolvingSymlinksInPath().path
    guard source.path.hasPrefix(temporary + "/"), source.pathExtension == "miyori",
          FileManager.default.fileExists(atPath: source.path) else {
      result(FlutterError(code: "invalid_package", message: "The encrypted package is unavailable.", details: nil))
      return
    }
    guard documentExport == nil,
          let scene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive }),
          let presenter = scene.windows.first(where: { $0.isKeyWindow })?.rootViewController else {
      result(FlutterError(code: "picker_unavailable", message: "The Files picker is unavailable.", details: nil))
      return
    }
    let handler = PackageDocumentExport { [weak self] saved in
      self?.documentExport = nil
      result(saved)
    }
    documentExport = handler
    let picker = UIDocumentPickerViewController(forExporting: [source], asCopy: true)
    picker.delegate = handler
    presenter.present(picker, animated: true)
  }
}

private final class PackageDocumentExport: NSObject, UIDocumentPickerDelegate {
  private let finish: (Bool) -> Void
  init(finish: @escaping (Bool) -> Void) {
    self.finish = finish
    super.init()
  }
  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    finish(!urls.isEmpty)
  }
  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { finish(false) }
}

