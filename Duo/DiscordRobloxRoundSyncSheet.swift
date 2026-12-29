import SwiftUI

/// Aligns the local game timer with the phase and countdown shown in the game.
struct DiscordRobloxRoundSyncSheet: View {
    @ObservedObject private var roblox = DiscordRobloxPresence.shared
    @Environment(\.dismiss) private var dismiss
    @State private var phases: [DiscordRobloxRoundPhaseChoice] = []
    @State private var phaseID = 0
    @State private var minutes = 3
    @State private var seconds = 0
    @State private var didLoad = false

    private var selectedPhase: DiscordRobloxRoundPhaseChoice? {
        phases.first { $0.id == phaseID }
    }

    private var maxMinutes: Int {
        guard let phase = selectedPhase else { return 3 }
        return max(0, phase.seconds / 60)
    }

    private var maxSeconds: Int {
        guard let phase = selectedPhase else { return 59 }
        return min(59, max(0, phase.seconds - minutes * 60))
    }

    private var totalSeconds: Int {
        minutes * 60 + seconds
    }

    private var canSync: Bool {
        selectedPhase != nil && totalSeconds > 0
    }

    var body: some View {
        NavigationStack {
            ZStack {
                DiscordTheme.sidebar.ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        Text("Pick what the game shows right now. Uno keeps counting from there by itself.")
                            .font(.system(size: 13))
                            .foregroundStyle(DiscordTheme.muted)
                            .fixedSize(horizontal: false, vertical: true)

                        VStack(alignment: .leading, spacing: 8) {
                            Text("Game phase")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(DiscordTheme.subtle)

                            LazyVGrid(
                                columns: [GridItem(.adaptive(minimum: 96), spacing: 8)],
                                spacing: 8
                            ) {
                                ForEach(phases) { phase in
                                    phaseChip(phase)
                                }
                            }

                            Text("Intermission 1 comes after Round 1, Intermission 2 after Round 2, and Intermission 3 after the loading screen.")
                                .font(.system(size: 11))
                                .foregroundStyle(DiscordTheme.muted)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        VStack(alignment: .leading, spacing: 8) {
                            Text("Time left in game")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(DiscordTheme.subtle)

                            HStack(spacing: 0) {
                                VStack(spacing: 2) {
                                    Text("Minutes")
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundStyle(DiscordTheme.muted)

                                    Picker("Minutes", selection: $minutes) {
                                        ForEach(0...maxMinutes, id: \.self) { value in
                                            Text("\(value)")
                                                .font(.system(size: 17, weight: .medium))
                                                .foregroundStyle(DiscordTheme.text)
                                                .tag(value)
                                        }
                                    }
                                    .pickerStyle(.wheel)
                                    .frame(height: 116)
                                    .clipped()
                                }
                                .frame(maxWidth: .infinity)

                                VStack(spacing: 2) {
                                    Text("Seconds")
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundStyle(DiscordTheme.muted)

                                    Picker("Seconds", selection: $seconds) {
                                        ForEach(0...maxSeconds, id: \.self) { value in
                                            Text(String(format: "%02d", value))
                                                .font(.system(size: 17, weight: .medium).monospacedDigit())
                                                .foregroundStyle(DiscordTheme.text)
                                                .tag(value)
                                        }
                                    }
                                    .pickerStyle(.wheel)
                                    .frame(height: 116)
                                    .clipped()
                                }
                                .frame(maxWidth: .infinity)
                            }
                            .background(
                                DiscordTheme.surface,
                                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                            )
                        }
                    }
                    .padding(18)
                }
            }
            .navigationTitle("Match Game Timer")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(DiscordTheme.sidebar, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(DiscordTheme.preferredColorScheme, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                    .foregroundStyle(DiscordTheme.muted)
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button("Sync") {
                        roblox.syncLocalRound(
                            phaseIndex: phaseID,
                            remainingSeconds: totalSeconds
                        )
                        dismiss()
                    }
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(
                        canSync ? DiscordTheme.accent : DiscordTheme.subtle
                    )
                    .disabled(!canSync)
                }
            }
        }
        .preferredColorScheme(DiscordTheme.preferredColorScheme)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(DiscordTheme.sidebar)
        .onAppear(perform: load)
        .onChange(of: phaseID) { _, _ in
            guard didLoad, let phase = selectedPhase else { return }
            let remaining = min(max(totalSeconds, 1), phase.seconds)
            minutes = remaining / 60
            seconds = remaining % 60
        }
        .onChange(of: minutes) { _, _ in
            if seconds > maxSeconds {
                seconds = maxSeconds
            }
        }
    }

    private func phaseChip(_ phase: DiscordRobloxRoundPhaseChoice) -> some View {
        let selected = phase.id == phaseID
        let duration = durationText(phase.seconds)
        return Button {
            phaseID = phase.id
        } label: {
            VStack(spacing: 2) {
                Text(phase.title)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)

                Text(duration)
                    .font(.system(size: 10, weight: .medium).monospacedDigit())
                    .opacity(0.8)
            }
            .foregroundStyle(selected ? Color.white : DiscordTheme.text)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .padding(.horizontal, 6)
            .background(
                selected ? DiscordTheme.accent : DiscordTheme.surface,
                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(
                        selected ? Color.clear : Color.white.opacity(0.05),
                        lineWidth: 1
                    )
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(phase.title), \(duration)")
    }

    private func load() {
        guard !didLoad else { return }
        let choices = roblox.localRoundSyncChoices()
        phases = choices
        if let selection = roblox.localRoundSyncSelection(),
           let phase = choices.first(where: { $0.id == selection.phaseIndex }) {
            phaseID = phase.id
            let remaining = min(max(selection.remainingSeconds, 1), phase.seconds)
            minutes = remaining / 60
            seconds = remaining % 60
        } else if let first = choices.first {
            phaseID = first.id
            minutes = first.seconds / 60
            seconds = first.seconds % 60
        }
        didLoad = true
    }

    private func durationText(_ total: Int) -> String {
        let value = max(0, total)
        return String(format: "%d:%02d", value / 60, value % 60)
    }
}
