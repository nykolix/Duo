import SwiftUI
import UIKit
import WebKit

/// Loads Discord's own login page inside Uno so a passkey (or password, QR,
/// or MFA) can be used on an iPhone. After sign-in, a hook reads the
/// Authorization and X-Super-Properties headers of the page's own
/// discord.com/api requests and hands the token to Uno together with the
/// client properties Discord used to create it.
final class DiscordWebLoginModel: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
    let webView: WKWebView

    @Published var isLoading = true
    @Published var progress: Double = 0
    @Published var errorMessage: String?

    var onToken: ((String, [String: Any]?) -> Void)?
    var onPasskey: (() -> Void)?

    private var observations: [NSKeyValueObservation] = []
    private var capturedToken: String?
    private var capturedSuper: [String: Any]?
    private var hasDelivered = false
    private var pendingDelivery = false
    private var isAttached = false

    override init() {
        let controller = WKUserContentController()
        controller.addUserScript(
            WKUserScript(
                source: Self.hookScript,
                injectionTime: .atDocumentStart,
                forMainFrameOnly: false
            )
        )

        let configuration = WKWebViewConfiguration()
        configuration.userContentController = controller
        configuration.websiteDataStore = .default()
        configuration.allowsInlineMediaPlayback = true
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true

        let webView = WKWebView(frame: .zero, configuration: configuration)
        self.webView = webView

        super.init()

        attach()
        webView.allowsBackForwardNavigationGestures = true
        webView.scrollView.keyboardDismissMode = .interactive

        observations = [
            webView.observe(\.isLoading, options: [.new]) { [weak self] webView, _ in
                self?.isLoading = webView.isLoading
            },
            webView.observe(\.estimatedProgress, options: [.new]) { [weak self] webView, _ in
                self?.progress = webView.estimatedProgress
            }
        ]

        load()
    }

    func load() {
        errorMessage = nil
        guard let url = URL(string: "https://discord.com/login") else { return }
        webView.load(URLRequest(url: url))
    }

    func reload() {
        errorMessage = nil
        if webView.url == nil {
            load()
        } else {
            webView.reload()
        }
    }

    func focusPasswordField() {
        let script = """
        (function() {
          var inputs = document.querySelectorAll('input');
          for (var i = 0; i < inputs.length; i++) {
            var input = inputs[i];
            if (input.type === 'password' || (input.name || '').toLowerCase().indexOf('password') !== -1) {
              input.scrollIntoView({ block: 'center' });
              input.focus();
              return true;
            }
          }
          return false;
        })();
        """
        webView.evaluateJavaScript(script)
    }

    func goBack() {
        guard webView.canGoBack else { return }
        webView.goBack()
    }

    /// Connects the model to the WebView while the login sheet is on screen.
    func attach() {
        guard !isAttached else { return }
        isAttached = true
        webView.configuration.userContentController.add(self, name: "unoAuth")
        webView.navigationDelegate = self
        webView.uiDelegate = self
    }

    /// Breaks the WebView -> content controller -> model retain cycle and stops
    /// the page when the login sheet goes away, so each visit's WebView and web
    /// process can be freed.
    func shutdown() {
        guard isAttached else { return }
        isAttached = false
        onToken = nil
        onPasskey = nil
        webView.stopLoading()
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        webView.configuration.userContentController
            .removeScriptMessageHandler(forName: "unoAuth")
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        errorMessage = nil
    }

    func webView(
        _ webView: WKWebView,
        didFail navigation: WKNavigation!,
        withError error: Error
    ) {
        guard (error as NSError).code != NSURLErrorCancelled else { return }
        errorMessage = error.localizedDescription
    }

    func webView(
        _ webView: WKWebView,
        didFailProvisionalNavigation navigation: WKNavigation!,
        withError error: Error
    ) {
        guard (error as NSError).code != NSURLErrorCancelled else { return }
        errorMessage = error.localizedDescription
    }

    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if navigationAction.targetFrame == nil, let url = navigationAction.request.url {
            webView.load(URLRequest(url: url))
        }
        return nil
    }

    func userContentController(
        _ userContentController: WKUserContentController,
        didReceive message: WKScriptMessage
    ) {
        guard message.name == "unoAuth",
              let body = message.body as? [String: Any],
              let kind = body["kind"] as? String,
              let value = body["value"] as? String else {
            return
        }

        switch kind {
        case "token":
            let token = DiscordConfig.normalizedToken(value)
            guard token.split(separator: ".").count == 3, token.count > 40 else { return }
            capturedToken = token
        case "super":
            guard let data = Self.decodeBase64(value),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                return
            }
            capturedSuper = json
        case "passkey":
            onPasskey?()
            return
        default:
            return
        }

        scheduleDelivery()
    }

    private func scheduleDelivery() {
        guard !hasDelivered, !pendingDelivery, capturedToken != nil else { return }
        pendingDelivery = true

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            guard let self else { return }
            self.pendingDelivery = false
            self.deliverIfReady()
        }
    }

    private func deliverIfReady() {
        guard !hasDelivered, let token = capturedToken else { return }
        hasDelivered = true
        onToken?(token, capturedSuper)
    }

    private static func decodeBase64(_ value: String) -> Data? {
        var text = value
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")

        while text.count % 4 != 0 {
            text += "="
        }
        return Data(base64Encoded: text)
    }

    /// Watches the page's own fetch and XMLHttpRequest calls for the
    /// Authorization and X-Super-Properties headers Discord puts on them.
    private static let hookScript = """
    (function() {
      if (window.__unoAuthHook) { return; }
      window.__unoAuthHook = true;

      function post(kind, value) {
        try {
          window.webkit.messageHandlers.unoAuth.postMessage({
            kind: kind,
            value: String(value)
          });
        } catch (e) {}
      }

      function capture(auth, superProperties) {
        try {
          if (auth) {
            var token = String(auth).replace(/^(Bearer|Bot)\\s+/i, '').trim();
            if (token.split('.').length === 3 && token.length > 40) {
              post('token', token);
            }
          }
          if (superProperties) {
            post('super', superProperties);
          }
        } catch (e) {}
      }

      function readHeader(headers, name) {
        if (!headers) { return null; }
        try {
          if (typeof Headers !== 'undefined' && headers instanceof Headers) {
            return headers.get(name);
          }
          if (Array.isArray(headers)) {
            for (var i = 0; i < headers.length; i++) {
              if (String(headers[i][0]).toLowerCase() === name.toLowerCase()) {
                return headers[i][1];
              }
            }
            return null;
          }
          var keys = Object.keys(headers);
          for (var j = 0; j < keys.length; j++) {
            if (keys[j].toLowerCase() === name.toLowerCase()) {
              return headers[keys[j]];
            }
          }
        } catch (e) {}
        return null;
      }

      function captureHeaders(headers) {
        if (!headers) { return; }
        var auth = readHeader(headers, 'Authorization');
        if (!auth) { auth = readHeader(headers, 'authorization'); }
        var superProperties = readHeader(headers, 'X-Super-Properties');
        if (!superProperties) { superProperties = readHeader(headers, 'x-super-properties'); }
        capture(auth, superProperties);
      }

      var origFetch = window.fetch;
      if (origFetch) {
        window.fetch = function(input, init) {
          try {
            var headers = (init && init.headers) || (input && input.headers);
            captureHeaders(headers);
            if (!headers && init && init.body) {
              captureHeaders(init.headers);
            }
          } catch (e) {}
          return origFetch.apply(this, arguments);
        };
      }

      var headersByXhr = new WeakMap();
      var origOpen = XMLHttpRequest.prototype.open;
      XMLHttpRequest.prototype.open = function() {
        try { headersByXhr.set(this, {}); } catch (e) {}
        return origOpen.apply(this, arguments);
      };

      var origSetHeader = XMLHttpRequest.prototype.setRequestHeader;
      XMLHttpRequest.prototype.setRequestHeader = function(name, value) {
        try {
          var map = headersByXhr.get(this) || {};
          map[name] = value;
          headersByXhr.set(this, map);
          captureHeaders(map);
        } catch (e) {}
        return origSetHeader.apply(this, arguments);
      };

      // Discord's own "sign in with a passkey" link runs WebAuthn in the
      // web view, which needs this app to be associated with discord.com.
      // Route the tap to Uno's native passkey sheet instead.
      document.addEventListener('click', function(event) {
        try {
          var el = event.target;
          while (el && el !== document.body) {
            var text = (el.innerText || el.textContent || '').replace(/\\s+/g, ' ').trim().toLowerCase();
            if (text.length > 0 && text.length < 80 && text.indexOf('passkey') !== -1) {
              event.preventDefault();
              event.stopImmediatePropagation();
              post('passkey', 'tap');
              return;
            }
            el = el.parentElement;
          }
        } catch (e) {}
      }, true);
    })();
    """
}

