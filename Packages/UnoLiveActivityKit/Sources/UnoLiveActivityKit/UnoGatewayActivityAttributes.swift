import ActivityKit
import Foundation

public struct UnoGatewayActivityAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        public var status: String
        public var detail: String?
        public var isFrozen: Bool
        public var deadline: Date

        public init(
            status: String,
            detail: String?,
            isFrozen: Bool,
            deadline: Date
        ) {
            self.status = status
            self.detail = detail
            self.isFrozen = isFrozen
            self.deadline = deadline
        }
    }

    public var title: String

    public init(title: String = "Uno") {
        self.title = title
    }
}
