import SwiftUI

/// Les pages ouvertes par la barre du bas.
enum BarTab: String, Identifiable {
    case home, shorts, menu, later

    var id: String { rawValue }

    var name: String {
        switch self {
        case .home: return "Accueil"
        case .shorts: return "Shorts"
        case .menu: return "Abonnements, historique et listes"
        case .later: return "À regarder plus tard"
        }
    }

    var icon: String {
        switch self {
        case .home: return "house"
        case .shorts: return "bolt"
        case .menu: return "square.grid.2x2"
        case .later: return "clock"
        }
    }

    var address: String {
        switch self {
        case .home: return "/"
        case .shorts: return "/shorts/"
        case .menu: return "/feed/library"
        case .later: return "/playlist?list=WL"
        }
    }

    /// Shorts n'apparaît que si les réglages le laissent ouvert.
    static func visible(_ options: Options) -> [BarTab] {
        options.reels == .all ? [.home, .shorts, .menu, .later] : [.home, .menu, .later]
    }
}

/// Les pages rangées dans le menu de la barre.
enum MenuPage: String, CaseIterable, Identifiable {
    case subscriptions, history, liked, playlists

    var id: String { rawValue }

    var name: String {
        switch self {
        case .subscriptions: return "Abonnements"
        case .history: return "Historique"
        case .liked: return "Vidéos J’aime"
        case .playlists: return "Playlists"
        }
    }

    var icon: String {
        switch self {
        case .subscriptions: return "person.2"
        case .history: return "clock.arrow.circlepath"
        case .liked: return "hand.thumbsup"
        case .playlists: return "list.bullet"
        }
    }

    var address: String {
        switch self {
        case .subscriptions: return "/feed/subscriptions"
        case .history: return "/feed/history"
        case .liked: return "/playlist?list=LL"
        case .playlists: return "/feed/playlists"
        }
    }
}

