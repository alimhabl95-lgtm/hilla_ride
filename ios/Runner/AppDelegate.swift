import FirebaseCore
import Flutter
import GoogleMaps
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    HillaRideInstallVSyncWorkaround()

    if FirebaseApp.app() == nil {
      FirebaseApp.configure()
    }
    HillaApplyFirestoreSettingsIfNeeded()

    if let apiKey = Bundle.main.object(forInfoDictionaryKey: "GMSApiKey") as? String,
       !apiKey.isEmpty {
      GMSServices.provideAPIKey(apiKey)
    }

    let launched = super.application(application, didFinishLaunchingWithOptions: launchOptions)
    HillaApplyFirestoreSettingsIfNeeded()

    if #available(iOS 10.0, *) {
      UNUserNotificationCenter.current().delegate = self
      let accept = UNNotificationAction(
        identifier: "accept_ride",
        title: "قبول الرحلة",
        options: [.foreground]
      )
      let reject = UNNotificationAction(
        identifier: "reject_ride",
        title: "رفض",
        options: [.destructive]
      )
      let category = UNNotificationCategory(
        identifier: "ride_request",
        actions: [accept, reject],
        intentIdentifiers: [],
        options: []
      )
      UNUserNotificationCenter.current().setNotificationCategories([category])
    }
    application.registerForRemoteNotifications()
    return launched
  }

  override func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    let action = response.actionIdentifier
    if action == "accept_ride" || action == "reject_ride" {
      let info = response.notification.request.content.userInfo
      let rideId = (info["rideId"] as? String) ?? ""
      if !rideId.isEmpty {
        UserDefaults.standard.set(rideId, forKey: "hilla_pending_ride_id")
        UserDefaults.standard.set(action == "accept_ride" ? "accept" : "reject", forKey: "hilla_pending_ride_action")
      }
    }
    super.userNotificationCenter(center, didReceive: response, withCompletionHandler: completionHandler)
  }

  override func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    let openChat = UserDefaults.standard.string(forKey: "flutter.foreground_chat_ride") ?? ""
    if !openChat.isEmpty {
      if #available(iOS 14.0, *) {
        completionHandler([.list, .sound, .badge])
      } else {
        completionHandler([.sound, .badge])
      }
      return
    }
    if #available(iOS 14.0, *) {
      completionHandler([.banner, .list, .sound, .badge])
    } else {
      completionHandler([.alert, .sound, .badge])
    }
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    SafePluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "HillaRideOverlay") {
      let channel = FlutterMethodChannel(name: "hilla_ride/ride_overlay", binaryMessenger: registrar.messenger())
      channel.setMethodCallHandler { call, result in
        guard call.method == "consumeAction" else {
          result(FlutterMethodNotImplemented)
          return
        }
        let rideId = UserDefaults.standard.string(forKey: "hilla_pending_ride_id") ?? ""
        let action = UserDefaults.standard.string(forKey: "hilla_pending_ride_action") ?? ""
        UserDefaults.standard.removeObject(forKey: "hilla_pending_ride_id")
        UserDefaults.standard.removeObject(forKey: "hilla_pending_ride_action")
        if rideId.isEmpty || action.isEmpty {
          result(nil)
        } else {
          result(["rideId": rideId, "action": action])
        }
      }
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "HillaRidePresence") {
      DriverPresenceLocation.register(messenger: registrar.messenger())
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "HillaShare") {
      let channel = FlutterMethodChannel(name: "hilla_ride/share", binaryMessenger: registrar.messenger())
      channel.setMethodCallHandler { call, result in
        guard call.method == "shareText" else {
          result(FlutterMethodNotImplemented)
          return
        }
        guard let text = call.arguments as? String, !text.isEmpty else {
          result(FlutterError(code: "invalid_text", message: nil, details: nil))
          return
        }
        let window = UIApplication.shared.connectedScenes
          .compactMap { $0 as? UIWindowScene }
          .filter { $0.activationState == .foregroundActive }
          .flatMap { $0.windows }
          .first { $0.isKeyWindow }
        guard var presenter = window?.rootViewController else {
          result(FlutterError(code: "share_unavailable", message: nil, details: nil))
          return
        }
        while let next = presenter.presentedViewController { presenter = next }
        let sheet = UIActivityViewController(activityItems: [text], applicationActivities: nil)
        if let popover = sheet.popoverPresentationController {
          popover.sourceView = presenter.view
          popover.sourceRect = CGRect(x: presenter.view.bounds.midX, y: presenter.view.bounds.midY, width: 1, height: 1)
        }
        presenter.present(sheet, animated: true)
        result(nil)
      }
    }
  }
}
