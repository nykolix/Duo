import SwiftUI
import WebKit

struct DiscordLinkTarget: Identifiable {
    let url: URL

    var id: String {
        url.absoluteString
    }
}

/// Opens a link inside the app with a small native web view.
struct DiscordInAppBrowserView: View {
    let url: URL

    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var theme = DiscordThemeManager.shared
    @State private var pageTitle = ""
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var reloadID = UUID()

    private var displayHost: String {
        guard let host = url.host, !host.isEmpty else {
            return url.absoluteString
        }
        return host.lowercased().hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .top) {
                DiscordTheme.chat.ignoresSafeArea()

                DiscordBrowserWebView(
                    url: url,
                    reloadID: reloadID,
                    pageTitle: $pageTitle,
                    isLoading: $isLoading,
                    errorMessage: $errorMessage
                )

                if isLoading, errorMessage == nil {
                    ProgressView()
                        .progressViewStyle(.linear)
                        .tint(DiscordTheme.accent)
                }
            }
            .overlay {
                if let errorMessage {
                    VStack(spacing: 12) {
                        Image(systemName: "wifi.exclamationmark")
                            .font(.title2)
                            .foregroundStyle(DiscordTheme.danger)

                        Text(errorMessage)
                            .font(.subheadline)
                            .foregroundStyle(DiscordTheme.muted)
                            .multilineTextAlignment(.center)

                        Button("Try Again") {
                            self.errorMessage = nil
                            reloadID = UUID()
                        }
                        .buttonStyle(.bordered)
                        .tint(DiscordTheme.accent)
                    }
                    .padding(20)
                    .background(
                        DiscordTheme.surface,
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                    )
                    .padding(24)
                }
            }
            .navigationTitle(pageTitle.isEmpty ? displayHost : pageTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(DiscordTheme.sidebar, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(DiscordTheme.preferredColorScheme, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        dismiss()
                    }
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(DiscordTheme.accent)
                }
            }
        }
        .preferredColorScheme(DiscordTheme.preferredColorScheme)
    }
}

private struct DiscordBrowserWebView: UIViewRepresentable {
    let url: URL
    let reloadID: UUID
    @Binding var pageTitle: String
    @Binding var isLoading: Bool
    @Binding var errorMessage: String?

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = true

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        webView.allowsLinkPreview = true
        webView.scrollView.keyboardDismissMode = .interactive
        webView.backgroundColor = UIColor(DiscordTheme.chat)
        webView.isOpaque = false
        webView.load(URLRequest(url: url))
        context.coordinator.loadedURL = url
        context.coordinator.reloadID = reloadID
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.parent = self

        if context.coordinator.reloadID != reloadID {
            context.coordinator.reloadID = reloadID
            context.coordinator.loadedURL = url
            webView.load(URLRequest(url: url))
        } else if context.coordinator.loadedURL != url {
            context.coordinator.loadedURL = url
            webView.load(URLRequest(url: url))
        }
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        var parent: DiscordBrowserWebView
        var loadedURL: URL?
        var reloadID: UUID?

        init(_ parent: DiscordBrowserWebView) {
            self.parent = parent
            self.reloadID = parent.reloadID
        }

        func webView(
            _ webView: WKWebView,
            didStartProvisionalNavigation navigation: WKNavigation!
        ) {
            parent.isLoading = true
            parent.errorMessage = nil
        }

        func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
            parent.isLoading = true
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            parent.isLoading = false
            parent.errorMessage = nil
            if let title = webView.title, !title.isEmpty {
                parent.pageTitle = title
            }
        }

        func webView(
            _ webView: WKWebView,
            didFail navigation: WKNavigation!,
            withError error: Error
        ) {
            handleFailure(error)
        }

        func webView(
            _ webView: WKWebView,
            didFailProvisionalNavigation navigation: WKNavigation!,
            withError error: Error
        ) {
            handleFailure(error)
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            webView.reload()
        }

        private func handleFailure(_ error: Error) {
            let nsError = error as NSError
            guard nsError.code != NSURLErrorCancelled else { return }
            parent.isLoading = false
            parent.errorMessage = "Couldn’t open this page."
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
        ) {
            guard let destination = navigationAction.request.url else {
                decisionHandler(.allow)
                return
            }

            let scheme = destination.scheme?.lowercased() ?? ""
            let inPageSchemes: Set<String> = ["http", "https", "about", "data", "blob"]

            if inPageSchemes.contains(scheme) {
                decisionHandler(.allow)
            } else {
                decisionHandler(.cancel)
                UIApplication.shared.open(destination)
            }
        }

        func webView(
            _ webView: WKWebView,
            createWebViewWith configuration: WKWebViewConfiguration,
            for navigationAction: WKNavigationAction,
            windowFeatures: WKWindowFeatures
        ) -> WKWebView? {
            if navigationAction.targetFrame == nil {
                webView.load(navigationAction.request)
            }
            return nil
        }
    }
}
