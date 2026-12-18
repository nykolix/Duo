import SwiftUI

struct IntroView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    Image(systemName: "arrow.left.arrow.right.circle.fill")
                        .font(.system(size: 54, weight: .semibold))
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(.tint)

                    VStack(alignment: .leading, spacing: 10) {
                        Text("One app, two full websites.")
                            .font(.largeTitle.bold())
                        Text("Sign in to Discord and Instagram once. Both stay signed in and keep your place while you switch.")
                            .font(.body)
                            .foregroundStyle(.secondary)
                    }

                    VStack(alignment: .leading, spacing: 18) {
                        IntroRow(
                            symbol: "arrow.left.arrow.right",
                            title: "Instant switching",
                            detail: "Use the bottom bar to move between both full-screen interfaces."
                        )
                        IntroRow(
                            symbol: "lock.fill",
                            title: "Sessions stay put",
                            detail: "Switching doesn’t reload the sites, and both logins persist after relaunch."
                        )
                        IntroRow(
                            symbol: "ellipsis.circle.fill",
                            title: "More controls",
                            detail: "Reload, go back or forward, open in Safari, or reset both logins."
                        )
                        IntroRow(
                            symbol: "exclamationmark.triangle.fill",
                            title: "Web-viewer limits",
                            detail: "Push notifications aren’t available. Voice, uploads, and Google or Apple sign-in depend on each site inside an embedded browser."
                        )
                    }
                }
                .padding(24)
            }
            .safeAreaInset(edge: .bottom) {
                Button {
                    dismiss()
                } label: {
                    Text("Got it")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .padding(.horizontal, 24)
                .padding(.vertical, 10)
                .background(.ultraThinMaterial, ignoresSafeAreaEdges: .bottom)
            }
            .navigationTitle("Welcome to Duo")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

private struct IntroRow: View {
    let symbol: String
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .semibold))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(.tint)
                .frame(width: 38, height: 38)
                .background(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(Color.accentColor.opacity(0.12))
                )

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.headline)
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

struct AboutView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("How it works") {
                    Text("Duo shows the real mobile websites for Discord and Instagram in two persistent web views. The bottom bar switches between them without reloading.")
                }

                Section("Not included") {
                    Text("Push notifications and background refresh aren’t available. Discord voice and video, Instagram uploads, and Google or Apple sign-in depend on how each site behaves in an embedded browser.")
                }

                Section("Sign-in help") {
                    Text("Sign in inside each tab. If Google or Apple sign-in is blocked inside the web view, use email and password or open the page in Safari. Sessions are stored on this device until you reset both logins.")
                }

                Section("Notes") {
                    Text("Duo is an unofficial viewer and isn’t affiliated with Discord or Instagram.")
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("About & limits")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
        }
    }
}
