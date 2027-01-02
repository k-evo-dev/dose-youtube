import AVFoundation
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
    /// La vidéo prend tout l'écran. `wide` : elle est plus large que haute.
    @Published private(set) var full = false
    private(set) var wide = true
    /// Choisi dans le lecteur : la vidéo continue hors de l'appli.
    private(set) var background = false { didSet { if background != oldValue { keepSound() } } }
    private var stopped = true
    /// La vidéo du petit lecteur, ou rien.
    @Published private(set) var miniVideo = ""
    private var miniEnded = false
    private var miniLeft = 0
    /// Photo de profil YouTube, gardée d'une ouverture à l'autre.
    @Published private(set) var avatar = UserDefaults.standard.url(forKey: "avatar") {
        didSet { UserDefaults.standard.set(avatar, forKey: "avatar") }
    }
    @Published private(set) var progress = 1.0
    @Published private(set) var loading = false
    @Published private(set) var failed = false

    /// La page affichée. Le petit lecteur est une seconde page, posée par-dessus.
    private(set) var view: WKWebView
    private(set) var mini: WKWebView?
    let stage = Stage()
    var onVideo: () -> Void = {}

    private static let home = URL(string: "https://m.youtube.com/")!
    private var lastURL = Browser.home
    private var watchers: Set<AnyCancellable> = []
    private let script: String
    private var settings = "{}"
    private var speed = 1.0
    /// Dernière page sans vidéo : on y revient quand la vidéo passe en petit.
    private var lastList = "/"

    /// Ce qui se lit, en grand ou en petit.
    var playing: (video: String, ended: Bool, left: Int, stopped: Bool) {
        video.isEmpty ? (miniVideo, miniEnded, miniLeft, stage.stopped) : (video, ended, left, stopped)
    }

    private static func makeView() -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        // Sinon YouTube démarre sans le son, avec un gros bouton blanc.
        config.mediaTypesRequiringUserActionForPlayback = []
        config.preferences.isElementFullscreenEnabled = true
        // Une vidéo peut flotter hors de l'appli, si c'est choisi dans le lecteur.
        config.allowsPictureInPictureMediaPlayback = true
        // Sans ce suffixe, le site ne reconnaît pas toujours Safari.
        config.applicationNameForUserAgent = "Version/17.0 Mobile/15E148 Safari/604.1"
        return WKWebView(frame: .zero, configuration: config)
    }

    override init() {
        view = Browser.makeView()
        script = Bundle.main.url(forResource: "dose", withExtension: "js")
            .flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
        super.init()
        stage.onRestore = { [weak self] in self?.restore() }
        stage.onClose = { [weak self] in self?.closeMini() }
        stage.onToggle = { [weak self] in
            self?.mini?.evaluateJavaScript("window.__dose && window.__dose.toggle(); null", completionHandler: nil)
        }
        prepare(view)
        follow()
        stage.show(main: view, mini: nil)
    }

    private func prepare(_ view: WKWebView) {
        view.configuration.userContentController.add(self, name: "dose")
        view.navigationDelegate = self
        view.uiDelegate = self
        view.allowsBackForwardNavigationGestures = true
        // Curseur et sélection de texte : rouges, pas bleus.
        view.tintColor = UIColor(red: 230 / 255, green: 0, blue: 46 / 255, alpha: 1)
        let refresh = UIRefreshControl()
        refresh.addTarget(self, action: #selector(pulled), for: .valueChanged)
        view.scrollView.refreshControl = refresh
    }

    /// Suit le chargement de la page affichée.
    private func follow() {
        watchers.removeAll()
        let view = view
        view.publisher(for: \.estimatedProgress)
            .sink { [weak self] value in self?.progress = value }
            .store(in: &watchers)
        view.publisher(for: \.isLoading)
            .sink { [weak self] value in
                self?.loading = value
                if !value { view.scrollView.refreshControl?.endRefreshing() }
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
        settings = json
        for page in [view, mini].compactMap({ $0 }) {
            install(in: page)
            page.evaluateJavaScript("window.__dose && window.__dose.apply(\(json)); null", completionHandler: nil)
        }
    }

    private func install(in page: WKWebView) {
        let controller = page.configuration.userContentController
        controller.removeAllUserScripts()
        for source in ["window.__doseConfig = \(settings); window.__doseSpeed = \(speed);", script] {
            controller.addUserScript(
                WKUserScript(source: source, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        }
    }

    // MARK: Plein écran et arrière-plan

    func enterFull() {
        guard !video.isEmpty, !reel, !full else { return }
        view.evaluateJavaScript("window.__dose && window.__dose.full(true); null", completionHandler: nil)
    }

    func leaveFull() {
        guard full else { return }
        full = false
        view.evaluateJavaScript("window.__dose && window.__dose.full(false); null", completionHandler: nil)
    }

    private func keepSound() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(background ? .playback : .soloAmbient, mode: background ? .moviePlayback : .default)
        if background { try? session.setActive(true) }
    }

    private var playingPage: WKWebView { video.isEmpty ? mini ?? view : view }

    private var away = false

    /// De retour dans l'appli, la vidéo flottante reprend sa place. Elle part du bouton du lecteur (dose.js) :
    /// iOS refuse de la lancer pendant que l'appli se ferme.
    func cameBack() {
        guard away else { return } // le centre de contrôle, par exemple, ne compte pas
        away = false
        playingPage.evaluateJavaScript("window.__dose && window.__dose.float(false); null", completionHandler: nil)
    }

    /// L'appli quitte l'écran. iOS coupe la vidéo : on la relance si c'est demandé.
    func leftScreen() {
        away = true
        let page = playingPage
        guard background else { return page.pauseAllMediaPlayback() }
        for delay in [0.1, 0.6, 1.5] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                page.evaluateJavaScript("window.__dose && window.__dose.resume(); null", completionHandler: nil)
            }
        }
    }

    // MARK: Petit lecteur

    var hasMini: Bool { mini != nil }

    /// La page de la vidéo rapetisse, et une nouvelle page s'ouvre derrière pour naviguer.
    func minimize() {
        guard mini == nil, !video.isEmpty, !reel else { return }
        let old = view
        mini = old
        (miniVideo, miniEnded, miniLeft) = (video, ended, left)
        setMini(old, true)
        view = Browser.makeView()
        prepare(view)
        install(in: view)
        follow()
        forgetPage(path: "/")
        stage.show(main: view, mini: old)
        openPage(lastList)
    }

    /// La vidéo reprend tout l'écran, et la page derrière se ferme.
    func restore() {
        guard let page = mini else { return }
        let old = view
        view = page
        mini = nil
        failed = false
        signingIn = false
        forgetPage(path: "/watch")
        (video, ended, left) = (miniVideo, miniEnded, miniLeft)
        miniVideo = ""
        follow()
        stage.show(main: page, mini: nil)
        setMini(page, false)
        discard(old)
    }

    func closeMini() {
        guard let page = mini else { return }
        mini = nil
        miniVideo = ""
        stage.show(main: view, mini: nil)
        discard(page)
    }

    private func setMini(_ page: WKWebView, _ on: Bool) {
        page.evaluateJavaScript("window.__dose && window.__dose.mini(\(on)); null", completionHandler: nil)
    }

    private func discard(_ page: WKWebView) {
        page.navigationDelegate = nil
        page.uiDelegate = nil
        page.configuration.userContentController.removeAllScriptMessageHandlers()
        page.pauseAllMediaPlayback()
        page.stopLoading()
    }

    private func forgetPage(path: String) {
        self.path = path
        reel = false
        noVideo = false
        later = false
        covered = false
        video = ""
        ended = false
        left = 0
        stopped = true
        full = false
        stage.waiting = false
    }

    func open(_ url: URL) {
        failed = false
        lastURL = url
        stage.waiting = Browser.isYouTube(url) && ["", "/", "/feed/subscriptions"].contains(url.path)
        view.load(URLRequest(url: url))
    }

    func openHome() { open(Browser.home) }

    /// Change de page sans recharger tout YouTube quand c'est possible : c'est bien plus rapide.
    func openPage(_ address: String) {
        guard let url = URL(string: address, relativeTo: Browser.home)?.absoluteURL else { return }
        guard !signingIn, !failed, let now = view.url, Browser.isYouTube(now),
              let data = try? JSONEncoder().encode(address), let text = String(data: data, encoding: .utf8) else {
            return open(url)
        }
        let page = view
        page.evaluateJavaScript("!!(window.__dose && window.__dose.go(\(text)))") { [weak self] done, _ in
            guard let self, self.view === page, done as? Bool != true else { return }
            self.open(url)
        }
    }

    /// La page « Vous » : compte, historique et playlists. Elle propose la connexion si besoin.
    func openProfile() { openPage("/feed/library") }

    /// Remonte la page. Répond non si elle est déjà en haut.
    func scrollToTop() -> Bool {
        let scroll = view.scrollView
        guard scroll.contentOffset.y > 20 - scroll.adjustedContentInset.top else { return false }
        scroll.setContentOffset(CGPoint(x: 0, y: -scroll.adjustedContentInset.top), animated: true)
        return true
    }

    func back() {
        // La connexion Google a ses propres étapes : on en sort d'un coup.
        if !signingIn, view.canGoBack { view.goBack() } else { openHome() }
    }

    func reload() {
        if failed || view.url == nil { open(lastURL) } else { view.reload() }
    }

    func forgetEverything() {
        closeMini()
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
        stage.waiting = false
    }
}

