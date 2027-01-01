import Combine
import SwiftUI
import WebKit

/// Ce que l'appli demande au site (voir Web/dose.js).
struct WebConfig: Encodable, Equatable {
    var reels: ReelMode
    var ads: Bool
    var suggestions: Bool
    var sponsors: Bool
    var comments: Bool
    var words: [String]
    var channels: [String]
    /// Dernière vidéo du jour : pas de suivante ni de boucle.
    var last: Bool
    var grey: Bool
    var color: String?
    var videosLeft: Bool
    var paused: Bool
}

@MainActor
final class Browser: NSObject, ObservableObject {
    @Published private(set) var path = "/"
    @Published private(set) var reel = false
    @Published private(set) var noVideo = false
    /// La playlist « À regarder plus tard ».
    @Published private(set) var later = false
    /// Un menu ou les commentaires occupent le bas de la page.
    @Published private(set) var covered = false
    @Published private(set) var signingIn = false
    /// La vidéo ouverte, ou rien.
    @Published private(set) var video = ""
    @Published private(set) var ended = false
    /// Secondes avant la fin de la vidéo, à la vitesse choisie.
    @Published private(set) var left = 0
    /// Photo de profil YouTube, gardée d'une ouverture à l'autre.
    @Published private(set) var avatar = UserDefaults.standard.url(forKey: "avatar") {
        didSet { UserDefaults.standard.set(avatar, forKey: "avatar") }
    }
    @Published private(set) var progress = 1.0
    @Published private(set) var loading = false
    @Published private(set) var failed = false

    let view: WKWebView
    var onVideo: () -> Void = {}

    private static let home = URL(string: "https://m.youtube.com/")!
    private var lastURL = Browser.home
    private var watchers: Set<AnyCancellable> = []
    private let script: String

