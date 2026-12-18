import SwiftUI

struct RootView: View {
    @StateObject private var discord: WebPaneModel
    @StateObject private var instagram: WebPaneModel

    @AppStorage("selectedService") private var selectedRaw = Service.discord.rawValue
    @AppStorage("didShowIntro") private var didShowIntro = false

    @State private var activeSheet: ActiveSheet?
    @State private var showingResetConfirmation = false

    init() {
        _discord = StateObject(wrappedValue: WebPaneModel(service: .discord))
        _instagram = StateObject(wrappedValue: WebPaneModel(service: .instagram))
    }

    private var selectedService: Service {
        Service(rawValue: selectedRaw) ?? .discord
    }

    private var currentModel: WebPaneModel {
        selectedService == .discord ? discord : instagram
    }

    var body: some View {
        ZStack {
            WebPaneView(model: discord)
                .opacity(selectedService == .discord ? 1 : 0)
                .allowsHitTesting(selectedService == .discord)
                .accessibilityHidden(selectedService != .discord)

            WebPaneView(model: instagram)
                .opacity(selectedService == .instagram ? 1 : 0)
                .allowsHitTesting(selectedService == .instagram)
                .accessibilityHidden(selectedService != .instagram)
        }
        .background(Color(uiColor: .systemBackground).ignoresSafeArea())
        .safeAreaInset(edge: .bottom, spacing: 0) {
            DuoTabBar(
                selected: selectedService,
                canGoBack: currentModel.canGoBack,
                canGoForward: currentModel.canGoForward,
                onSelect: select,
                onReload: { currentModel.reload() },
                onBack: { currentModel.goBack() },
                onForward: { currentModel.goForward() },
                onOpenInSafari: { currentModel.openInSafari() },
                onResetLogins: { showingResetConfirmation = true },
                onAbout: { activeSheet = .about }
            )
        }
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .intro:
                IntroView()
            case .about:
                AboutView()
            }
        }
        .alert("Reset both logins?", isPresented: $showingResetConfirmation) {
            Button("Cancel", role: .cancel) {}
            Button("Reset", role: .destructive) {
                resetLogins()
            }
        } message: {
            Text("This clears cookies and site data for Discord and Instagram. You’ll need to sign in again in both tabs.")
        }
        .onAppear {
            if Service(rawValue: selectedRaw) == nil {
                selectedRaw = Service.discord.rawValue
            }

            ensureLoaded(selectedService)

            if !didShowIntro {
                didShowIntro = true
                activeSheet = .intro
            }
        }
    }

    private func ensureLoaded(_ service: Service) {
        switch service {
        case .discord:
            discord.loadIfNeeded()
        case .instagram:
            instagram.loadIfNeeded()
        }
    }

    private func select(_ service: Service) {
        guard service != selectedService else { return }
        currentModel.dismissKeyboard()
        selectedRaw = service.rawValue
        ensureLoaded(service)
    }

    private func resetLogins() {
        WebPaneModel.clearWebsiteData {
            discord.resetAfterClearing()
            instagram.resetAfterClearing()
        }
    }
}

private enum ActiveSheet: String, Identifiable {
    case intro
    case about

    var id: String { rawValue }
}

private struct DuoTabBar: View {
    let selected: Service
    let canGoBack: Bool
    let canGoForward: Bool
    let onSelect: (Service) -> Void
    let onReload: () -> Void
    let onBack: () -> Void
    let onForward: () -> Void
    let onOpenInSafari: () -> Void
    let onResetLogins: () -> Void
    let onAbout: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            ForEach([Service.discord, .instagram]) { service in
                tabButton(for: service)
            }

            Menu {
                Button {
                    onReload()
                } label: {
                    Label("Reload", systemImage: "arrow.clockwise")
                }

                Button {
                    onBack()
                } label: {
                    Label("Back", systemImage: "chevron.left")
                }
                .disabled(!canGoBack)

                Button {
                    onForward()
                } label: {
                    Label("Forward", systemImage: "chevron.right")
                }
                .disabled(!canGoForward)

                Button {
                    onOpenInSafari()
                } label: {
                    Label("Open in Safari", systemImage: "safari")
                }

                Divider()

                Button(role: .destructive) {
                    onResetLogins()
                } label: {
                    Label("Reset both logins", systemImage: "arrow.counterclockwise")
                }

                Button {
                    onAbout()
                } label: {
                    Label("About & limits", systemImage: "info.circle")
                }
            } label: {
                VStack(spacing: 3) {
                    Image(systemName: "ellipsis.circle")
                        .font(.system(size: 18, weight: .semibold))
                    Text("More")
                        .font(.caption.weight(.semibold))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 7)
                .foregroundStyle(.secondary)
                .contentShape(Rectangle())
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.ultraThinMaterial, ignoresSafeAreaEdges: .bottom)
        .overlay(alignment: .top) {
            Divider()
        }
    }

    private func tabButton(for service: Service) -> some View {
        let isSelected = service == selected

        return Button {
            onSelect(service)
        } label: {
            VStack(spacing: 3) {
                Image(systemName: service.symbol)
                    .font(.system(size: 18, weight: .semibold))
                    .symbolRenderingMode(.hierarchical)
                Text(service.title)
                    .font(.caption.weight(.semibold))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7)
            .foregroundStyle(isSelected ? service.tint : Color.secondary)
            .background(
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .fill(isSelected ? service.tint.opacity(0.14) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(service.title)
        .accessibilityValue(isSelected ? "Selected" : "")
    }
}
