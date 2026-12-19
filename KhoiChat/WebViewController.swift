import UIKit
import WebKit

/// Weak proxy so WKUserContentController does not retain the view controller.
final class WeakScriptMessageHandler: NSObject, WKScriptMessageHandler {
    weak var delegate: WKScriptMessageHandler?
    init(delegate: WKScriptMessageHandler) { self.delegate = delegate }
    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage) {
        delegate?.userContentController(userContentController, didReceive: message)
    }
}

/// How the page identifies itself and lays out.
/// - mobile: normal phone browser, mobile layout.
/// - desktopMobileUI: desktop (Mac Safari) user agent so desktop-only
///   ChatGPT features unlock, but the viewport stays phone-width so the
///   layout remains the easy mobile one, close to the original iOS app.
/// - desktopFull: desktop user agent and desktop layout, zoomed out.
enum DisplayMode: String, CaseIterable {
    case mobile
    case desktopMobileUI
    case desktopFull

    var title: String {
        switch self {
        case .mobile: return "Mobile"
        case .desktopMobileUI: return "Giả PC, giao diện mobile"
        case .desktopFull: return "PC toàn cảnh"
        }
    }
}

final class WebViewController: UIViewController {
    static let homeURL = URL(string: "https://chatgpt.com/")!

    private(set) var webView: WKWebView!
    var onStats: ((Int, Int) -> Void)?
    var onTermination: ((Int) -> Void)?
    var onPageChange: ((String) -> Void)?
    private let progressBar = UIView()
    private let toastLabel = UILabel()
    private var errorView: UIView?
    private var progressObservation: NSKeyValueObservation?
    private var lastDownloadURL: URL?
    private var recoverScrollAfterCrash = false

    private let defaults = UserDefaults.standard
    private enum Keys {
        static let lastURL = "khoichat.lastURL"
        static let draftText = "khoichat.draftText"
        static let draftURL = "khoichat.draftURL"
        static let scrollY = "khoichat.scrollY"
        static let scrollURL = "khoichat.scrollURL"
        static let terminationCount = "khoichat.terminationCount"
        static let lightMode = "khoichat.lightMode"
        static let fontScale = "khoichat.fontScale"
    }

