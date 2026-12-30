import UIKit
import UserNotifications

/// Registers for push and routes a tapped notification to its bot.
final class PushManager: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        #if canImport(MetricKit)
        CrashCatcher.shared.start()
        #endif
        #if targetEnvironment(macCatalyst)
        WheelScrollFix.install()
        #endif
        UNUserNotificationCenter.current().delegate = self
        NotificationActions.register()
        // First, so a bot's call that woke the app is delivered.
        IncomingCalls.shared.start()
        Task { @MainActor in
            LiveActivities.listen()
            BotActionIntent.arrived = { AppStore.shared.takeBotAction() }
            AppStore.shared.takeBotAction()
        }
        // Health and Places wake the app in the background, and deliver only to an app that's listening again.
        Task { @MainActor in await AppStore.shared.startDeviceSources() }
        return true
    }

    /// The prompt shows once. After that this only refreshes the device token.
    @MainActor
    static func requestPermission() {
        Task {
            let granted = (try? await UNUserNotificationCenter.current()
                .requestAuthorization(options: [.alert, .sound, .badge])) ?? false
            if granted { UIApplication.shared.registerForRemoteNotifications() }
        }
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        let token = deviceToken.map { String(format: "%02x", $0) }.joined()
        Task { await AppStore.shared.registerDevice(token: token) }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        // Like Messages: no banner for the chat you're already reading. The message is right there.
        // An answer that didn't go through is always said: nothing in the chat shows it.
        let info = notification.request.content.userInfo
        let profile = info[NotificationActions.failedKey] == nil ? info["profile"] as? String : nil
        nonisolated(unsafe) let done = completionHandler
        Task { @MainActor in
            done(profile.map(AppStore.shared.isViewing) == true ? [] : [.banner, .sound])
        }
    }

    /// The completion handler goes back to iOS on the main thread. Finishing on another thread, as the
    /// async form of this method did, made UIKit abort when a notification was tapped.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        let info = NotificationActions.Info(response)
        let screen = response.notification.request.content.userInfo["screen"] as? String
        let action = response.actionIdentifier
        let text = (response as? UNTextInputNotificationResponse)?.userText
        // Safe: it's only ever called once, on the main thread.
        nonisolated(unsafe) let done = completionHandler
        Task { @MainActor in
            if action == "call", let profile = info.profile {
                // The brief's Call: open its chat, where the brief is the latest message, and call from there.
                AppStore.shared.pendingCall = profile
                AppStore.shared.pendingOpen = ChatOpening(profile: profile, session: info.session)
            } else if action == UNNotificationDefaultActionIdentifier, let screen {
                // About a screen, not a chat: a bot's proposal for the watch guide opens the guide.
                AppStore.shared.pendingScreen = screen
            } else if action == UNNotificationDefaultActionIdentifier {
                AppStore.shared.pendingOpen = info.profile.map { ChatOpening(profile: $0, session: info.session, draft: info.unsent) }
            } else {
                // iOS keeps the app awake until `done`, so a Reply or Allow from a locked phone finishes.
                await NotificationActions.perform(action, text: text, info: info)
            }
            done()
        }
    }
}
