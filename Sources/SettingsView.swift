import Charts
import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var browser: Browser
    @Environment(\.dismiss) private var dismiss
    @State private var confirming = false

    private let colors = ["#FFF1DC", "#E3F1E6", "#E2ECF9", "#F9E3EA", "#22303A"]

    private var preset: Binding<Preset?> {
        Binding(get: { Preset.matching(store.options) },
                set: { if let new = $0 { store.options = new.apply(to: store.options) } })
    }

    private func time(_ path: WritableKeyPath<Options, Int>) -> Binding<Date> {
        Binding(
            get: {
                let minutes = store.options[keyPath: path]
                return Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: Date()) ?? Date()
            },
            set: {
                let parts = Calendar.current.dateComponents([.hour, .minute], from: $0)
                store.options[keyPath: path] = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
            })
    }

    private var customColor: Binding<Color> {
        Binding(get: { Color(hex: store.options.color) }, set: { store.options.color = $0.hex })
    }

    var body: some View {
        NavigationStack {
            Form {
                modeSection
                reelsSection
                limitsSection
                nightSection
                feedSection
                filterSection
                lookSection
                followSection
                helpSection
            }
            .navigationTitle("Réglages")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("OK") { dismiss() } }
            }
        }
        .tint(.accent)
    }

    private var modeSection: some View {
        Section {
            Picker("Mode", selection: preset) {
                ForEach(Preset.allCases) { Text($0.name).tag(Optional($0)) }
            }
            .pickerStyle(.segmented)
        } header: {
            Text("Mode")
        } footer: {
            Text(Preset.matching(store.options)?.summary ?? "Réglages personnalisés.")
        }
    }

    private var reelsSection: some View {
        Section {
            Picker("Shorts", selection: $store.options.reels) {
                Text("Tout bloquer").tag(ReelMode.block)
                Text("Un seul à la fois").tag(ReelMode.single)
                Text("Ne rien bloquer").tag(ReelMode.all)
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } header: {
            Text("Shorts")
        } footer: {
            Text("« Tout bloquer » les enlève de tout YouTube. « Un seul à la fois » ouvre le Short touché, sans passer au suivant.")
        }
    }

    private var limitsSection: some View {
        Section("Limites par jour") {
            Picker("Temps", selection: $store.options.minutes) {
                Text("Aucune").tag(0)
                ForEach([5, 10, 15, 20, 30, 45, 60, 90, 120], id: \.self) { Text("\($0) min").tag($0) }
            }
            Picker("Vidéos", selection: $store.options.videos) {
                Text("Aucune").tag(0)
                ForEach([3, 5, 10, 15, 20, 30, 50], id: \.self) { Text("\($0)").tag($0) }
            }
            Toggle("Rallonge de 5 minutes, une fois par jour", isOn: $store.options.extra)
            Toggle("Finir la vidéo en cours", isOn: $store.options.finishVideo)
            Toggle("Prévenir si une vidéo est trop longue", isOn: $store.options.warnLong)
        }
    }

    private var nightSection: some View {
        Section {
            Toggle("Bloquer la nuit", isOn: $store.options.night)
            if store.options.night {
                DatePicker("De", selection: time(\.nightStart), displayedComponents: .hourAndMinute)
                DatePicker("À", selection: time(\.nightEnd), displayedComponents: .hourAndMinute)
            }
        } header: {
            Text("Nuit")
        }
    }

    private var feedSection: some View {
        Section {
            Toggle("Masquer les pubs", isOn: $store.options.hideAds)
            Toggle("Masquer les suggestions", isOn: $store.options.hideSuggestions)
            Toggle("Masquer les commentaires", isOn: $store.options.hideComments)
            Toggle("Sauter les passages sponsorisés", isOn: $store.options.skipSponsors)
        } header: {
            Text("Accueil et vidéos")
        } footer: {
            Text("Les passages sponsorisés viennent de la communauté SponsorBlock (sponsor.ajay.app). Touche un passage rouge sur la barre pour le regarder quand même. Dans le lecteur, l’icône du petit écran garde la vidéo visible hors de l’appli. Sans suggestions, Dose s’ouvre sur tes abonnements.")
        }
    }

    private var filterSection: some View {
        Section {
            NavigationLink { ListEditor(title: "Mots à masquer", example: "Un mot", items: $store.options.words) } label: {
                LabeledContent("Mots à masquer", value: "\(store.options.words.count)")
            }
            NavigationLink { ListEditor(title: "Chaînes à masquer", example: "Nom ou @adresse", items: $store.options.channels) } label: {
                LabeledContent("Chaînes à masquer", value: "\(store.options.channels.count)")
            }
        } header: {
            Text("Masquer des vidéos")
        } footer: {
            Text("Un mot masque les vidéos qui l’ont dans leur titre : « foot » masque aussi « football ». Tes playlists restent entières.")
        }
    }

    private var lookSection: some View {
        Section("Apparence") {
            Picker("Thème", selection: $store.options.look) {
                Text("Clair").tag(Look.light)
                Text("Sombre").tag(Look.dark)
                Text("Couleur").tag(Look.custom)
            }
            .pickerStyle(.segmented)
            if store.options.look == .custom {
                HStack(spacing: 12) {
                    ForEach(colors, id: \.self) { color in
                        Button { store.options.color = color } label: {
                            Circle()
                                .fill(Color(hex: color))
                                .overlay(Circle().stroke(Color.primary.opacity(0.2)))
                                .padding(4)
                                .overlay { if store.options.color == color { Circle().stroke(Color.accent, lineWidth: 3) } }
                                .frame(width: 40, height: 44)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Couleur \((colors.firstIndex(of: color) ?? 0) + 1)")
                        .accessibilityAddTraits(store.options.color == color ? .isSelected : [])
                    }
                }
                ColorPicker("Autre couleur", selection: customColor, supportsOpacity: false)
            }
            Picker("Images en noir et blanc", selection: $store.options.photos) {
                Text("Jamais").tag(PhotoMode.color)
                Text("Le soir").tag(PhotoMode.evening)
                Text("Toujours").tag(PhotoMode.always)
            }
        }
    }

    private var followSection: some View {
        Section("Suivi") {
            Toggle("Temps restant en haut de l’écran", isOn: $store.options.showRemaining)
            NavigationLink("Bilan de la semaine") { WeekView() }
        }
    }

    private var helpSection: some View {
        Section {
            NavigationLink("Ouvrir Dose à la place de YouTube") { ReplaceView() }
            Button("Effacer mes données YouTube", role: .destructive) { confirming = true }
                .confirmationDialog("Tu seras déconnecté de YouTube dans Dose.", isPresented: $confirming,
                                    titleVisibility: .visible) {
                    Button("Effacer et se déconnecter", role: .destructive) {
                        browser.forgetEverything()
                        dismiss()
                    }
                }
        } footer: {
            Text("Dose n’est pas liée à YouTube ni à Google. Tes réglages et ton bilan restent sur ton téléphone.\n\nVersion \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?")")
        }
    }
}

/// Une liste de mots à remplir soi-même.
struct ListEditor: View {
    let title: String
    let example: String
    @Binding var items: [String]
    @State private var new = ""

    private func add() {
        let text = new.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty, !items.contains(where: { $0.caseInsensitiveCompare(text) == .orderedSame }) {
            items.append(text)
        }
        new = ""
    }

    var body: some View {
        Form {
            Section {
                HStack {
                    TextField(example, text: $new)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .submitLabel(.done)
                        .onSubmit(add)
                    Button("Ajouter", action: add)
                        .disabled(new.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            if !items.isEmpty {
                Section {
                    ForEach(items, id: \.self) { Text($0) }
                        .onDelete { items.remove(atOffsets: $0) }
                } footer: {
                    Text("Glisse une ligne vers la gauche pour la supprimer.")
                }
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct WeekView: View {
    @EnvironmentObject private var store: Store

    private var minutes: Int { store.week.reduce(0) { $0 + $1.use.seconds } / 60 }
    private var videos: Int { store.week.reduce(0) { $0 + $1.use.videos } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                chart(title: minutes < 60 ? "\(minutes) min" : Store.hour(minutes),
                      text: "sur YouTube ces 7 derniers jours, en minutes par jour",
                      limit: store.options.minutes) { $0.seconds / 60 }
                chart(title: videos < 2 ? "\(videos) vidéo" : "\(videos) vidéos",
                      text: "regardées, par jour",
                      limit: store.options.videos) { $0.videos }
            }
            .padding(20)
        }
        .navigationTitle("Ta semaine")
    }

    private func chart(title: String, text: String, limit: Int, value: @escaping (DayUse) -> Int) -> some View {
        let most = store.week.map { value($0.use) }.max() ?? 0
        return VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.largeTitle.weight(.bold))
            Text(text).font(.subheadline).foregroundColor(.secondary)
            Chart {
                ForEach(store.week) { day in
                    BarMark(x: .value("Jour", day.date, unit: .day),
                            y: .value("Total", value(day.use)), width: .fixed(22))
                        .foregroundStyle(Color.accent)
                        .cornerRadius(4)
                }
                if limit > 0 {
                    RuleMark(y: .value("Limite", limit))
                        .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                        .foregroundStyle(Color.primary)
                        .annotation(position: .top, alignment: .trailing) {
                            Text("limite \(limit)").font(.caption).foregroundColor(.secondary)
                        }
                }
            }
            .chartYScale(domain: 0...(max(most, limit, 5) * 6 / 5 + 1))
            .chartXAxis {
                AxisMarks(values: .stride(by: .day)) { _ in
                    AxisValueLabel(format: .dateTime.weekday(.narrow), centered: true)
                }
            }
            .frame(height: 180)
            .padding(.top, 10)
        }
    }
}

struct ReplaceView: View {
    private let steps = [
        "Ouvre l’appli Raccourcis, puis l’onglet Automatisation.",
        "Touche +, puis « App ». Choisis YouTube et « Est ouverte ».",
        "Choisis « Exécuter immédiatement ».",
        "Ajoute l’action « Ouvrir les URL » et écris doseyt://youtube."
    ]

    var body: some View {
        Form {
            Section {
                ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                    Label { Text(step) } icon: { Text("\(index + 1)").fontWeight(.semibold) }
                }
                Button("Copier doseyt://youtube") { UIPasteboard.general.string = "doseyt://youtube" }
            } footer: {
                Text("Quand tu toucheras YouTube, ton iPhone ouvrira Dose. Tu peux aussi supprimer l’appli YouTube.")
            }
        }
        .navigationTitle("Remplacer YouTube")
        .navigationBarTitleDisplayMode(.inline)
    }
}