extension Browser: WKScriptMessageHandler {
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any] else { return }
        if let mini, message.webView === mini { return hearMini(body) }
        guard message.webView === view else { return }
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
            stopped = body["stopped"] as? Bool ?? true
            background = body["background"] as? Bool ?? false
            stage.waiting = body["waiting"] as? Bool ?? false
            if video.isEmpty {
                lastList = body["address"] as? String ?? "/"
            } else {
                closeMini() // une autre vidéo est ouverte
            }
        case "mini":
            minimize()
        case "full":
            wide = body["wide"] as? Bool ?? true
            full = body["on"] as? Bool ?? false
        case "speed":
            keepSpeed(body)
        case "left":
            left = body["seconds"] as? Int ?? 0
        case "avatar":
            avatar = (body["url"] as? String).flatMap { $0.isEmpty ? nil : URL(string: $0) }
        default:
            break
        }
    }

    private func keepSpeed(_ body: [String: Any]) {
        speed = body["value"] as? Double ?? 1
        install(in: view)
    }

    private func hearMini(_ body: [String: Any]) {
        switch body["type"] as? String {
        case "video":
            onVideo()
        case "left":
            miniLeft = body["seconds"] as? Int ?? 0
        case "page":
            // Limite de vidéos atteinte, ou page quittée : le petit lecteur n'a plus rien à montrer.
            let id = body["video"] as? String ?? ""
            if id.isEmpty || body["noVideo"] as? Bool == true { return closeMini() }
            miniVideo = id
            miniEnded = body["ended"] as? Bool ?? false
            stage.stopped = body["stopped"] as? Bool ?? false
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
        guard webView === view else { return }
        failed = false
        signingIn = webView.url.map(Browser.isSignIn) ?? false
        // Sur YouTube, c'est dose.js qui donne l'adresse. Ailleurs (connexion), elle vient d'ici.
        if let url = webView.url, Browser.isYouTube(url) { return }
        forgetPage(path: webView.url?.path ?? "/")
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!,
                 withError error: Error) {
        if webView === view { failedLoading(error) }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        if webView === view { failedLoading(error) }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        if webView === view { webView.reload() } else { closeMini() }
    }
}

struct WebContainer: UIViewRepresentable {
    let browser: Browser
    let background: Color
    let dark: Bool

    func makeUIView(context: Context) -> Stage { browser.stage }

    func updateUIView(_ view: Stage, context: Context) {
        // Le site de YouTube suit ce réglage pour passer en clair ou en sombre.
        view.overrideUserInterfaceStyle = dark ? .dark : .light
        view.paint(background: UIColor(background), dark: dark)
    }
}
