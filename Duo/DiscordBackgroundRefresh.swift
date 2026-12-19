import BackgroundTasks
import UIKit
import UserNotifications

final class DuoAppDelegate: NSObject, UIApplicationDelegate {
    static let refreshTaskIdentifier = "com.duowebviewer.ios.unread-check"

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

        UNUserNotificationCenter.current().requestAuthorization(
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

        let work = Task {
            await DiscordUnreadChecker.run()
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
