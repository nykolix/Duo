import ActivityKit
import Foundation
import UnoLiveActivityKit

@MainActor
final class DiscordGatewayLiveActivity {
    static let shared = DiscordGatewayLiveActivity()

    private var activity: Activity<UnoGatewayActivityAttributes>?

    private init() {}

    func start(deadline: Date, detail: String?) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }

        let state = UnoGatewayActivityAttributes.ContentState(
            status: "Gateway frozen",
            detail: detail,
            isFrozen: true,
            deadline: deadline
        )
        let content = ActivityContent(state: state, staleDate: deadline)

        if let existing = Activity<UnoGatewayActivityAttributes>.activities.first {
            activity = existing
            Task {
                await existing.update(content)
            }
            return
        }

        let attributes = UnoGatewayActivityAttributes(title: "Uno")

        do {
            activity = try Activity.request(
                attributes: attributes,
                content: content,
                pushType: nil
            )
        } catch {
            activity = nil
        }
    }

    func end(status: String) {
        activity = nil

        let activities = Activity<UnoGatewayActivityAttributes>.activities
        guard !activities.isEmpty else { return }

        let content = ActivityContent(
            state: UnoGatewayActivityAttributes.ContentState(
                status: status,
                detail: nil,
                isFrozen: false,
                deadline: Date()
            ),
            staleDate: nil
        )

        Task {
            for item in activities {
                await item.end(content, dismissalPolicy: .immediate)
            }
        }
    }
}
