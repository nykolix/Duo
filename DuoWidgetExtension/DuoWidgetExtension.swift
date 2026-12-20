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
    let kind: String = "com.uno.ios.duowidgetextension.widget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: DuoWidgetExtensionProvider()) { entry in
            DuoWidgetExtensionEntryView(entry: entry)
        }
        .configurationDisplayName("Uno")
        .description("Uno widget.")
    }
}

private let unoLiveAccent = Color(red: 0.35, green: 0.39, blue: 0.95)
private let unoLiveGreen = Color(red: 0.25, green: 0.78, blue: 0.48)
private let unoLiveInk = Color(red: 0.075, green: 0.075, blue: 0.09)

struct UnoGatewayLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: UnoGatewayActivityAttributes.self) { context in
            UnoGatewayLiveActivityLockScreenView(context: context)
                .activityBackgroundTint(unoLiveInk)
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let state = context.state
            let activeColor = state.isFrozen ? unoLiveGreen : unoLiveAccent

            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 8) {
                        Image(systemName: state.isFrozen ? "snowflake" : "hourglass")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(unoLiveAccent)
                            .frame(width: 28, height: 28)
                            .background(unoLiveAccent.opacity(0.16), in: Circle())

                        VStack(alignment: .leading, spacing: 1) {
                            Text(context.attributes.title)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(.white)
                            HStack(spacing: 4) {
                                Circle()
                                    .fill(activeColor)
                                    .frame(width: 5, height: 5)
                                Text(state.status)
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(activeColor)
                                    .lineLimit(1)
                            }
                        }
                    }
                }

                DynamicIslandExpandedRegion(.trailing) {
                    Text(
                        timerInterval: gatewayTimerRange(
                            deadline: state.deadline
                        ),
                        countsDown: true,
                        showsHours: false
                    )
                    .font(.system(size: 18, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 70, alignment: .trailing)
                }

                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 8) {
                        if let detail = state.detail, !detail.isEmpty {
                            HStack(spacing: 6) {
                                Image(systemName: "music.note")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(.white.opacity(0.6))
                                Text(detail)
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(.white.opacity(0.85))
                                    .lineLimit(1)
                                Spacer(minLength: 0)
                            }
                        }

                        if let startedAt = state.startedAt {
                            ProgressView(
                                timerInterval: gatewayProgressRange(
                                    startedAt: startedAt,
                                    deadline: state.deadline
                                ),
                                countsDown: true
                            ) {
                                EmptyView()
                            } currentValueLabel: {
                                EmptyView()
                            }
                            .progressViewStyle(.linear)
                            .tint(activeColor)
                        }
                    }
                }
            } compactLeading: {
                Image(systemName: state.isFrozen ? "snowflake" : "hourglass")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(unoLiveAccent)
            } compactTrailing: {
                Text(
                    timerInterval: gatewayTimerRange(
                        deadline: state.deadline
                    ),
                    countsDown: true,
                    showsHours: false
                )
                .font(.system(size: 13, weight: .semibold).monospacedDigit())
                .foregroundStyle(.white)
                .frame(maxWidth: 52)
            } minimal: {
                Image(systemName: state.isFrozen ? "snowflake" : "hourglass")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(unoLiveAccent)
            }
            .widgetURL(URL(string: "uno://gateway"))
            .keylineTint(unoLiveAccent)
        }
    }
}

private struct UnoGatewayLiveActivityLockScreenView: View {
    let context: ActivityViewContext<UnoGatewayActivityAttributes>

    private var state: UnoGatewayActivityAttributes.ContentState {
        context.state
    }

    private var activeColor: Color {
        state.isFrozen ? unoLiveGreen : unoLiveAccent
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: state.isFrozen ? "snowflake" : "hourglass")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(unoLiveAccent)
                    .frame(width: 32, height: 32)
                    .background(unoLiveAccent.opacity(0.16), in: Circle())

                Text(context.attributes.title)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)

                Spacer(minLength: 8)

                HStack(spacing: 5) {
                    Circle()
                        .fill(activeColor)
                        .frame(width: 6, height: 6)
                    Text(state.status)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(activeColor)
                }
            }

            if let detail = state.detail, !detail.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "music.note")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.55))
                    Text(detail)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.white.opacity(0.9))
                        .lineLimit(1)
                }
            }

            Rectangle()
                .fill(Color.white.opacity(0.08))
                .frame(height: 1)

            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("Gateway stays online for")
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.6))

                Spacer(minLength: 4)

                Text(
                    timerInterval: gatewayTimerRange(
                        deadline: state.deadline
                    ),
                    countsDown: true,
                    showsHours: false
                )
                .font(.system(size: 22, weight: .semibold).monospacedDigit())
                .foregroundStyle(.white)
                .multilineTextAlignment(.trailing)
                .frame(maxWidth: 90, alignment: .trailing)
            }

            if let startedAt = state.startedAt {
                ProgressView(
                    timerInterval: gatewayProgressRange(
                        startedAt: startedAt,
                        deadline: state.deadline
                    ),
                    countsDown: true
                ) {
                    EmptyView()
                } currentValueLabel: {
                    EmptyView()
                }
                .progressViewStyle(.linear)
                .tint(activeColor)
            }
        }
        .padding(16)
    }
}

private func gatewayTimerRange(deadline: Date) -> ClosedRange<Date> {
    let now = Date()
    return now...max(now.addingTimeInterval(1), deadline)
}

private func gatewayProgressRange(startedAt: Date, deadline: Date) -> ClosedRange<Date> {
    let now = Date()
    let upper = max(deadline, now.addingTimeInterval(1))
    let lower = min(startedAt, upper.addingTimeInterval(-1))
    return lower...upper
}

@main
struct DuoWidgetExtensionBundle: WidgetBundle {
    var body: some Widget {
        DuoWidgetExtensionWidget()
        UnoGatewayLiveActivityWidget()
    }
}