struct DiscordWebLoginSheet: View {
    @ObservedObject var session: DiscordSession

    @Environment(\.dismiss) private var dismiss
    @StateObject private var model = DiscordWebLoginModel()
    @State private var handledToken = false
    @State private var isConnecting = false
    @State private var connectError: String?
    @State private var isPasskeyRunning = false
    @State private var passkeyMessage: String?
    @State private var showQRLogin = false

    var body: some View {
        NavigationStack {
            ZStack(alignment: .top) {
                DiscordWebLoginContainer(webView: model.webView)
                    .ignoresSafeArea(edges: .bottom)

                if model.isLoading {
                    ProgressView(value: model.progress)
                        .progressViewStyle(.linear)
                        .tint(DiscordTheme.accent)
                }
            }
            .background(DiscordTheme.sidebar.ignoresSafeArea())
            .navigationTitle("Log in to Discord")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(DiscordTheme.sidebar, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(DiscordTheme.preferredColorScheme, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("QR Login") {
                        showQRLogin = true
                    }
                    .font(.system(size: 15, weight: .semibold))
                    .disabled(isPasskeyRunning || isConnecting)
                }
            }
            .overlay {
                if isConnecting {
                    VStack(spacing: 10) {
                        ProgressView()
                            .tint(DiscordTheme.accent)
                        Text("Signing you in…")
                            .font(.subheadline)
                            .foregroundStyle(DiscordTheme.muted)
                    }
                    .padding(22)
                    .background(
                        DiscordTheme.surface,
                        in: RoundedRectangle(cornerRadius: 18, style: .continuous)
                    )
                } else if isPasskeyRunning {
                    VStack(spacing: 10) {
                        ProgressView()
                            .tint(DiscordTheme.accent)
                        Text("Waiting for your passkey…")
                            .font(.subheadline)
                            .foregroundStyle(DiscordTheme.muted)
                    }
                    .padding(22)
                    .background(
                        DiscordTheme.surface,
                        in: RoundedRectangle(cornerRadius: 18, style: .continuous)
                    )
                } else if let message = passkeyMessage ?? connectError {
                    VStack(spacing: 12) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 28, weight: .semibold))
                            .foregroundStyle(DiscordTheme.danger)

                        Text(message)
                            .font(.footnote)
                            .foregroundStyle(DiscordTheme.muted)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)

                        Button(passkeyMessage == nil ? "Try Again" : "Use Password") {
                            if passkeyMessage != nil {
                                usePassword()
                            } else {
                                self.connectError = nil
                                passkeyMessage = nil
                                handledToken = false
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(DiscordTheme.accent)
                    }
                    .padding(20)
                    .frame(maxWidth: 280)
                    .background(
                        DiscordTheme.surface,
                        in: RoundedRectangle(cornerRadius: 18, style: .continuous)
                    )
                }
            }
            .onAppear {
                model.attach()
                model.onToken = { token, superProperties in
                    handleToken(token, superProperties)
                }
                model.onPasskey = {
                    signInWithPasskey()
                }
            }
            .onDisappear {
                model.shutdown()
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .preferredColorScheme(DiscordTheme.preferredColorScheme)
        .sheet(isPresented: $showQRLogin) {
            DiscordQRLoginSheet(session: session)
        }
    }

