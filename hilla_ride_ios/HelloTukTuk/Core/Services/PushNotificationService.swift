import FirebaseFirestore
import FirebaseMessaging
import Foundation
import UIKit
import UserNotifications

@MainActor
final class PushNotificationService: NSObject, ObservableObject {
    static let shared = PushNotificationService()

    @Published private(set) var fcmToken: String?
    private var lastUserID: String?
    private var lastRole: UserRole?

    override private init() {
        super.init()
        Messaging.messaging().delegate = self
    }

    func requestAuthorizationIfNeeded() async {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        if settings.authorizationStatus == .authorized
            || settings.authorizationStatus == .provisional
            || settings.authorizationStatus == .ephemeral {
            UIApplication.shared.registerForRemoteNotifications()
            return
        }
        guard settings.authorizationStatus == .notDetermined else { return }

        do {
            let granted = try await center.requestAuthorization(options: [.alert, .badge, .sound])
            if granted {
                UIApplication.shared.registerForRemoteNotifications()
            }
        } catch {
            // Non-fatal.
        }
    }

    func refreshToken() async {
        do {
            fcmToken = try await withThrowingTaskGroup(of: String.self) { group in
                group.addTask {
                    try await Messaging.messaging().token()
                }
                group.addTask {
                    try await Task.sleep(nanoseconds: 20_000_000_000)
                    throw CancellationError()
                }
                guard let token = try await group.next() else {
                    throw CancellationError()
                }
                group.cancelAll()
                return token
            }
        } catch {
            fcmToken = nil
        }
    }

    func saveToken(for userID: String, role: UserRole) async {
        lastUserID = userID
        lastRole = role
        await refreshToken()
        guard let fcmToken, !fcmToken.isEmpty else { return }
        await persistToken(fcmToken, userID: userID, role: role)
    }

    private func persistToken(_ token: String, userID: String? = nil, role: UserRole? = nil) async {
        let resolvedID = userID ?? lastUserID
        let resolvedRole = role ?? lastRole
        guard let resolvedID, let resolvedRole, !token.isEmpty else { return }
        lastUserID = resolvedID
        lastRole = resolvedRole
        let firestore = Firestore.firestore()
        let payload: [String: Any] = [
            "fcmToken": token,
            "fcmTokenUpdatedAt": FieldValue.serverTimestamp(),
            "fcmUpdatedAt": FieldValue.serverTimestamp()
        ]
        if resolvedRole == .driver {
            try? await firestore.collection("drivers").document(resolvedID).setData(payload, merge: true)
            try? await firestore.collection("users").document(resolvedID).updateData(payload)
        } else {
            try? await firestore.collection("users").document(resolvedID).setData(payload, merge: true)
        }
    }
}

extension PushNotificationService: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        if #available(iOS 14.0, *) {
            return [.banner, .list, .sound, .badge]
        }
        return [.alert, .sound, .badge]
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let userInfo = response.notification.request.content.userInfo
        await MainActor.run {
            RideAlertService.shared.openRideRequest(userInfo: userInfo)
        }
    }
}

extension PushNotificationService: MessagingDelegate {
    nonisolated func messaging(_ messaging: Messaging, didReceiveRegistrationToken fcmToken: String?) {
        guard let fcmToken, !fcmToken.isEmpty else { return }
        Task { @MainActor in
            self.fcmToken = fcmToken
            await self.persistToken(fcmToken)
        }
    }
}
