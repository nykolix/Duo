import ActivityKit
import SwiftUI
import UnoLiveActivityKit
import WidgetKit

struct DuoWidgetExtensionEntry: TimelineEntry {
    let date: Date
}

struct DuoWidgetExtensionProvider: TimelineProvider {
    func placeholder(in context: Context) -> DuoWidgetExtensionEntry {
        DuoWidgetExtensionEntry(date: Date())
    }

    func getSnapshot(in context: Context, completion: @escaping (DuoWidgetExtensionEntry) -> Void) {
        completion(DuoWidgetExtensionEntry(date: Date()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<DuoWidgetExtensionEntry>) -> Void) {
        let entry = DuoWidgetExtensionEntry(date: Date())
        let timeline = Timeline(entries: [entry], policy: .after(Date().addingTimeInterval(1800)))
        completion(timeline)
    }
}

struct DuoWidgetExtensionEntryView: View {
    var entry: DuoWidgetExtensionProvider.Entry

    var body: some View {
        Text(entry.date, style: .time)
            .padding(8)
    }
}

struct DuoWidgetExtensionWidget: Widget {
    let kind: String = "com.zeesign.uno2.duowidgetextension.widget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: DuoWidgetExtensionProvider()) { entry in
            DuoWidgetExtensionEntryView(entry: entry)
        }
        .configurationDisplayName("Uno")
        .description("Uno widget.")
    }
}

struct UnoGatewayLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: UnoGatewayActivityAttributes.self) { context in
            UnoGatewayLiveActivityLockScreenView(context: context)
                .activityBackgroundTint(Color.black.opacity(0.86))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label(context.attributes.title, systemImage: "hourglass")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                }

                DynamicIslandExpandedRegion(.trailing) {
                    Text(
                        timerInterval: gatewayTimerRange(
                            deadline: context.state.deadline
                        ),
                        countsDown: true,
                        showsHours: false
                    )
                    .font(.system(size: 14, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.white)
                    .frame(maxWidth: 64)
                }

                DynamicIslandExpandedRegion(.center) {
                    Text(gatewayDetail(context.state))
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.8))
                        .lineLimit(1)
                }
            } compactLeading: {
                Image(systemName: "hourglass")
                    .foregroundStyle(.white)
            } compactTrailing: {
                Text(
                    timerInterval: gatewayTimerRange(
                        deadline: context.state.deadline
                    ),
                    countsDown: true,
                    showsHours: false
                )
                .font(.system(size: 12, weight: .semibold).monospacedDigit())
                .foregroundStyle(.white)
                .frame(maxWidth: 52)
            } minimal: {
                Image(systemName: "hourglass")
                    .foregroundStyle(.white)
            }
            .widgetURL(URL(string: "uno://gateway"))
            .keylineTint(Color(red: 0.35, green: 0.39, blue: 0.95))
        }
    }
}

private struct UnoGatewayLiveActivityLockScreenView: View {
    let context: ActivityViewContext<UnoGatewayActivityAttributes>

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "hourglass.circle.fill")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(Color(red: 0.45, green: 0.48, blue: 1.0))

                Text(context.attributes.title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)

                Spacer(minLength: 0)

                Text(context.state.status)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(
                        context.state.isFrozen
                            ? Color(red: 0.45, green: 0.86, blue: 0.64)
                            : Color.white.opacity(0.7)
                    )
            }

            if let detail = context.state.detail, !detail.isEmpty {
                Text(detail)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white.opacity(0.86))
                    .lineLimit(1)
            }

            HStack(spacing: 8) {
                Text("Gateway stays online for")
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.65))

                Spacer(minLength: 0)

                Text(
                    timerInterval: gatewayTimerRange(
                        deadline: context.state.deadline
                    ),
                    countsDown: true,
                    showsHours: false
                )
                .font(.system(size: 14, weight: .semibold).monospacedDigit())
                .foregroundStyle(.white)
            }
        }
        .padding(16)
    }
}

private func gatewayDetail(
    _ state: UnoGatewayActivityAttributes.ContentState
) -> String {
    if let detail = state.detail, !detail.isEmpty {
        return detail
    }
    return state.status
}

private func gatewayTimerRange(deadline: Date) -> ClosedRange<Date> {
    let now = Date()
    return now...max(now.addingTimeInterval(1), deadline)
}

@main
struct DuoWidgetExtensionBundle: WidgetBundle {
    var body: some Widget {
        DuoWidgetExtensionWidget()
        UnoGatewayLiveActivityWidget()
    }
}
