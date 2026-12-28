import BackgroundTasks
import UIKit
import UserNotifications

final class DuoAppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    /// The identifier Info.plist permits, so re-signing with another bundle
    /// identifier (e.g. a reused App ID slot) cannot make registration fail.
    static var refreshTaskIdentifier: String {
        let permitted = Bundle.main.object(
            forInfoDictionaryKey: "BGTaskSchedulerPermittedIdentifiers"
        ) as? [String]

        if let match = permitted?.first(where: { $0.hasSuffix("unread-check") }) {
            return match
        }
        if let first = permitted?.first, !first.isEmpty {
            return first
        }
        return "com.uno.ios.unread-check"
    }

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        BGTaskScheduler.shared.register(
            forTaskWithIdentifier: Self.refreshTaskIdentifier,
            using: nil
        ) { task in
            guard let refreshTask = task as? BGAppRefreshTask else {
                task.setTaskCompleted(success: false)
                return
            }
            DiscordBackgroundRefresh.handle(refreshTask)
        }

        let notificationCenter = UNUserNotificationCenter.current()
        notificationCenter.delegate = self
        DiscordNotificationReply.registerCategories()
        notificationCenter.requestAuthorization(
            options: [.alert, .sound, .badge]
        ) { _, _ in
            DiscordUnreadStore.shared.updateBadge()
        }

        DiscordUnreadStore.shared.updateBadge()
        return true
    }

    func applicationDidEnterBackground(_ application: UIApplication) {
        DiscordBackgroundRefresh.scheduleNext()
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound, .badge])
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let userInfo = response.notification.request.content.userInfo

        if response.actionIdentifier == DiscordNotificationReply.actionIdentifier {
            let text = (response as? UNTextInputNotificationResponse)?.userText ?? ""
            let channelID = userInfo["channelID"] as? String ?? ""
            let identifier = response.notification.request.identifier

            Task { @MainActor in
                let sent = await DiscordNotificationReply.sendReply(
                    text,
                    channelID: channelID
                )
                if sent {
                    center.removeDeliveredNotifications(withIdentifiers: [identifier])
                }
                completionHandler()
            }
            return
        }

        if response.actionIdentifier == DiscordFriendRequestNotification.acceptActionIdentifier ||
            response.actionIdentifier == DiscordFriendRequestNotification.declineActionIdentifier {
            let userID = userInfo["userID"] as? String ?? ""
            let identifier = response.notification.request.identifier
            let accepted = response.actionIdentifier ==
                DiscordFriendRequestNotification.acceptActionIdentifier

            Task { @MainActor in
                let succeeded = await DiscordFriendRequestNotification.respond(
                    actionIdentifier: response.actionIdentifier,
                    userID: userID
                )
                if succeeded {
                    center.removeDeliveredNotifications(withIdentifiers: [identifier])
                } else {
                    await DiscordBackgroundNotifications.scheduleFriendRequestError(
                        accepted: accepted
                    )
                }
                completionHandler()
            }
            return
        }

        if userInfo["kind"] as? String == "friendRequest" {
            Task { @MainActor in
                DiscordNotificationRouter.shared.openAddFriend()
            }
            completionHandler()
            return
        }

        if let channelID = userInfo["channelID"] as? String {
            let guildID = userInfo["guildID"] as? String
            let kindValue = userInfo["kind"] as? String
            let kind: DiscordConversation.Kind? = kindValue
                .map(DiscordConversation.Kind.init(notificationValue:)) ??
                (guildID == nil ? .directMessage : .textChannel)

            let route = DiscordNotificationRoute(
                channelID: channelID,
                messageID: userInfo["messageID"] as? String,
                guildID: guildID,
                channelTitle: userInfo["channelTitle"] as? String,
                guildName: userInfo["guildName"] as? String,
                kind: kind
            )

            Task { @MainActor in
                DiscordNotificationRouter.shared.open(route)
            }
        }

        completionHandler()
    }
}

enum DiscordBackgroundRefresh {
    static func scheduleNext() {
        let request = BGAppRefreshTaskRequest(
            identifier: DuoAppDelegate.refreshTaskIdentifier
        )
        request.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)

        BGTaskScheduler.shared.cancel(
            taskRequestWithIdentifier: DuoAppDelegate.refreshTaskIdentifier
        )

        do {
            try BGTaskScheduler.shared.submit(request)
        } catch {
            // Background refresh is best-effort; iOS may reject or delay requests.
        }
    }

    static func handle(_ task: BGAppRefreshTask) {
        scheduleNext()

        let work = Task { () -> Bool in
            await DiscordWakeBridge.wakeForBackgroundRefresh()
            let success = await DiscordUnreadChecker.run()
            return success && !Task.isCancelled
        }

        task.expirationHandler = {
            work.cancel()
        }

        Task {
            let success = await work.value
            task.setTaskCompleted(success: success)
        }
    }
}
