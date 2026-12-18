import Combine
import UIKit
import WebKit

final class WebPaneModel: NSObject, ObservableObject {
    let service: Service
    let webView: WKWebView

    @Published var title: String
    @Published var canGoBack = false
    @Published var canGoForward = false
    @Published var isLoading = false
    @Published var progress: Double = 0
    @Published var errorMessage: String?

    private var observations: [NSKeyValueObservation] = []
    private var refreshControl: UIRefreshControl?
    private var lastRequestedURL: URL?
    private var hasRequestedLoad = false

    init(service: Service) {
        self.service = service
        self.title = service.title

        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        configuration.allowsInlineMediaPlayback = true
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = true
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true

        self.webView = WKWebView(frame: .zero, configuration: configuration)
        super.init()

        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.allowsLinkPreview = true
        webView.scrollView.keyboardDismissMode = .interactive
        webView.backgroundColor = .systemBackground
        webView.isOpaque = true
        webView.customUserAgent = Self.mobileSafariUserAgent

        let refreshControl = UIRefreshControl()
        refreshControl.addTarget(self, action: #selector(handleRefresh), for: .valueChanged)
        webView.scrollView.refreshControl = refreshControl
        self.refreshControl = refreshControl

        observations = [
            webView.observe(\.title, options: [.new]) { [weak self] webView, _ in
                guard let self else { return }
                if let pageTitle = webView.title, !pageTitle.isEmpty {
                    self.title = pageTitle
                }
            },
            webView.observe(\.estimatedProgress, options: [.new]) { [weak self] webView, _ in
                self?.progress = webView.estimatedProgress
            },
            webView.observe(\.isLoading, options: [.new]) { [weak self] webView, _ in
                self?.isLoading = webView.isLoading
            },
            webView.observe(\.canGoBack, options: [.new]) { [weak self] webView, _ in
                self?.canGoBack = webView.canGoBack
            },
            webView.observe(\.canGoForward, options: [.new]) { [weak self] webView, _ in
                self?.canGoForward = webView.canGoForward
            }
        ]
    }

    func loadIfNeeded() {
        guard !hasRequestedLoad else { return }
        load()
    }

    func load() {
        load(service.startURL)
    }

    func retry() {
        errorMessage = nil
        load(lastRequestedURL ?? webView.url ?? service.startURL)
    }

    func reload() {
        errorMessage = nil
        if webView.url == nil {
            load()
        } else {
            webView.reload()
        }
    }

    func goBack() {
        guard webView.canGoBack else { return }
        webView.goBack()
    }

    func goForward() {
        guard webView.canGoForward else { return }
        webView.goForward()
    }

    func openInSafari() {
        let url = webView.url ?? lastRequestedURL ?? service.startURL
        UIApplication.shared.open(url)
    }

    func dismissKeyboard() {
        webView.endEditing(true)
    }

    func resetAfterClearing() {
        hasRequestedLoad = false
        lastRequestedURL = nil
        errorMessage = nil
        title = service.title
        load()
    }

    static func clearWebsiteData(completion: @escaping () -> Void) {
        WKWebsiteDataStore.default().removeData(
            ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(),
            modifiedSince: .distantPast
        ) {
            DispatchQueue.main.async(execute: completion)
        }
    }

    private func load(_ url: URL) {
        hasRequestedLoad = true
        lastRequestedURL = url
        errorMessage = nil
        webView.load(URLRequest(url: url))
    }

    @objc private func handleRefresh() {
        reload()
    }

    private func friendlyMessage(for error: Error) -> String {
        let nsError = error as NSError

        if nsError.domain == NSURLErrorDomain {
            switch nsError.code {
            case NSURLErrorNotConnectedToInternet:
                return "You’re offline. Check your connection and try again."
            case NSURLErrorTimedOut:
                return "The page took too long to load."
            case NSURLErrorCannotFindHost, NSURLErrorCannotConnectToHost:
                return "Couldn’t reach \(service.title)."
            case NSURLErrorSecureConnectionFailed:
                return "Couldn’t make a secure connection."
            default:
                break
            }
        }

        return error.localizedDescription
    }

    private func refreshNavigationState() {
        canGoBack = webView.canGoBack
        canGoForward = webView.canGoForward
        isLoading = webView.isLoading
        progress = webView.estimatedProgress
        if let pageTitle = webView.title, !pageTitle.isEmpty {
            title = pageTitle
        }
    }

    private var topViewController: UIViewController? {
        let scene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }

        let window = scene?.windows.first { $0.isKeyWindow } ?? scene?.windows.first
        var controller = window?.rootViewController

        while let presented = controller?.presentedViewController {
            controller = presented
        }

        return controller
    }

