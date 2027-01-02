import SwiftUI

/// Le sens de l'écran. En plein écran, une vidéo large reste couchée même si la rotation est verrouillée.
@MainActor
enum Turn {
    static var allowed: UIInterfaceOrientationMask = .allButUpsideDown

    static func ask(_ mask: UIInterfaceOrientationMask) {
        allowed = mask
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            scene.keyWindow?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
            if mask != .allButUpsideDown {
                scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask)) { _ in }
            }
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        Turn.allowed
    }
}

extension View {
    /// La police ronde d'Apple, plus douce.
    @ViewBuilder func softFont() -> some View {
        if #available(iOS 16.1, *) { fontDesign(.rounded) } else { self }
    }
}

@main
struct DoseApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var store = Store()
    @StateObject private var browser = Browser()

    var body: some Scene {
        WindowGroup {
            MainView()
                .environmentObject(store)
                .environmentObject(browser)
                .tint(.accent)
                .softFont()
        }
    }
}

enum Gate { case night, time, videos }

struct MainView: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var browser: Browser
    @Environment(\.scenePhase) private var phase
    @Environment(\.verticalSizeClass) private var height
    @State private var settings = false
    @State private var warning = false
    @State private var menuOpen = false
    @State private var started = false
    /// Vidéo commencée avant la limite, qu'on laisse finir.
    @State private var allowed = ""
    /// Le téléphone a été couché depuis le début du plein écran.
    @State private var laid = false

    @State private var clock = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    /// Temps écoulé ou nuit, mais la vidéo en cours se termine.
    private var finishing: Bool {
        (store.isNight || store.remaining == 0) && !allowed.isEmpty && allowed == browser.playing.video && !browser.playing.ended
    }

    /// Ce qui bloque YouTube en ce moment.
    private var gate: Gate? {
        if browser.signingIn { return nil }
        if !finishing {
            if store.isNight { return .night }
            if store.remaining == 0 { return .time }
        }
        return browser.noVideo ? .videos : nil
    }

    /// Une vidéo continue hors de l'appli : son temps compte aussi.
    private var listening: Bool {
        phase != .active && browser.background && !browser.playing.video.isEmpty && !browser.playing.stopped
    }

    private var counting: Bool {
        (phase == .active || listening) && store.welcomed && !settings && gate == nil && !browser.failed && !browser.signingIn
    }

    private var config: WebConfig {
        WebConfig(reels: store.options.reels, ads: store.options.hideAds,
                  suggestions: store.options.hideSuggestions, sponsors: store.options.skipSponsors,
                  comments: store.options.hideComments, words: store.options.words,
                  channels: store.options.channels, last: finishing, grey: store.greyPhotos,
                  color: store.options.look == .custom ? store.options.color : nil,
                  videosLeft: store.videosLeft,
                  paused: gate == .night || gate == .time || settings || !store.welcomed)
    }

    private var tooLong: Bool {
        guard store.options.warnLong, gate == nil, let remaining = store.remaining else { return false }
        return browser.playing.left > remaining
    }

    private var single: Bool { browser.reel && store.options.reels == .single && gate == nil }

    /// La barre s'efface devant un blocage, un menu de YouTube, la connexion et en plein écran.
    private var showsBar: Bool {
        gate == nil && !single && !browser.failed && !browser.signingIn && !browser.covered && !browser.full
    }

    private var background: Color {
        switch store.options.look {
        case .light: return .white
        case .dark: return Color(hex: "#0F0F0F")
        case .custom: return Color(hex: store.options.color)
        }
    }

    private var dark: Bool {
        store.options.look == .dark || store.options.look == .custom && !Color.isLight(store.options.color)
    }

    var body: some View {
        limited
            .statusBarHidden(browser.full)
            .persistentSystemOverlays(browser.full ? .hidden : .automatic)
            .onChange(of: browser.full) { fullChanged($0) }
            .onChange(of: height) { if $0 == .compact { browser.enterFull() } }
            .onChange(of: browser.video) { _ in if height == .compact { browser.enterFull() } }
            .onReceive(NotificationCenter.default.publisher(for: UIDevice.orientationDidChangeNotification)) { _ in
                phoneTurned()
            }
    }

    private var limited: some View {
        content
            .preferredColorScheme(!store.welcomed || dark ? .dark : .light)
            .onAppear(perform: start)
            .onChange(of: config) { browser.apply($0) }
            .onReceive(clock) { _ in tick() }
            .onOpenURL(perform: open)
            .sheet(isPresented: $settings) { SettingsView().softFont() }
            .onChange(of: gate) { if $0 != nil { browser.leaveFull() } }
            .onChange(of: phase) { if $0 == .background { browser.leftScreen() } }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in
                browser.float(true)
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
                browser.float(false)
            }
    }

    @ViewBuilder private var content: some View {
        if store.welcomed {
            VStack(spacing: 0) {
                if !browser.full {
                    TopBar(background: background, tooLong: tooLong) { settings = true }
                }
                ZStack(alignment: .top) {
                    WebContainer(browser: browser, background: background, dark: dark)
                        .accessibilityHidden(gate != nil || browser.failed)
                    if browser.loading {
                        GeometryReader { geo in
                            Color.accent.frame(width: geo.size.width * browser.progress, height: 3)
                        }
                        .frame(height: 3)
                        .accessibilityHidden(true)
                    }
                    if let gate {
                        GateView(gate: gate)
                    } else if browser.failed {
                        FailureView()
                    }
                    if warning { warningBanner }
                }
                .overlay {
                    // Toucher à côté du menu le ferme.
                    if menuOpen, showsBar {
                        Color.black.opacity(0.15)
                            .contentShape(Rectangle())
                            .onTapGesture { menuOpen = false }
                            .accessibilityHidden(true)
                    }
                }
                .overlay(alignment: .bottom) {
                    if showsBar {
                        GlassBar(menuOpen: $menuOpen)
                            .padding(.bottom, 26)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
                .animation(.easeOut(duration: 0.2), value: showsBar)
            }
            .background((browser.full ? Color.black : background).ignoresSafeArea())
            // Le site gère lui-même le clavier, et la barre reste dessous.
            .ignoresSafeArea(.all, edges: browser.full ? .all : .bottom)
        } else {
            WelcomeView()
        }
    }

    private var warningBanner: some View {
        Text("Plus que 5 minutes aujourd’hui")
            .font(.subheadline.weight(.semibold))
            .foregroundColor(.white)
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(Color.accent, in: Capsule())
            .padding(.top, 12)
            .onTapGesture { warning = false }
    }

    private func start() {
        guard !started else { return }
        started = true
        UIDevice.current.beginGeneratingDeviceOrientationNotifications()
        browser.onVideo = { [weak store] in store?.addVideo() }
        browser.apply(config)
        // Un lien doseyt:// a pu ouvrir une page avant l'affichage.
        if browser.view.url == nil, !browser.loading { browser.openHome() }
        #if DEBUG
        store.options.night = false // les serveurs d'essai tournent aussi la nuit
        rehearse()
        #endif
    }

    private func fullChanged(_ on: Bool) {
        let lying = UIDevice.current.orientation.isLandscape
        if on {
            laid = lying
            if browser.wide { Turn.ask(.landscape) }
        } else {
            Turn.ask(.portrait)
            // Téléphone encore couché : on attend qu'il soit redressé, sinon le plein écran revient aussitôt.
            if !lying {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { if !browser.full { Turn.ask(.allButUpsideDown) } }
            }
        }
    }

    private func phoneTurned() {
        let now = UIDevice.current.orientation
        if now.isLandscape {
            laid = true
        } else if now == .portrait {
            if browser.full {
                if laid, browser.wide { browser.leaveFull() }
            } else {
                Turn.ask(.allButUpsideDown)
            }
            laid = false
        }
    }

    #if DEBUG
    /// Essai sur GitHub : ouvre une vidéo, la met en petit, puis la remet en grand.
    private func rehearse() {
        guard UserDefaults.standard.bool(forKey: "essai"),
              let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        // Le script d'essai écrit un ordre, l'appli répond par son état, chaque seconde.
        let order = folder.appendingPathComponent("ordre"), state = folder.appendingPathComponent("etat")
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
            MainActor.assumeIsolated {
                if let text = try? String(contentsOf: order, encoding: .utf8) {
                    try? FileManager.default.removeItem(at: order)
                    switch text.trimmingCharacters(in: .whitespacesAndNewlines) {
                    case "petit": browser.minimize()
                    case "grand": browser.restore()
                    case "plein": browser.enterFull()
                    case "sortie": browser.leaveFull()
                    case "menu": menuOpen = true
                    case let page: menuOpen = false; browser.openPage(page)
                    }
                }
                let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene
                let lying = scene?.interfaceOrientation.isLandscape ?? false
                let line = "video=\(browser.video) petit=\(browser.mini != nil) plein=\(browser.full) couche=\(lying)"
                    + " barre=\(showsBar) charge=\(browser.loading) echec=\(browser.failed) attente=\(browser.stage.waiting) menu=\(menuOpen)"
                    + " page=\(browser.view.url?.path ?? "")"
                try? line.write(to: state, atomically: true, encoding: .utf8)
            }
        }
    }
    #endif

    private func tick() {
        guard phase == .active || listening else { return }
        store.tick(counting: counting)
        // Hors de l'écran, SwiftUI ne prévient plus la page : la limite doit quand même l'arrêter.
        if phase != .active, gate != nil { browser.apply(config) }
        if !store.isNight, store.remaining != 0 {
            allowed = store.options.finishVideo ? browser.playing.video : ""
        } else if !finishing {
            allowed = ""
        }
        // La dernière vidéo se finit en grand : on ne navigue plus derrière.
        if finishing, browser.hasMini { browser.restore() }
        if counting, store.remaining == 300, store.options.minutes > 5, !store.today.extra {
            warning = true
            UIAccessibility.post(notification: .announcement, argument: "Plus que 5 minutes aujourd’hui")
            DispatchQueue.main.asyncAfter(deadline: .now() + 6) { warning = false }
        }
    }

    // doseyt://youtube, doseyt://later ou doseyt://open?u=<lien encodé>
    private func open(_ link: URL) {
        browser.apply(config)
        if link.host == "later" {
            browser.openPage(BarTab.later.address)
        } else if link.host == "open",
                  let value = URLComponents(url: link, resolvingAgainstBaseURL: false)?
                    .queryItems?.first(where: { $0.name == "u" })?.value,
                  let target = URL(string: value), Browser.isYouTube(target) {
            browser.open(target)
        }
    }
}

