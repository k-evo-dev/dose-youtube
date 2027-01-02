import SwiftUI

// MARK: Style

extension Color {
    static let accent = Color(hex: "#E6002E")
    static let empty = Color(hex: "#4A4A4A")
    static let coal = Color(hex: "#0F0F0F")
    static let mist = Color(hex: "#C4C4C4")

    private static func parts(_ hex: String) -> (Double, Double, Double) {
        let value = UInt32(hex.dropFirst(), radix: 16) ?? 0xFFFFFF
        return (Double((value >> 16) & 255) / 255, Double((value >> 8) & 255) / 255, Double(value & 255) / 255)
    }

    init(hex: String) {
        let (red, green, blue) = Color.parts(hex)
        self.init(red: red, green: green, blue: blue)
    }

    /// Même calcul que palette() dans Web/dose.js.
    static func isLight(_ hex: String) -> Bool {
        let (red, green, blue) = parts(hex)
        return (0.299 * red + 0.587 * green + 0.114 * blue) * 255 > 140
    }

    var hex: String {
        var (red, green, blue, alpha): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        UIColor(self).getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        let byte = { (part: CGFloat) in Int((min(max(part, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", byte(red), byte(green), byte(blue))
    }
}

/// Le logo de Dose : un écran arrondi, presque ovale.
struct LogoShape: Shape {
    func path(in rect: CGRect) -> Path {
        // Un peu plus rond que le logo de YouTube. Même calcul sur Android.
        let (x, y) = (rect.width / 2 * 0.84, rect.height / 2 * 0.84)
        let (mid, center) = (rect.midX, rect.midY)
        var path = Path()
        path.move(to: CGPoint(x: mid, y: rect.minY))
        path.addCurve(to: CGPoint(x: rect.maxX, y: center),
                      control1: CGPoint(x: mid + x, y: rect.minY), control2: CGPoint(x: rect.maxX, y: center - y))
        path.addCurve(to: CGPoint(x: mid, y: rect.maxY),
                      control1: CGPoint(x: rect.maxX, y: center + y), control2: CGPoint(x: mid + x, y: rect.maxY))
        path.addCurve(to: CGPoint(x: rect.minX, y: center),
                      control1: CGPoint(x: mid - x, y: rect.maxY), control2: CGPoint(x: rect.minX, y: center + y))
        path.addCurve(to: CGPoint(x: mid, y: rect.minY),
                      control1: CGPoint(x: rect.minX, y: center - y), control2: CGPoint(x: mid - x, y: rect.minY))
        path.closeSubpath()
        return path
    }
}

/// Le logo se vide à mesure que le temps du jour passe.
struct DoseLevel: View {
    let level: Double

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .bottom) {
                Color.empty
                Color.accent.frame(height: geo.size.height * min(max(level, 0), 1))
            }
            .clipShape(LogoShape())
        }
    }
}

struct MainButton: ButtonStyle {
    var wide = true
    var filled = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .foregroundColor(.white)
            .padding(.horizontal, 24)
            .frame(maxWidth: wide ? .infinity : nil, minHeight: 50)
            .background(filled ? Color.accent : Color.clear, in: Capsule())
            .overlay { if !filled { Capsule().stroke(Color.mist, lineWidth: 2) } }
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

/// Mise en page commune aux écrans noirs.
struct InkScreen<Content: View>: View {
    let level: Double
    let title: String
    let text: String
    @ViewBuilder let content: Content

    var body: some View {
        GeometryReader { geo in
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    DoseLevel(level: level)
                        .frame(width: 112, height: 80)
                        .padding(.bottom, 18)
                        .accessibilityHidden(true)
                    Text(title)
                        .font(.largeTitle.weight(.bold))
                        .accessibilityAddTraits(.isHeader)
                    Text(text).foregroundColor(.mist).padding(.bottom, 14)
                    content
                }
                .padding(26)
                .frame(maxWidth: 520, minHeight: geo.size.height, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
        }
        .foregroundColor(.white)
        .background(Color.coal.ignoresSafeArea())
    }
}

// MARK: Écrans

struct WelcomeView: View {
    @EnvironmentObject private var store: Store
    @State private var choice = Preset.balanced

    var body: some View {
        InkScreen(level: 0.55, title: "Ta dose de YouTube, pas plus",
                  text: "Choisis un mode pour commencer. Tout se change ensuite dans les réglages.") {
            ForEach(Preset.allCases) { preset in
                Button { choice = preset } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 14) {
                        Image(systemName: choice == preset ? "checkmark.circle.fill" : "circle")
                            .foregroundColor(choice == preset ? .accent : .mist)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(preset.name).font(.title3.weight(.semibold))
                            Text(preset.summary).font(.subheadline).foregroundColor(.mist)
                        }
                        Spacer(minLength: 0)
                    }
                    .multilineTextAlignment(.leading)
                    .padding(.vertical, 8)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(choice == preset ? .isSelected : [])
            }
            Button("Ouvrir YouTube") {
                store.options = choice.apply(to: store.options)
                store.welcomed = true
            }
            .buttonStyle(MainButton())
            .padding(.top, 14)
        }
    }
}

struct GateView: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var browser: Browser
    let gate: Gate

    private var title: String {
        switch gate {
        case .night: return "YouTube dort jusqu’à \(Store.hour(store.options.nightEnd))"
        case .time: return "Ta dose du jour est finie"
        case .videos: return "Plus de vidéos aujourd’hui"
        }
    }

    private var text: String {
        switch gate {
        case .night:
            return "Tu as choisi de le bloquer de \(Store.hour(store.options.nightStart)) à \(Store.hour(store.options.nightEnd))."
        case .time:
            return "YouTube revient \(store.reopening)."
        case .videos:
            return "Tu as atteint ta limite de \(store.options.videos) vidéos. Tu peux encore chercher, et ranger des vidéos pour plus tard."
        }
    }

    var body: some View {
        InkScreen(level: gate == .night ? 0.3 : 0, title: title, text: text) {
            if gate == .videos {
                Button("Revenir en arrière") { browser.back() }.buttonStyle(MainButton())
            }
            if gate == .time, store.options.extra, !store.today.extra {
                Button("5 minutes de plus") { store.takeExtra() }.buttonStyle(MainButton(filled: false))
                Text("Une seule rallonge par jour").font(.subheadline).foregroundColor(.mist)
                    .frame(maxWidth: .infinity)
            }
        }
    }
}

struct FailureView: View {
    @EnvironmentObject private var browser: Browser

    var body: some View {
        InkScreen(level: 0, title: "YouTube ne s’ouvre pas",
                  text: "Vérifie ta connexion internet, puis réessaie.") {
            Button("Réessayer") { browser.reload() }.buttonStyle(MainButton())
        }
    }
}