    private func presentAlert(
        title: String,
        message: String,
        completion: @escaping () -> Void
    ) {
        guard let presenter = topViewController else {
            completion()
            return
        }

        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in
            completion()
        })
        presenter.present(alert, animated: true)
    }

    private func presentConfirm(
        title: String,
        message: String,
        completion: @escaping (Bool) -> Void
    ) {
        guard let presenter = topViewController else {
            completion(false)
            return
        }

        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in
            completion(false)
        })
        alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in
            completion(true)
        })
        presenter.present(alert, animated: true)
    }

    private func presentPrompt(
        title: String,
        message: String,
        defaultText: String?,
        completion: @escaping (String?) -> Void
    ) {
        guard let presenter = topViewController else {
            completion(nil)
            return
        }

        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addTextField { textField in
            textField.text = defaultText
        }
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in
            completion(nil)
        })
        alert.addAction(UIAlertAction(title: "OK", style: .default) { [weak alert] _ in
            completion(alert?.textFields?.first?.text)
        })
        presenter.present(alert, animated: true)
    }

    private static var mobileSafariUserAgent: String {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        let osVersion = "\(version.majorVersion)_\(version.minorVersion)"
        let isPad = UIDevice.current.userInterfaceIdiom == .pad
        let device = isPad ? "iPad" : "iPhone"
        let osName = isPad ? "CPU OS" : "CPU iPhone OS"
        return "Mozilla/5.0 (\(device); \(osName) \(osVersion) like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/\(version.majorVersion).0 Mobile/15E148 Safari/604.1"
    }
}

extension WebPaneModel: WKNavigationDelegate {
    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        errorMessage = nil
        refreshNavigationState()
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        refreshNavigationState()
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        errorMessage = nil
        refreshControl?.endRefreshing()
        refreshNavigationState()
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        refreshControl?.endRefreshing()
        refreshNavigationState()

        let nsError = error as NSError
        guard nsError.code != NSURLErrorCancelled else { return }

        errorMessage = friendlyMessage(for: error)
    }

    func webView(
        _ webView: WKWebView,
        didFailProvisionalNavigation navigation: WKNavigation!,
        withError error: Error
    ) {
        refreshControl?.endRefreshing()
        refreshNavigationState()

        let nsError = error as NSError
        guard nsError.code != NSURLErrorCancelled else { return }

        errorMessage = friendlyMessage(for: error)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        let url = webView.url ?? lastRequestedURL ?? service.startURL
        load(url)
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        guard let url = navigationAction.request.url else {
            decisionHandler(.allow)
            return
        }

        let scheme = url.scheme?.lowercased() ?? ""
        let inPageSchemes: Set<String> = ["http", "https", "about", "data", "blob"]

        if inPageSchemes.contains(scheme) {
            if navigationAction.targetFrame?.isMainFrame != false {
                lastRequestedURL = url
            }
            decisionHandler(.allow)
            return
        }

        decisionHandler(.cancel)
        UIApplication.shared.open(url)
    }
}

extension WebPaneModel: WKUIDelegate {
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

    func webView(
        _ webView: WKWebView,
        requestMediaCapturePermissionFor origin: WKSecurityOrigin,
        initiatedByFrame frame: WKFrameInfo,
        type: WKMediaCaptureType,
        decisionHandler: @escaping (WKPermissionDecision) -> Void
    ) {
        decisionHandler(.prompt)
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptAlertPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping () -> Void
    ) {
        presentAlert(title: service.title, message: message, completion: completionHandler)
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptConfirmPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping (Bool) -> Void
    ) {
        presentConfirm(title: service.title, message: message, completion: completionHandler)
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptTextInputPanelWithPrompt prompt: String,
        defaultText: String?,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping (String?) -> Void
    ) {
        presentPrompt(
            title: service.title,
            message: prompt,
            defaultText: defaultText,
            completion: completionHandler
        )
    }
}