    private func usePassword() {
        passkeyMessage = nil
        connectError = nil
        handledToken = false
        model.focusPasswordField()
    }

    private func signInWithPasskey() {
        guard !isPasskeyRunning, !isConnecting, !handledToken else { return }

        isPasskeyRunning = true
        passkeyMessage = nil

        Task { @MainActor in
            defer { isPasskeyRunning = false }

            do {
                let token = try await DiscordPasskeyLogin.signIn()
                DiscordClientProperties.webLoginProperties = nil
                handleToken(token, nil)
            } catch {
                if let failure = error as? DiscordPasskeyError,
                   case .canceled = failure {
                    passkeyMessage = nil
                } else {
                    passkeyMessage = error.localizedDescription
                }
            }
        }
    }

    private func handleToken(_ token: String, _ superProperties: [String: Any]?) {
        guard !handledToken else { return }
        handledToken = true
        isConnecting = true
        connectError = nil

        if let superProperties {
            DiscordClientProperties.webLoginProperties = superProperties
            if let indicator = DiscordPlatformIndicator.matching(
                superProperties: superProperties
            ) {
                session.setPlatformIndicator(indicator)
            }
        }

        Task { @MainActor in
            let connected = await session.connect(token: token)
            isConnecting = false

            if connected {
                dismiss()
            } else {
                connectError = session.errorMessage ??
                    "Couldn’t load your Discord account. Check your connection."
                handledToken = false
            }
        }
    }
}

private struct DiscordWebLoginContainer: UIViewRepresentable {
    let webView: WKWebView

    func makeUIView(context: Context) -> UIView {
        let container = UIView()
        container.backgroundColor = UIColor(DiscordTheme.sidebar)

        webView.removeFromSuperview()
        webView.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(webView)

        NSLayoutConstraint.activate([
            webView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            webView.topAnchor.constraint(equalTo: container.topAnchor),
            webView.bottomAnchor.constraint(equalTo: container.bottomAnchor)
        ])

        return container
    }

    func updateUIView(_ uiView: UIView, context: Context) {}
}