    var lightModeEnabled: Bool {
        get { defaults.object(forKey: Keys.lightMode) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Keys.lightMode); applyLightSettings() }
    }
    var fontScale: Double {
        get {
            let value = defaults.double(forKey: Keys.fontScale)
            return value == 0 ? 1.0 : value
        }
        set { defaults.set(newValue, forKey: Keys.fontScale); applyLightSettings() }
    }
    /// Recent turns kept rendered in light mode. Default 12: the owner's
    /// iPhone 11 Pro Max has 4 GB RAM and its Jetsam log (2026-12-18)
    /// showed only ~35 MB free under memory pressure.
    var visibleTurns: Int {
        get {
            let value = defaults.integer(forKey: "khoichat.visibleTurns")
            return value == 0 ? 12 : value
        }
        set {
            defaults.set(newValue, forKey: "khoichat.visibleTurns")
            applyLightSettings()
        }
    }
    var displayMode: DisplayMode {
        get {
            let raw = defaults.string(forKey: "khoichat.displayMode") ?? ""
            return DisplayMode(rawValue: raw) ?? .desktopMobileUI
        }
        set {
            defaults.set(newValue.rawValue, forKey: "khoichat.displayMode")
            applyDisplayMode(reload: true)
        }
    }

    private static let desktopUserAgent =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) "
        + "AppleWebKit/605.1.15 (KHTML, like Gecko) "
        + "Version/18.7 Safari/605.1.15"

    func applyDisplayMode(reload: Bool) {
        guard isViewLoaded, webView != nil else { return }
        switch displayMode {
        case .mobile:
            webView.customUserAgent = nil
            webView.configuration.defaultWebpagePreferences
                .preferredContentMode = .mobile
            webView.pageZoom = 1.0
        case .desktopMobileUI:
            webView.customUserAgent = Self.desktopUserAgent
            webView.configuration.defaultWebpagePreferences
                .preferredContentMode = .mobile
            webView.pageZoom = 1.0
        case .desktopFull:
            webView.customUserAgent = Self.desktopUserAgent
            webView.configuration.defaultWebpagePreferences
                .preferredContentMode = .desktop
            webView.pageZoom = 0.6
        }
        DiagnosticsLog.shared.log(
            "display_mode", displayMode.rawValue)
        if reload, webView.url != nil {
            webView.reload()
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        setUpWebView()
        setUpProgressBar()
        setUpToast()
        applyKeepAwake(defaults.bool(forKey: "khoichat.keepAwake"))
        applyDisplayMode(reload: false)
        DiagnosticsLog.shared.log(
            "app_launch",
            "version=\(Bundle.main.appVersion) ios=\(UIDevice.current.systemVersion) light=\(lightModeEnabled)")
        loadInitialPage()
    }

    override func didReceiveMemoryWarning() {
        super.didReceiveMemoryWarning()
        DiagnosticsLog.shared.log("memory_warning")
        // Shed caches before iOS kills the WebContent process; keep cookies
        // and local storage so the ChatGPT session survives.
        let types: Set<String> = [WKWebsiteDataTypeMemoryCache,
                                  WKWebsiteDataTypeDiskCache]
        WKWebsiteDataStore.default().removeData(
            ofTypes: types, modifiedSince: .distantPast) { }
    }

    // MARK: - Setup

    private func setUpWebView() {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default() // persistent login
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = []
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = true
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        configuration.defaultWebpagePreferences.preferredContentMode = .mobile
        configuration.upgradeKnownHostsToHTTPS = true

        let contentController = WKUserContentController()
        contentController.add(WeakScriptMessageHandler(delegate: self),
                              name: "khoiChat")
        if let scriptURL = Bundle.main.url(forResource: "LightMode",
                                           withExtension: "js"),
           let source = try? String(contentsOf: scriptURL, encoding: .utf8) {
            contentController.addUserScript(WKUserScript(
                source: source, injectionTime: .atDocumentEnd,
                forMainFrameOnly: true))
        }
        configuration.userContentController = contentController

        webView = WKWebView(frame: view.bounds, configuration: configuration)
        webView.translatesAutoresizingMaskIntoConstraints = false
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.scrollView.keyboardDismissMode = .interactive
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.isOpaque = false
        webView.backgroundColor = .systemBackground
        webView.scrollView.backgroundColor = .systemBackground
        if #available(iOS 16.0, *) {
            webView.isFindInteractionEnabled = true
        }
        if #available(iOS 16.4, *) {
            webView.isInspectable = true // prototype debugging via Safari
        }

        let refresh = UIRefreshControl()
        refresh.addTarget(self, action: #selector(pullToRefresh),
                          for: .valueChanged)
        webView.scrollView.refreshControl = refresh

        view.addSubview(webView)
        NSLayoutConstraint.activate([
            webView.topAnchor.constraint(equalTo: view.topAnchor),
            webView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            webView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])

        progressObservation = webView.observe(\.estimatedProgress,
                                              options: [.new]) { [weak self] webView, _ in
            DispatchQueue.main.async {
                self?.updateProgress(Float(webView.estimatedProgress))
            }
        }
    }

    private func setUpProgressBar() {
        progressBar.backgroundColor = UIColor.systemTeal
        progressBar.translatesAutoresizingMaskIntoConstraints = false
        progressBar.alpha = 0
        view.addSubview(progressBar)
        NSLayoutConstraint.activate([
            progressBar.topAnchor.constraint(
                equalTo: view.safeAreaLayoutGuide.topAnchor),
            progressBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            progressBar.heightAnchor.constraint(equalToConstant: 2.5),
            progressBar.widthAnchor.constraint(equalToConstant: 0)
        ])
    }

    private func setUpToast() {
        toastLabel.font = .preferredFont(forTextStyle: .subheadline)
        toastLabel.textColor = .label
        toastLabel.backgroundColor = UIColor.secondarySystemBackground
            .withAlphaComponent(0.95)
        toastLabel.textAlignment = .center
        toastLabel.layer.cornerRadius = 14
        toastLabel.layer.masksToBounds = true
        toastLabel.alpha = 0
        toastLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(toastLabel)
        NSLayoutConstraint.activate([
            toastLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            toastLabel.bottomAnchor.constraint(
                equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -96),
            toastLabel.widthAnchor.constraint(
                lessThanOrEqualTo: view.widthAnchor, multiplier: 0.86),
            toastLabel.heightAnchor.constraint(greaterThanOrEqualToConstant: 36)
        ])
    }

    private func updateProgress(_ value: Float) {
        guard let width = progressBar.constraints.first(where: {
            $0.firstAttribute == .width
        }) else { return }
        width.constant = view.bounds.width * CGFloat(min(max(value, 0), 1))
        UIView.animate(withDuration: 0.2) {
            self.progressBar.alpha = (value > 0 && value < 1) ? 1 : 0
            self.view.layoutIfNeeded()
        }
    }

    func showToast(_ text: String) {
        toastLabel.text = "  \(text)  "
        UIView.animate(withDuration: 0.25) { self.toastLabel.alpha = 1 }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.4) { [weak self] in
            UIView.animate(withDuration: 0.3) { self?.toastLabel.alpha = 0 }
        }
    }

    // MARK: - Loading

    private func loadInitialPage() {
        if let saved = defaults.string(forKey: Keys.lastURL),
           let url = URL(string: saved),
           Self.isChatGPTURL(url) {
            webView.load(URLRequest(url: url))
        } else {
            webView.load(URLRequest(url: Self.homeURL))
        }
    }

    @objc private func pullToRefresh() {
        webView.reload()
    }

    func loadHome() { webView.load(URLRequest(url: Self.homeURL)) }

    func applyKeepAwake(_ enabled: Bool) {
        UIApplication.shared.isIdleTimerDisabled = enabled
    }

    func findInPage() {
        if #available(iOS 16.0, *) {
            webView.findInteraction?.presentFindNavigator(showingReplace: false)
        }
    }

    func shareCurrentPage() {
        guard let url = webView.url else { return }
        let share = UIActivityViewController(activityItems: [url],
                                             applicationActivities: nil)
        share.popoverPresentationController?.sourceView = view
        present(share, animated: true)
    }

    func copyCurrentLink() {
        guard let url = webView.url else { return }
        UIPasteboard.general.string = url.absoluteString
        showToast("Đã sao chép liên kết")
    }
    func reload() { webView.reload() }
    func openInSafari() {
        guard let url = webView.url else { return }
        UIApplication.shared.open(url)
    }

    func clearCacheKeepingLogin() {
        let types: Set<String> = [WKWebsiteDataTypeDiskCache,
                                  WKWebsiteDataTypeMemoryCache,
                                  WKWebsiteDataTypeOfflineWebApplicationCache]
        WKWebsiteDataStore.default().removeData(
            ofTypes: types, modifiedSince: .distantPast) { [weak self] in
            self?.showToast("Đã xóa cache, vẫn giữ đăng nhập")
            self?.webView.reload()
        }
    }

    func clearAllWebsiteData() {
        let types = WKWebsiteDataStore.allWebsiteDataTypes()
        WKWebsiteDataStore.default().removeData(
            ofTypes: types, modifiedSince: .distantPast) { [weak self] in
            self?.defaults.removeObject(forKey: Keys.lastURL)
            self?.defaults.removeObject(forKey: Keys.draftText)
            self?.loadHome()
        }
    }

    private func applyLightSettings() {
        guard isViewLoaded, webView != nil else { return }
        let js = "window.__khoiChatSetLight && " +
            "window.__khoiChatSetLight(\(lightModeEnabled), \(visibleTurns), \(fontScale));"
        webView.evaluateJavaScript(js, completionHandler: nil)
    }

    private func restoreDraftIfNeeded() {
        guard let draft = defaults.string(forKey: Keys.draftText),
              !draft.isEmpty,
              let draftURL = defaults.string(forKey: Keys.draftURL),
              let current = webView.url?.absoluteString,
              Self.sameConversation(draftURL, current),
              let encoded = try? JSONSerialization.data(
                withJSONObject: [draft]),
              let json = String(data: encoded, encoding: .utf8) else { return }
        // json is ["text"]; pass element 0 to the restore function.
        let js = "window.__khoiChatRestoreDraft && " +
            "window.__khoiChatRestoreDraft(\(json)[0]);"
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
            self?.webView.evaluateJavaScript(js) { result, _ in
                if let restored = result as? Bool, restored {
                    self?.showToast("Đã khôi phục bản nháp")
                }
            }
        }
    }

    private func restoreScrollIfNeeded() {
        guard recoverScrollAfterCrash,
              let savedURL = defaults.string(forKey: Keys.scrollURL),
              let current = webView.url?.absoluteString,
              Self.sameConversation(savedURL, current) else { return }
        recoverScrollAfterCrash = false
        let y = defaults.double(forKey: Keys.scrollY)
        if y > 0 {
            // ChatGPT scrolls an inner container; the light-mode script
            // knows which element that is.
            let js = "window.__khoiChatRestoreScroll && " +
                "window.__khoiChatRestoreScroll(\(y));"
            webView.evaluateJavaScript(js, completionHandler: nil)
        }
    }

    static func isChatGPTURL(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        return host == "chatgpt.com" || host.hasSuffix(".chatgpt.com")
    }

    static func sameConversation(_ a: String, _ b: String) -> Bool {
        guard let ua = URL(string: a), let ub = URL(string: b) else {
            return a == b
        }
        return ua.host == ub.host && ua.path == ub.path
    }

    private func isAllowedInApp(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        let allowedSuffixes = [
            "chatgpt.com", "openai.com", "oaistatic.com",
            "oaiusercontent.com", "accounts.google.com",
            "appleid.apple.com", "login.microsoftonline.com",
            "login.live.com", "challenges.cloudflare.com",
            "hcaptcha.com", "recaptcha.net"
        ]
        if allowedSuffixes.contains(where: {
            host == $0 || host.hasSuffix("." + $0)
        }) { return true }
        if host == "www.google.com" && url.path.hasPrefix("/recaptcha") {
            return true
        }
        return false
    }

    // MARK: - Error overlay

    private func showError(_ message: String) {
        hideError()
        let container = UIView()
        container.backgroundColor = .systemBackground
        container.translatesAutoresizingMaskIntoConstraints = false

        let label = UILabel()
        label.text = message
        label.font = .preferredFont(forTextStyle: .body)
        label.textColor = .secondaryLabel
        label.numberOfLines = 0
        label.textAlignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false

        var config = UIButton.Configuration.filled()
        config.title = "Thử lại"
        config.cornerStyle = .capsule
        let button = UIButton(configuration: config)
        button.translatesAutoresizingMaskIntoConstraints = false
        button.addTarget(self, action: #selector(retryAfterError),
                         for: .touchUpInside)

        container.addSubview(label)
        container.addSubview(button)
        view.addSubview(container)
        NSLayoutConstraint.activate([
            container.topAnchor.constraint(equalTo: view.topAnchor),
            container.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            container.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            container.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            label.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            label.centerYAnchor.constraint(equalTo: container.centerYAnchor,
                                           constant: -40),
            label.leadingAnchor.constraint(
                equalTo: container.leadingAnchor, constant: 32),
            label.trailingAnchor.constraint(
                equalTo: container.trailingAnchor, constant: -32),
            button.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            button.topAnchor.constraint(equalTo: label.bottomAnchor,
                                        constant: 20)
        ])
        errorView = container
    }

    private func hideError() {
        errorView?.removeFromSuperview()
        errorView = nil
    }

    @objc private func retryAfterError() {
        hideError()
        loadInitialPage()
    }
}

