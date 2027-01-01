import SwiftUI

@main
struct DoseApp: App {
    @StateObject private var store = Store()
    @StateObject private var browser = Browser()

    var body: some Scene {
        WindowGroup {
            MainView()
                .environmentObject(store)
                .environmentObject(browser)
                .tint(.accent)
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

    private var counting: Bool {
        phase == .active && store.welcomed && !settings && gate == nil && !browser.failed && !browser.signingIn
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

    /// La barre s'efface devant un blocage, un menu de YouTube, la connexion, et téléphone couché.
    private var showsBar: Bool {
        gate == nil && !single && !browser.failed && !browser.signingIn && !browser.covered && height != .compact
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
        content
            .preferredColorScheme(!store.welcomed || dark ? .dark : .light)
            .onAppear(perform: start)
            .onChange(of: config) { browser.apply($0) }
            .onReceive(clock) { _ in tick() }
            .onOpenURL(perform: open)
            .sheet(isPresented: $settings) { SettingsView() }
    }

    @ViewBuilder private var content: some View {
        if store.welcomed {
            VStack(spacing: 0) {
                TopBar(background: background, tooLong: tooLong) { settings = true }
                ZStack(alignment: .top) {
                    WebContainer(browser: browser, dark: dark)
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
                if single { ReelBar() }
            }
            .background(background.ignoresSafeArea())
            // Le site gère lui-même le clavier, et la barre reste dessous.
            .ignoresSafeArea(.all, edges: .bottom)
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
        browser.onVideo = { [weak store] in store?.addVideo() }
        browser.apply(config)
        // Un lien doseyt:// a pu ouvrir une page avant l'affichage.
        if browser.view.url == nil, !browser.loading { browser.openHome() }
        #if DEBUG
        rehearse()
        #endif
    }

    #if DEBUG
    /// Essai sur GitHub : ouvre une vidéo, la met en petit, puis la remet en grand.
    private func rehearse() {
        guard UserDefaults.standard.bool(forKey: "essai") else { return }
        browser.openPage("/watch?v=aqz-KE-bpKQ")
        DispatchQueue.main.asyncAfter(deadline: .now() + 40) { browser.minimize() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 80) { browser.restore() }
    }
    #endif

    private func tick() {
        guard phase == .active else { return }
        store.tick(counting: counting)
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
        HStack(spacing: 4) {
            if !atHome {
                Button { browser.back() } label: {
                    Image(systemName: "chevron.left")
                        .font(.footnote.weight(.bold))
                        .frame(width: 34, height: 36)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Retour")
                .padding(.leading, -12)
            }
            if store.options.showRemaining, let left = store.remaining {
                DoseLevel(level: Double(left) / Double(store.options.minutes * 60))
                    .frame(width: 18, height: 20)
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
                .accessibilityLabel("Cette vidéo est plus longue que ton temps restant")
            }
            Spacer()
            Button(action: openSettings) {
                Image(systemName: "slider.horizontal.3")
                    .font(.footnote.weight(.semibold))
                    .frame(width: 40, height: 36)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Réglages")
            Button { browser.openProfile() } label: {
                AsyncImage(url: browser.avatar) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    Image(systemName: "person.crop.circle").resizable().scaledToFit()
                }
                .frame(width: 20, height: 20)
                .clipShape(Circle())
                .frame(width: 40, height: 36)
                .contentShape(Rectangle())
            }
            .accessibilityLabel("Mon profil YouTube")
        }
        .foregroundColor(.primary)
        .padding(.leading, 16)
        .padding(.trailing, 6)
        .background(background)
    }
}

struct ReelBar: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var browser: Browser

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Un seul Short").font(.body.weight(.semibold))
                if store.options.videos > 0 {
                    Text("\(store.today.videos) sur \(store.options.videos) vidéos aujourd’hui").font(.subheadline)
                }
            }
            Spacer()
            Button("Retour") { browser.back() }
                .buttonStyle(MainButton(wide: false))
        }
        .foregroundColor(.white)
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 30)
        .background(Color.coal)
    }
}