struct TopBar: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var browser: Browser
    let background: Color
    let tooLong: Bool
    let openSettings: () -> Void

    private var atHome: Bool {
        !browser.signingIn && browser.path == (store.options.hideSuggestions ? "/feed/subscriptions" : "/")
    }

    var body: some View {
        HStack(spacing: 2) {
            if !atHome {
                Button { browser.back() } label: {
                    Image(systemName: "chevron.left").font(.system(size: 17, weight: .bold))
                }
                .buttonStyle(RoundButton())
                .accessibilityLabel("Retour")
                .padding(.leading, -8)
            }
            if store.options.showRemaining, let left = store.remaining {
                DoseLevel(level: Double(left) / Double(store.options.minutes * 60))
                    .frame(width: 27, height: 19)
                    .accessibilityHidden(true)
                Text(left < 60 ? "moins d’une minute" : "\(left / 60) min")
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .padding(.leading, 6)
                    .accessibilityLabel(left < 60 ? "Moins d’une minute restante" : "\(left / 60) minutes restantes")
            }
            if tooLong {
                Menu {
                    Text("Cette vidéo est plus longue que ton temps restant.")
                } label: {
                    Image(systemName: "hourglass")
                        .font(.subheadline.weight(.bold))
                        .foregroundColor(.accent)
                        .frame(width: 36, height: 36)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Cette vidéo est plus longue que ton temps restant")
            }
            Spacer()
            Button(action: openSettings) {
                Image(systemName: "slider.horizontal.3").font(.system(size: 18, weight: .semibold))
            }
            .buttonStyle(RoundButton())
            .accessibilityLabel("Réglages")
            Button { browser.openProfile() } label: {
                AsyncImage(url: browser.avatar) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    Image(systemName: "person.crop.circle").resizable().scaledToFit()
                }
                .frame(width: 27, height: 27)
                .clipShape(Circle())
            }
            .buttonStyle(RoundButton())
            .accessibilityLabel("Mon profil YouTube")
        }
        .foregroundColor(.primary)
        .padding(.leading, 16)
        .padding(.trailing, 8)
        .background(background)
    }
}

/// Une icône dans un petit rond ajusté. Le style à nous évite le grand ovale que
/// l'iPhone ajoute quand « Formes des boutons » est activé.
struct RoundButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(width: 32, height: 32)
            .background(Color.primary.opacity(0.09), in: Circle())
            .frame(width: 42, height: 42)
            .contentShape(Rectangle())
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}