// MARK: - WKNavigationDelegate

extension WebViewController: WKNavigationDelegate {
    func webView(_ webView: WKWebView,
                 decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = navigationAction.request.url else {
            decisionHandler(.allow); return
        }
        if navigationAction.shouldPerformDownload {
            decisionHandler(.download); return
        }
        let scheme = url.scheme?.lowercased() ?? ""
        if ["tel", "mailto", "sms", "facetime"].contains(scheme) {
            UIApplication.shared.open(url)
            decisionHandler(.cancel); return
        }
        guard scheme == "http" || scheme == "https" else {
            decisionHandler(.allow); return // blob:, data:, about:
        }
        let isMainFrame = navigationAction.targetFrame?.isMainFrame ?? true
        if isMainFrame,
           navigationAction.navigationType == .linkActivated,
           !isAllowedInApp(url) {
            UIApplication.shared.open(url) // external links go to Safari
            decisionHandler(.cancel); return
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView,
                 decidePolicyFor navigationResponse: WKNavigationResponse,
                 decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        decisionHandler(navigationResponse.canShowMIMEType ? .allow : .download)
    }

    func webView(_ webView: WKWebView,
                 navigationAction: WKNavigationAction,
                 didBecome download: WKDownload) {
        download.delegate = self
    }

    func webView(_ webView: WKWebView,
                 navigationResponse: WKNavigationResponse,
                 didBecome download: WKDownload) {
        download.delegate = self
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        hideError()
        if let url = webView.url, Self.isChatGPTURL(url) {
            defaults.set(url.absoluteString, forKey: Keys.lastURL)
            onPageChange?((url.host ?? "") + url.path)
            DiagnosticsLog.shared.log(
                "nav_commit", (url.host ?? "") + url.path)
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        webView.scrollView.refreshControl?.endRefreshing()
        if let url = webView.url, Self.isChatGPTURL(url) {
            defaults.set(url.absoluteString, forKey: Keys.lastURL)
            onPageChange?((url.host ?? "") + url.path)
        }
        DiagnosticsLog.shared.log(
            "nav_finish", (webView.url?.host ?? "") + (webView.url?.path ?? ""))
        applyLightSettings()
        restoreDraftIfNeeded()
        restoreScrollIfNeeded()
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!,
                 withError error: Error) {
        webView.scrollView.refreshControl?.endRefreshing()
        let nsError = error as NSError
        DiagnosticsLog.shared.log(
            "nav_fail", "domain=\(nsError.domain) code=\(nsError.code)")
    }

    func webView(_ webView: WKWebView,
                 didFailProvisionalNavigation navigation: WKNavigation!,
                 withError error: Error) {
        webView.scrollView.refreshControl?.endRefreshing()
        let nsError = error as NSError
        // Ignore cancellations caused by redirects / policy decisions.
        if nsError.domain == NSURLErrorDomain,
           nsError.code == NSURLErrorCancelled { return }
        DiagnosticsLog.shared.log(
            "nav_fail_provisional",
            "domain=\(nsError.domain) code=\(nsError.code)")
        showError("Không tải được ChatGPT.\nKiểm tra mạng rồi thử lại anh nhé.")
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        // iOS killed the WebContent process (usually memory pressure on a
        // very long thread). Reload the same conversation and restore the
        // draft/scroll saved by the light-mode script.
        recoverScrollAfterCrash = true
        let count = defaults.integer(forKey: Keys.terminationCount) + 1
        defaults.set(count, forKey: Keys.terminationCount)
        onTermination?(count)
        DiagnosticsLog.shared.log(
            "webcontent_terminated", "count=\(count)")
        showToast("Trang bị iOS đóng vì nặng, đang khôi phục…")
        if let saved = defaults.string(forKey: Keys.lastURL),
           let url = URL(string: saved) {
            webView.load(URLRequest(url: url))
        } else {
            loadHome()
        }
    }
}

// MARK: - WKUIDelegate

extension WebViewController: WKUIDelegate {
    func webView(_ webView: WKWebView,
                 createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction,
                 windowFeatures: WKWindowFeatures) -> WKWebView? {
        // target=_blank: keep auth/ChatGPT in-app, send the rest to Safari.
        if let url = navigationAction.request.url {
            if isAllowedInApp(url) {
                webView.load(navigationAction.request)
            } else {
                UIApplication.shared.open(url)
            }
        }
        return nil
    }

    func webView(_ webView: WKWebView,
                 runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping () -> Void) {
        let alert = UIAlertController(title: nil, message: message,
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in
            completionHandler()
        })
        present(alert, animated: true)
    }

    func webView(_ webView: WKWebView,
                 runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping (Bool) -> Void) {
        let alert = UIAlertController(title: nil, message: message,
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Hủy", style: .cancel) { _ in
            completionHandler(false)
        })
        alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in
            completionHandler(true)
        })
        present(alert, animated: true)
    }

    func webView(_ webView: WKWebView,
                 runJavaScriptTextInputPanelWithPrompt prompt: String,
                 defaultText: String?,
                 initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping (String?) -> Void) {
        let alert = UIAlertController(title: nil, message: prompt,
                                      preferredStyle: .alert)
        alert.addTextField { $0.text = defaultText }
        alert.addAction(UIAlertAction(title: "Hủy", style: .cancel) { _ in
            completionHandler(nil)
        })
        alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in
            completionHandler(alert.textFields?.first?.text)
        })
        present(alert, animated: true)
    }

    @available(iOS 15.0, *)
    func webView(_ webView: WKWebView,
                 requestMediaCapturePermissionFor origin: WKSecurityOrigin,
                 initiatedByFrame frame: WKFrameInfo,
                 type: WKMediaCaptureType,
                 decisionHandler: @escaping (WKPermissionDecision) -> Void) {
        // The system still shows its own camera/microphone permission prompt
        // for the app; granting here only lets the page ask.
        decisionHandler(.grant)
    }
}

