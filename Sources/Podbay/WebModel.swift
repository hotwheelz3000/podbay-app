import SwiftUI
import UIKit
import WebKit

struct ExternalLink: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
}

/// Owns the web view that shows podbay.fm and everything the native UI needs from it.
@MainActor
final class WebModel: NSObject, ObservableObject {
    static let home = URL(string: "https://podbay.fm/") ?? URL(fileURLWithPath: "/")

    @Published private(set) var canGoBack = false
    @Published private(set) var canGoForward = false
    @Published private(set) var currentPath = "/"
    @Published private(set) var siteTabs: [NavTab] = []
    @Published private(set) var pageColor: UIColor?
    @Published private(set) var hasLoaded = false
    @Published var loadError: String?
    @Published var externalLink: ExternalLink?

    let webView: WKWebView
    private var observations: [NSKeyValueObservation] = []
    private var isPlaying = false
    private var awaitingResumeCheck = false
    private var wentToBackground = false
    private static let lastBuildKey = "lastBuild"

    var tabs: [NavTab] { siteTabs.isEmpty ? NavTab.fallback : siteTabs }
    /// The bar holds at most 5 buttons: up to 3 tabs plus Back and Forward.
    var visibleTabs: [NavTab] { tabs.count <= 3 ? tabs : Array(tabs.prefix(2)) }
    var moreTabs: [NavTab] { tabs.count <= 3 ? [] : Array(tabs.dropFirst(2)) }

    var isDarkPage: Bool? {
        guard let color = pageColor else { return nil }
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        color.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        return (0.299 * red + 0.587 * green + 0.114 * blue) < 0.5
    }

    override init() {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.allowsPictureInPictureMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.applicationNameForUserAgent = "Version/18.0 Mobile/15E148 Safari/604.1"
        config.websiteDataStore = .default()

        let content = WKUserContentController()
        content.addUserScript(WKUserScript(source: InjectedScripts.appFeel, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        content.addUserScript(WKUserScript(source: InjectedScripts.keepPosition, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        content.addUserScript(WKUserScript(source: InjectedScripts.navBridge, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        config.userContentController = content

        webView = WKWebView(frame: .zero, configuration: config)
        super.init()

        content.add(ScriptHandler(model: self), name: "podbay")

        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.allowsLinkPreview = false
        webView.isInspectable = true
        webView.isOpaque = false
        webView.backgroundColor = .systemBackground
        let scroll = webView.scrollView
        scroll.bounces = false
        scroll.alwaysBounceVertical = false
        scroll.alwaysBounceHorizontal = false
        scroll.refreshControl = nil
        scroll.minimumZoomScale = 1
        scroll.maximumZoomScale = 1
        scroll.contentInsetAdjustmentBehavior = .never

        observations = [
            webView.observe(\.canGoBack, options: [.new]) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.syncState() }
            },
            webView.observe(\.canGoForward, options: [.new]) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.syncState() }
            },
            webView.observe(\.url, options: [.new]) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.syncState() }
            },
        ]

        loadFresh(startURL())
    }

    // MARK: - Actions

    func open(_ tab: NavTab) {
        if isSelected(tab) {
            webView.evaluateJavaScript(InjectedScripts.scrollToTop, completionHandler: nil)
            return
        }
        if tab.focusesSearch {
            webView.evaluateJavaScript(InjectedScripts.focusSearch(fallbackPath: tab.path), completionHandler: nil)
            return
        }
        // Not a page load: that would stop and restart the episode that's playing.
        webView.evaluateJavaScript(InjectedScripts.navigate(to: tab.path), completionHandler: nil)
    }

    func isSelected(_ tab: NavTab) -> Bool {
        let path = tab.basePath
        if path == "/" { return currentPath == "/" }
        return currentPath == path || currentPath.hasPrefix(path + "/")
    }

    func goBack() { webView.goBack() }
    func goForward() { webView.goForward() }

    func retry() {
        loadError = nil
        if webView.url != nil {
            webView.reload()
        } else {
            loadFresh(startURL())
        }
    }

    func finishLaunchIfNeeded() { hasLoaded = true }

    /// Leaving the app: remember it, so coming back can refresh the page.
    func didEnterBackground() { wentToBackground = true }