    override init() {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = .audio
        config.preferences.isElementFullscreenEnabled = true
        // Hors de l'appli, le temps ne serait plus compté.
        config.allowsPictureInPictureMediaPlayback = false
        // Sans ce suffixe, le site ne reconnaît pas toujours Safari.
        config.applicationNameForUserAgent = "Version/17.0 Mobile/15E148 Safari/604.1"
        view = WKWebView(frame: .zero, configuration: config)
        script = Bundle.main.url(forResource: "dose", withExtension: "js")
            .flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
        super.init()

        view.configuration.userContentController.add(self, name: "dose")
        view.navigationDelegate = self
        view.uiDelegate = self
        view.allowsBackForwardNavigationGestures = true
        let refresh = UIRefreshControl()
        refresh.addTarget(self, action: #selector(pulled), for: .valueChanged)
        view.scrollView.refreshControl = refresh

        view.publisher(for: \.estimatedProgress)
            .sink { [weak self] value in self?.progress = value }
            .store(in: &watchers)
        view.publisher(for: \.isLoading)
            .sink { [weak self] value in
                self?.loading = value
                if !value { self?.view.scrollView.refreshControl?.endRefreshing() }
            }
            .store(in: &watchers)
    }

    /// Pages de connexion et de consentement : jamais bloquées ni comptées.
    private static func isSignIn(_ url: URL) -> Bool {
        guard let host = url.host else { return false }
        return host.hasPrefix("accounts.") || host.hasPrefix("consent.")
            || host == "myaccount.google.com" || host == "gds.google.com"
    }

    func apply(_ config: WebConfig) {
        guard let data = try? JSONEncoder().encode(config),
              let json = String(data: data, encoding: .utf8) else { return }
        let controller = view.configuration.userContentController
        controller.removeAllUserScripts()
        for source in ["window.__doseConfig = \(json);", script] {
            controller.addUserScript(
                WKUserScript(source: source, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        }
        view.evaluateJavaScript("window.__dose && window.__dose.apply(\(json)); null", completionHandler: nil)
    }

    func open(_ url: URL) {
        failed = false
        lastURL = url
        view.load(URLRequest(url: url))
    }

    func openHome() { open(Browser.home) }

    func openPage(_ address: String) {
        if let url = URL(string: address, relativeTo: Browser.home) { open(url.absoluteURL) }
    }

    /// La page « Vous » : compte, historique et playlists. Elle propose la connexion si besoin.
    func openProfile() { openPage("/feed/library") }

    func scrollToTop() {
        let scroll = view.scrollView
        scroll.setContentOffset(CGPoint(x: 0, y: -scroll.adjustedContentInset.top), animated: true)
    }

    func back() {
        if view.canGoBack { view.goBack() } else { openHome() }
    }

    func reload() {
        if failed || view.url == nil { open(lastURL) } else { view.reload() }
    }

    func forgetEverything() {
        avatar = nil
        WKWebsiteDataStore.default().removeData(
            ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast
        ) { [weak self] in
            Task { @MainActor in self?.openHome() }
        }
    }

    static func isYouTube(_ url: URL) -> Bool {
        guard url.scheme == "https", let host = url.host else { return false }
        return ["youtube.com", "www.youtube.com", "m.youtube.com", "youtu.be"].contains(host)
    }

    @objc private func pulled() { reload() }

    /// Les liens vers d'autres sites s'ouvrent dans Safari.
    private func staysHere(_ url: URL) -> Bool {
        if Browser.isYouTube(url) { return true }
        guard let host = url.host else { return true }
        if host == "youtube.com" || host.hasSuffix(".youtube.com") { return true }
        // La connexion passe par accounts.google.com, puis par accounts.google.fr selon le pays.
        return Browser.isSignIn(url) && host.contains(".google.")
    }

    /// Les liens des descriptions passent par youtube.com/redirect?q=…
    private func outside(_ url: URL) -> URL? {
        guard url.host?.hasSuffix("youtube.com") == true, url.path == "/redirect" else {
            return staysHere(url) ? nil : url
        }
        let value = URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.first { $0.name == "q" }?.value
        guard let target = value.flatMap({ URL(string: $0) }),
              ["http", "https"].contains(target.scheme ?? "") else { return url }
        return target
    }

    private func failedLoading(_ error: Error) {
        // Une navigation annulée ou bloquée par nos filtres n'est pas une panne.
        let error = error as NSError
        guard error.domain == NSURLErrorDomain, error.code != NSURLErrorCancelled else { return }
        if let url = error.userInfo[NSURLErrorFailingURLErrorKey] as? URL { lastURL = url }
        failed = true
    }
}

extension Browser: WKScriptMessageHandler {
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any] else { return }
        switch body["type"] as? String {
        case "video":
            onVideo()
        case "page":
            path = body["path"] as? String ?? "/"
            reel = body["reel"] as? Bool ?? false
            noVideo = body["noVideo"] as? Bool ?? false
            later = body["later"] as? Bool ?? false
            covered = body["covered"] as? Bool ?? false
            video = body["video"] as? String ?? ""
            ended = body["ended"] as? Bool ?? false
        case "left":
            left = body["seconds"] as? Int ?? 0
        case "avatar":
            avatar = (body["url"] as? String).flatMap { $0.isEmpty ? nil : URL(string: $0) }
        default:
            break
        }
    }
}

extension Browser: WKNavigationDelegate, WKUIDelegate {
    func webView(_ webView: WKWebView,
                 decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let url = navigationAction.request.url else { return .cancel }
        guard ["http", "https"].contains(url.scheme ?? "") else {
            // vnd.youtube:// et autres : ne pas repartir vers l'appli officielle.
            return ["about", "blob", "data"].contains(url.scheme ?? "") ? .allow : .cancel
        }
        if navigationAction.targetFrame?.isMainFrame == true, let target = outside(url) {
            if navigationAction.navigationType == .linkActivated { _ = await UIApplication.shared.open(target) }
            return .cancel
        }
        return .allow
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = navigationAction.request.url, ["http", "https"].contains(url.scheme ?? "") {
            if let target = outside(url) { UIApplication.shared.open(target) } else { open(url) }
        }
        return nil
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        failed = false
        signingIn = webView.url.map(Browser.isSignIn) ?? false
        // Sur YouTube, c'est dose.js qui donne l'adresse. Ailleurs (connexion), elle vient d'ici.
        if let url = webView.url, Browser.isYouTube(url) { return }
        path = webView.url?.path ?? "/"
        reel = false
        noVideo = false
        later = false
        covered = false
        video = ""
        ended = false
        left = 0
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!,
                 withError error: Error) {
        failedLoading(error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        failedLoading(error)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        webView.reload()
    }
}

struct WebContainer: UIViewRepresentable {
    let browser: Browser
    let dark: Bool

    func makeUIView(context: Context) -> WKWebView { browser.view }

    func updateUIView(_ view: WKWebView, context: Context) {
        // Le site de YouTube suit ce réglage pour passer en clair ou en sombre.
        view.overrideUserInterfaceStyle = dark ? .dark : .light
    }
}
