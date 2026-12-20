import ActivityKit
import Foundation
import UIKit
import UnoLiveActivityKit

@MainActor
final class DiscordGatewayLiveActivity {
    static let shared = DiscordGatewayLiveActivity()

    private var activity: Activity<UnoGatewayActivityAttributes>?
    private var generation = 0

    private init() {}

    func start(deadline: Date, detail: String?) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }

        generation += 1
        let currentGeneration = generation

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
                guard generation == currentGeneration else { return }
                await existing.update(content)
            }
            return
        }

        guard UIApplication.shared.applicationState != .background else {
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
        generation += 1
        let currentGeneration = generation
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
            guard generation == currentGeneration else { return }
            for item in activities {
                await item.end(content, dismissalPolicy: .immediate)
            }
        }
    }
}
