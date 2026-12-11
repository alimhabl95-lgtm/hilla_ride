import FirebaseAppCheck
import FirebaseCore
import FirebaseMessaging
import GoogleMaps
import UIKit
import UserNotifications

final class PlacesAppCheckProviderFactory: NSObject, AppCheckProviderFactory {
    func createProvider(with app: FirebaseApp) -> AppCheckProvider? {
        #if DEBUG
        return AppCheckDebugProvider(app: app)
        #else
        return AppAttestProvider(app: app)
        #endif
    }
}

enum FirebaseBootstrap {
    static func configure() {
        guard FirebaseApp.app() == nil else { return }
        AppCheck.setAppCheckProviderFactory(PlacesAppCheckProviderFactory())
        FirebaseApp.configure()
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        if MapsConfig.isConfigured {
            GMSServices.provideAPIKey(MapsConfig.apiKey)
        }
        UNUserNotificationCenter.current().delegate = PushNotificationService.shared
        application.registerForRemoteNotifications()
        if let userInfo = launchOptions?[.remoteNotification] as? [AnyHashable: Any] {
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 600_000_000)
                RideAlertService.shared.openRideRequest(userInfo: userInfo)
            }
        }
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        Messaging.messaging().apnsToken = deviceToken
    }
}
