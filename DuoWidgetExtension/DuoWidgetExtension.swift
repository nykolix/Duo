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

private let unoLiveAccent = Color(red: 0.45, green: 0.48, blue: 1.0)
private let unoLiveMint = Color(red: 0.45, green: 0.90, blue: 0.68)
private let unoLiveInk = Color(red: 0.055, green: 0.06, blue: 0.10)

struct UnoGatewayLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: UnoGatewayActivityAttributes.self) { context in
            UnoGatewayLiveActivityLockScreenView(context: context)
                .activityBackgroundTint(unoLiveInk)
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let state = context.state
            let accent = state.isFrozen ? unoLiveMint : unoLiveAccent

            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 8) {
                        ZStack {
                            Circle()
                                .fill(accent.opacity(0.22))
                                .frame(width: 30, height: 30)
                            Circle()
                                .stroke(accent.opacity(0.55), lineWidth: 1)
                                .frame(width: 30, height: 30)
                            Image(systemName: state.isFrozen ? "snowflake" : "hourglass")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(accent)
                        }

                        VStack(alignment: .leading, spacing: 0) {
                            Text(context.attributes.title)
                                .font(.system(size: 14, weight: .bold, design: .rounded))
                                .foregroundStyle(.white)
                            Text(state.isFrozen ? "Freeze active" : "Gateway active")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.55))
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
                    .font(.system(size: 18, weight: .heavy, design: .rounded).monospacedDigit())
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 72, alignment: .trailing)
                }

                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 7) {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(accent)
                                .frame(width: 6, height: 6)
                            Text(state.status)
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(accent)

                            if let detail = state.detail, !detail.isEmpty {
                                Text("·")
                                    .foregroundStyle(.white.opacity(0.3))
                                Image(systemName: "music.note")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(.white.opacity(0.8))
                                Text(detail)
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(.white.opacity(0.85))
                                    .lineLimit(1)
                            }

                            Spacer(minLength: 0)
                        }

                        if let startedAt = state.startedAt {
                            ProgressView(
                                timerInterval: gatewayProgressRange(
                                    startedAt: startedAt,
                                    deadline: state.deadline
                                ),
                                countsDown: true
                            )
                            .progressViewStyle(.linear)
                            .tint(accent)
                        }
                    }
                }
            } compactLeading: {
                ZStack {
                    Circle()
                        .fill(accent.opacity(0.22))
                        .frame(width: 22, height: 22)
                    Image(systemName: state.isFrozen ? "snowflake" : "hourglass")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(accent)
                }
            } compactTrailing: {
                Text(
                    timerInterval: gatewayTimerRange(
                        deadline: state.deadline
                    ),
                    countsDown: true,
                    showsHours: false
                )
                .font(.system(size: 13, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundStyle(.white)
                .frame(maxWidth: 52)
            } minimal: {
                Image(systemName: state.isFrozen ? "snowflake" : "hourglass")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(accent)
            }
            .widgetURL(URL(string: "uno://gateway"))
            .keylineTint(accent)
        }
    }
}

private struct UnoGatewayLiveActivityLockScreenView: View {
    let context: ActivityViewContext<UnoGatewayActivityAttributes>

    private var state: UnoGatewayActivityAttributes.ContentState {
        context.state
    }

    private var accent: Color {
        state.isFrozen ? unoLiveMint : unoLiveAccent
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                ZStack {
                    Circle()
                        .fill(unoLiveAccent.opacity(0.20))
                        .frame(width: 38, height: 38)
                    Circle()
                        .stroke(unoLiveAccent.opacity(0.65), lineWidth: 1)
                        .frame(width: 38, height: 38)
                    Image(systemName: state.isFrozen ? "snowflake" : "hourglass")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(unoLiveAccent)
                }

                VStack(alignment: .leading, spacing: 1) {
                    Text(context.attributes.title)
                        .font(.system(size: 16, weight: .heavy, design: .rounded))
                        .foregroundStyle(.white)
                    Text(state.isFrozen ? "FREEZE ACTIVE" : "GATEWAY ACTIVE")
                        .font(.system(size: 9, weight: .bold))
                        .kerning(1.1)
                        .foregroundStyle(.white.opacity(0.45))
                }

                Spacer(minLength: 8)

                HStack(spacing: 5) {
                    Circle()
                        .fill(accent)
                        .frame(width: 6, height: 6)
                    Text(state.status)
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(accent)
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(accent.opacity(0.14), in: Capsule())
                .overlay(
                    Capsule()
                        .stroke(accent.opacity(0.30), lineWidth: 0.8)
                )
            }

            if let detail = state.detail, !detail.isEmpty {
                HStack(spacing: 7) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(unoLiveAccent.opacity(0.16))
                            .frame(width: 24, height: 24)
                        Image(systemName: "music.note")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(unoLiveAccent)
                    }

                    Text(detail)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.92))
                        .lineLimit(1)
                }
            }

            VStack(spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Gateway stays online for")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.white.opacity(0.55))
                        Text(state.isFrozen ? "Freeze timer · ends automatically" : "Gateway connection")
                            .font(.system(size: 10))
                            .foregroundStyle(.white.opacity(0.35))
                            .lineLimit(1)
                    }

                    Spacer(minLength: 4)

                    Text(
                        timerInterval: gatewayTimerRange(
                            deadline: state.deadline
                        ),
                        countsDown: true,
                        showsHours: false
                    )
                    .font(.system(size: 26, weight: .heavy, design: .rounded).monospacedDigit())
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 96, alignment: .trailing)
                }

                if let startedAt = state.startedAt {
                    ProgressView(
                        timerInterval: gatewayProgressRange(
                            startedAt: startedAt,
                            deadline: state.deadline
                        ),
                        countsDown: true
                    )
                    .progressViewStyle(.linear)
                    .tint(accent)
                }
            }
            .padding(12)
            .background(
                Color.white.opacity(0.055),
                in: RoundedRectangle(cornerRadius: 16, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(Color.white.opacity(0.07), lineWidth: 1)
            )
        }
        .padding(16)
        .background(alignment: .topTrailing) {
            Circle()
                .stroke(unoLiveAccent.opacity(0.12), lineWidth: 14)
                .frame(width: 150, height: 150)
                .offset(x: 48, y: -72)
        }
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