    /// Coming back: ask the page right now whether an episode is playing. If not, show
    /// the launch screen and load Home fresh; if so, leave it alone. If the page doesn't
    /// answer quickly (iPhone may have closed it in the background), refresh anyway.
    func didBecomeActive() {
        guard wentToBackground else { return }
        wentToBackground = false
        awaitingResumeCheck = true
        webView.evaluateJavaScript(InjectedScripts.checkPlaying, completionHandler: nil)
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            guard let self, self.awaitingResumeCheck else { return }
            self.awaitingResumeCheck = false
            self.refreshToHome()
        }
    }

    private func refreshToHome() {
        loadError = nil
        hasLoaded = false
        loadFresh(startURL())
        Task { [weak self] in
            // Never leave the launch screen up if Home is slow.
            try? await Task.sleep(for: .seconds(4))
            self?.finishLaunchIfNeeded()
        }
    }

    /// Loads a page from the network rather than the cache. After an app update, also
    /// clears the site's cached files (not your sign-in or settings) so it starts clean.
    private func loadFresh(_ url: URL) {
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
        let version = (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "") + "-" + build
        guard UserDefaults.standard.string(forKey: Self.lastBuildKey) != version else {
            webView.load(request)
            return
        }
        UserDefaults.standard.set(version, forKey: Self.lastBuildKey)
        let types: Set<String> = [
            WKWebsiteDataTypeDiskCache,
            WKWebsiteDataTypeMemoryCache,
            WKWebsiteDataTypeFetchCache,
            WKWebsiteDataTypeOfflineWebApplicationCache,
            WKWebsiteDataTypeServiceWorkerRegistrations,
        ]
        webView.configuration.websiteDataStore.removeData(ofTypes: types, modifiedSince: .distantPast) { [weak self] in
            MainActor.assumeIsolated { _ = self?.webView.load(request) }
        }
    }

    // MARK: - State

    /// Every launch (and every return to the app) starts on Podbay's Home page.
    private func startURL() -> URL { Self.home }

    private func syncState() {
        canGoBack = webView.canGoBack
        canGoForward = webView.canGoForward
        if let url = webView.url, Self.isPodbay(url) {
            currentPath = url.path.isEmpty ? "/" : url.path
        }
    }

    fileprivate func handle(_ body: Any) {
        guard let message = body as? [String: Any], let type = message["type"] as? String else { return }
        switch type {
        case "nav":
            let links = (message["links"] as? [[String: Any]]) ?? []
            let tabs = links.compactMap { link -> NavTab? in
                guard let title = link["title"] as? String, let path = link["path"] as? String else { return nil }
                return NavTab(title: title, path: path)
            }
            if !tabs.isEmpty, tabs != siteTabs { siteTabs = tabs }
        case "resume-check":
            guard awaitingResumeCheck else { return }
            awaitingResumeCheck = false
            isPlaying = (message["value"] as? Bool) ?? false
            if !isPlaying { refreshToHome() }
        case "playing":
            isPlaying = (message["value"] as? Bool) ?? false
        case "color":
            if let value = message["value"] as? String, let color = Self.parseCSSColor(value), color != pageColor {
                pageColor = color
                webView.backgroundColor = color
                webView.underPageBackgroundColor = color
            }
        default:
            break
        }
    }

    static func isPodbay(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        return host == "podbay.fm" || host.hasSuffix(".podbay.fm")
    }

    /// Reads "rgb(r, g, b)" / "rgba(r, g, b, a)"; ignores fully transparent colors.
    static func parseCSSColor(_ css: String) -> UIColor? {
        let numbers = css
            .components(separatedBy: CharacterSet(charactersIn: "0123456789.").inverted)
            .compactMap { Double($0) }
        guard numbers.count >= 3 else { return nil }
        if numbers.count >= 4, numbers[3] == 0 { return nil }
        return UIColor(red: numbers[0] / 255, green: numbers[1] / 255, blue: numbers[2] / 255, alpha: 1)
    }

    fileprivate static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        var top = scenes.flatMap(\.windows).first(where: \.isKeyWindow)?.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        return top
    }
}

// MARK: - Navigation

extension WebModel: WKNavigationDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let url = navigationAction.request.url else { return .cancel }
        let scheme = url.scheme?.lowercased() ?? ""
        if ["about", "blob", "data", "javascript"].contains(scheme) { return .allow }
        if scheme != "http" && scheme != "https" {
            // podcasts:, mailto:, itms-apps: and the like go to the app that handles them.
            _ = await UIApplication.shared.open(url, options: [:])
            return .cancel
        }
        // New-window links are handled in createWebViewWith below.
        guard let frame = navigationAction.targetFrame else { return .allow }
        if Self.isPodbay(url) || !frame.isMainFrame { return .allow }
        if navigationAction.navigationType == .linkActivated {
            externalLink = ExternalLink(url: url)
            return .cancel
        }
        return .allow
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        // A new page has no player running yet; the page says when one starts.
        isPlaying = false
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        hasLoaded = true
        loadError = nil
        webView.scrollView.pinchGestureRecognizer?.isEnabled = false
        syncState()
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        showError(error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        showError(error)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        webView.reload()
    }

    private func showError(_ error: Error) {
        let nsError = error as NSError
        // Cancelled loads (a new tap before the last page finished) aren't errors.
        if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled { return }
        if nsError.domain == "WebKitErrorDomain" && nsError.code == 102 { return }
        hasLoaded = true
        loadError = nsError.localizedDescription
    }
}

// MARK: - New windows and dialogs

extension WebModel: WKUIDelegate {
    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if let url = navigationAction.request.url {
            if Self.isPodbay(url) {
                webView.load(navigationAction.request)
            } else if url.scheme == "http" || url.scheme == "https" {
                externalLink = ExternalLink(url: url)
            }
        }
        return nil
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo) async {
        guard let top = Self.topViewController() else { return }
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in done.resume() })
            top.present(alert, animated: true)
        }
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo) async -> Bool {
        guard let top = Self.topViewController() else { return false }
        return await withCheckedContinuation { (done: CheckedContinuation<Bool, Never>) in
            let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in done.resume(returning: false) })
            alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in done.resume(returning: true) })
            top.present(alert, animated: true)
        }
    }
}

/// Passes page messages to the model without the web view keeping the model alive.
@MainActor
private final class ScriptHandler: NSObject, WKScriptMessageHandler {
    weak var model: WebModel?

    init(model: WebModel) {
        self.model = model
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        model?.handle(message.body)
    }
}