/// La barre du bas, en verre et sans texte, posée sur la page.
/// On touche une icône, ou on fait glisser la pastille rouge jusqu'à elle.
struct GlassBar: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var browser: Browser
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Binding var menuOpen: Bool
    /// Position du doigt pendant le glissement. Revient à rien si le geste est interrompu.
    @GestureState private var finger: CGFloat?
    /// La page demandée, le temps qu'elle s'ouvre.
    @State private var asked: BarTab?
    /// La dernière page de la barre : la pastille y reste pendant une vidéo ou une recherche.
    @State private var last: BarTab = .home
    @State private var width: CGFloat = 0

    private var tabs: [BarTab] { BarTab.visible(store.options) }
    private var slot: CGFloat { width / CGFloat(tabs.count) }

    private var current: BarTab? {
        if browser.later { return .later }
        if browser.reel { return .shorts }
        switch browser.path {
        case "/": return .home
        // Sans suggestions, l'accueil est la page des abonnements.
        case "/feed/subscriptions": return store.options.hideSuggestions ? .home : .menu
        // Les vidéos J'aime et les autres playlists viennent du menu.
        case "/feed/history", "/feed/playlists", "/feed/library", "/playlist": return .menu
        default: return nil
        }
    }

    /// L'icône sous la pastille.
    private var shown: BarTab? {
        if let finger { return tab(at: finger) }
        return menuOpen ? .menu : asked ?? current ?? last
    }

    private func tab(at x: CGFloat) -> BarTab? {
        guard slot > 0 else { return nil }
        return tabs[min(max(Int(x / slot), 0), tabs.count - 1)]
    }

    /// Bord gauche de la pastille : sous le doigt, ou sous l'icône choisie.
    private var bubble: CGFloat {
        if let finger { return min(max(finger - slot / 2, 0), width - slot) }
        return slot * CGFloat(shown.flatMap { tabs.firstIndex(of: $0) } ?? 0)
    }

    var body: some View {
        VStack(spacing: 12) {
            if menuOpen { menu }
            bar
        }
        .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.85), value: menuOpen)
        .onChange(of: current) { tab in
            guard let tab else { return }
            last = tab
            asked = nil
        }
        .onChange(of: shown) { _ in
            if finger != nil { UISelectionFeedbackGenerator().selectionChanged() }
        }
        .onDisappear { menuOpen = false }
    }

    private var bar: some View {
        HStack(spacing: 0) {
            ForEach(tabs) { tab in
                Button { select(tab) } label: { label(tab) }
                    .buttonStyle(.plain)
                    .accessibilityLabel(tab.name)
                    .accessibilityAddTraits(current == tab ? .isSelected : [])
            }
        }
        .background(alignment: .leading) {
            GeometryReader { geo in
                Capsule()
                    .fill(Color.accent)
                    .frame(width: geo.size.width / CGFloat(tabs.count))
                    .scaleEffect(finger == nil ? 1 : 1.08)
                    .offset(x: bubble)
                    .opacity(shown == nil ? 0 : 1)
                    .onAppear { width = geo.size.width }
                    .onChange(of: geo.size.width) { width = $0 }
            }
        }
        .contentShape(Capsule())
        .highPriorityGesture(slide)
        .animation(reduceMotion ? nil : .interactiveSpring(response: 0.25, dampingFraction: 0.8), value: finger)
        .animation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.8), value: shown)
        .padding(5)
        .frame(maxWidth: 300)
        .liquidGlass()
        .padding(.horizontal, 22)
    }

    private var slide: some Gesture {
        DragGesture(minimumDistance: 6)
            .updating($finger) { value, finger, _ in finger = value.location.x }
            .onEnded { value in
                guard let tab = tab(at: value.location.x) else { return }
                // Reposée au même endroit, la pastille ne fait rien.
                if tab == .menu { menuOpen = true } else if menuOpen || tab != current { open(tab) }
            }
    }

    private var menu: some View {
        VStack(spacing: 0) {
            ForEach(MenuPage.allCases) { page in
                Button {
                    asked = .menu
                    menuOpen = false
                    browser.openPage(page.address)
                    forgetAsked()
                } label: {
                    Label {
                        Text(page.name).foregroundColor(.white)
                    } icon: {
                        Image(systemName: page.icon).foregroundColor(.accent)
                    }
                        .font(.body.weight(.medium))
                        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
        .frame(width: 250)
        // Toujours sombre : logos rouges et écriture blanche restent lisibles en thème clair.
        .background(Color.coal.opacity(0.88), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .shadow(color: .black.opacity(0.2), radius: 18, y: 8)
        .transition(.scale(scale: 0.9, anchor: .bottom).combined(with: .opacity))
    }

    private func label(_ tab: BarTab) -> some View {
        Image(systemName: tab.icon)
            .symbolVariant(shown == tab ? .fill : .none)
            .font(.system(size: 23, weight: .medium))
            .foregroundColor(shown == tab ? .white : .primary)
            .frame(maxWidth: .infinity, minHeight: 50)
            .contentShape(Capsule())
    }

    private func select(_ tab: BarTab) {
        if tab == .menu {
            menuOpen.toggle()
            return
        }
        // Déjà sur la page et en haut : on la rouvre, pour ne jamais rester coincé.
        if current == tab, !menuOpen, tab != .shorts, browser.scrollToTop() { return }
        open(tab)
    }

    private func open(_ tab: BarTab) {
        menuOpen = false
        asked = tab
        browser.openPage(tab.address)
        forgetAsked()
    }

    /// Si la page ne s'ouvre pas, la pastille revient à sa vraie place.
    private func forgetAsked() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { asked = nil }
    }
}

extension View {
    /// Liquid Glass d'Apple à partir d'iOS 26, verre dépoli avant.
    @ViewBuilder func liquidGlass() -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            // Sans `interactive` : le verre clignotait à chaque toucher.
            glassEffect(.regular, in: .capsule)
        } else {
            frostedGlass()
        }
        #else
        frostedGlass()
        #endif
    }

    private func frostedGlass() -> some View {
        background(.ultraThinMaterial, in: Capsule())
            .overlay {
                Capsule().strokeBorder(
                    LinearGradient(colors: [.white.opacity(0.7), .white.opacity(0.1), .white.opacity(0.35)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    lineWidth: 1)
            }
            .shadow(color: .black.opacity(0.18), radius: 18, y: 8)
    }
}