// MARK: - WKDownloadDelegate

extension WebViewController: WKDownloadDelegate {
    func download(_ download: WKDownload,
                  decideDestinationUsing response: URLResponse,
                  suggestedFilename: String,
                  completionHandler: @escaping (URL?) -> Void) {
        let documents = FileManager.default.urls(
            for: .documentDirectory, in: .userDomainMask).first!
        let folder = documents.appendingPathComponent("Downloads",
                                                      isDirectory: true)
        try? FileManager.default.createDirectory(
            at: folder, withIntermediateDirectories: true)
        var destination = folder.appendingPathComponent(suggestedFilename)
        var counter = 1
        while FileManager.default.fileExists(atPath: destination.path) {
            let ext = destination.pathExtension
            let base = destination.deletingPathExtension().lastPathComponent
            let name = ext.isEmpty ? "\(base)-\(counter)"
                                   : "\(base)-\(counter).\(ext)"
            destination = folder.appendingPathComponent(name)
            counter += 1
        }
        lastDownloadURL = destination
        completionHandler(destination)
    }

    func downloadDidFinish(_ download: WKDownload) {
        showToast("Đã tải file xong")
        guard let url = lastDownloadURL else { return }
        let share = UIActivityViewController(activityItems: [url],
                                             applicationActivities: nil)
        share.popoverPresentationController?.sourceView = view
        present(share, animated: true)
    }

