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
struct GlassBar: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var browser: Browser
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var space

    private var current: BarTab? {
        if browser.later { return .later }
        if browser.reel { return .shorts }
        switch browser.path {
        case "/": return .home
        // Sans suggestions, l'accueil est la page des abonnements.
        case "/feed/subscriptions": return store.options.hideSuggestions ? .home : .menu
        case "/feed/history", "/feed/playlists", "/feed/library": return .menu
        default: return nil
        }
    }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(BarTab.visible(store.options)) { tab in
                item(tab)
                    .buttonStyle(.plain)
                    .accessibilityLabel(tab.name)
                    .accessibilityAddTraits(current == tab ? .isSelected : [])
            }
        }
        .padding(5)
        .frame(maxWidth: 300)
        .liquidGlass()
        .padding(.horizontal, 22)
        .animation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.8), value: current)
    }

    @ViewBuilder private func item(_ tab: BarTab) -> some View {
        if tab == .menu {
            Menu {
                ForEach(MenuPage.allCases) { page in
                    Button { browser.openPage(page.address) } label: { Label(page.name, systemImage: page.icon) }
                }
            } label: { label(tab) }
        } else {
            Button { select(tab) } label: { label(tab) }
        }
    }

    private func label(_ tab: BarTab) -> some View {
        Image(systemName: tab.icon)
            .symbolVariant(current == tab ? .fill : .none)
            .font(.system(size: 23, weight: .medium))
            .foregroundColor(current == tab ? .white : .primary)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background {
                if current == tab {
                    Capsule()
                        .fill(Color.accent)
                        .matchedGeometryEffect(id: "choix", in: space)
                }
            }
            .contentShape(Capsule())
    }

    private func select(_ tab: BarTab) {
        // Déjà sur la page et en haut : on la rouvre, pour ne jamais rester coincé.
        if current == tab, tab != .shorts, browser.scrollToTop() { return }
        browser.openPage(tab.address)
    }
}

extension View {
    /// Liquid Glass d'Apple à partir d'iOS 26, verre dépoli avant.
    @ViewBuilder func liquidGlass() -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            glassEffect(.regular.interactive(), in: .capsule)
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