    func download(_ download: WKDownload, didFailWithError error: Error,
                  resumeData: Data?) {
        showToast("Tải file thất bại")
    }
}

// MARK: - Script messages (draft / scroll / stats)

extension WebViewController: WKScriptMessageHandler {
    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage) {
        guard message.name == "khoiChat",
              let body = message.body as? [String: Any],
              let type = body["type"] as? String else { return }
        switch type {
        case "draft":
            if let text = body["text"] as? String {
                defaults.set(text, forKey: Keys.draftText)
            }
            if let url = body["url"] as? String {
                defaults.set(url, forKey: Keys.draftURL)
            }
        case "scroll":
            if let y = body["y"] as? Double {
                defaults.set(y, forKey: Keys.scrollY)
            }
            if let url = body["url"] as? String {
                defaults.set(url, forKey: Keys.scrollURL)
            }
        case "stats":
            let turns = body["turns"] as? Int ?? 0
            let hidden = body["hidden"] as? Int ?? 0
            onStats?(turns, hidden)
            DiagnosticsLog.shared.log(
                "page_stats", "turns=\(turns) hidden=\(hidden)")
        case "jserror":
            let message = body["message"] as? String ?? ""
            let source = body["source"] as? String ?? ""
            DiagnosticsLog.shared.log(
                "js_error", "\(source) \(message)")
        default:
            break
        }
    }
}
