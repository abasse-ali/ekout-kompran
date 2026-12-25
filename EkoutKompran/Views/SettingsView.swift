import SwiftUI

/// The pages of the settings; some places of the app open straight on one of them.
enum SettingsPage: String, Identifiable {
    case all, ai, writing, live, precise, storage
    var id: String { rawValue }
}

struct SettingsView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(PreciseEngine.self) private var precise
    @Environment(SessionStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var path: [SettingsPage]

    init(page: SettingsPage = .all) {
        _path = State(initialValue: page == .all ? [] : [page])
    }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                Section {
                    row(.ai, "Intelligence artificielle", "brain", ai)
                    row(.writing, "Titres et résumés", "text.alignleft", writing)
                }
                Section {
                    row(.live, "Texte en direct", "captions.bubble", LiveLanguage.named(settings.liveLocaleID).label)
                    row(.precise, "Transcription précise", "waveform", transcription)
                }
                Section {
                    row(.storage, "Stockage", "internaldrive", "\(store.sessions.count) enregistrement\(store.sessions.count > 1 ? "s" : "")")
                } footer: {
                    Text(UpdateWatch.name)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 8)
                }
            }
            .listSectionSpacing(20)
            .navigationTitle("Réglages")
            .modifier(Closable(close: dismiss))
            .navigationDestination(for: SettingsPage.self) { page in
                Group {
                    switch page {
                    case .all: EmptyView()
                    case .ai: AISettings()
                    case .writing: WritingSettings()
                    case .live: LiveSettings()
                    case .precise: PreciseSettings()
                    case .storage: StorageSettings()
                    }
                }
                .navigationBarTitleDisplayMode(.inline)
                .modifier(Closable(close: dismiss))
            }
        }
        .tint(.accentColor)
    }

    private var ai: String {
        !settings.hasAPIKey ? "Clé à ajouter" : settings.aiModel.isEmpty ? "Automatique" : ModelPicker.shortName(settings.aiModel)
    }

    private var writing: String {
        switch (settings.autoTitle, settings.autoSummary) {
        case (true, true): "Automatiques"
        case (true, false): "Titres"
        case (false, true): "Résumés"
        case (false, false): "Non"
        }
    }

    private var transcription: String {
        if let download = precise.download { return "\(Int(download.fraction * 100)) %" }
        return settings.preciseModelsReady ? settings.preciseModel.shortName : "À télécharger"
    }

    private func row(_ page: SettingsPage, _ title: LocalizedStringKey, _ icon: String, _ value: String) -> some View {
        NavigationLink(value: page) {
            LabeledContent {
                Text(value).lineLimit(1)
            } label: {
                Label {
                    Text(title)
                } icon: {
                    Image(systemName: icon).foregroundStyle(.tint)
                }
            }
        }
    }

    /// Every page can close the settings at once.
    private struct Closable: ViewModifier {
        let close: DismissAction

        func body(content: Content) -> some View {
            content.toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Fermer", systemImage: "xmark") { close() }
                        .tint(.primary)
                }
            }
        }
    }
}

/// A button that shows it is working.
private struct WorkButton: View {
    let title: LocalizedStringKey
    let isWorking: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                Text(title)
                if isWorking {
                    Spacer()
                    ProgressView()
                }
            }
        }
        .disabled(isWorking)
    }
}

// MARK: - AI

private struct AISettings: View {
    @Environment(AppSettings.self) private var settings
    @Environment(ModelRouter.self) private var router

    @State private var loading = false
    @State private var catalogError: String?
    @State private var testing = false
    @State private var testResult: String?
    @State private var otherModel = ""

    private var choices: [String] {
        // The ones that write well first, then the rest of the catalog.
        let best = settings.cachedModels.isEmpty ? ModelPicker.known : ModelPicker.candidates(in: settings.cachedModels)
        var list = best + settings.cachedModels.filter { !best.contains($0) }
        let chosen = settings.aiModel
        if !chosen.isEmpty, !list.contains(chosen) { list.insert(chosen, at: 0) }
        return list
    }

    var body: some View {
        @Bindable var settings = settings
        Form {
            Section {
                SecureField("nvapi-…", text: $settings.apiKey)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.body.monospaced())
                Link(destination: URL(string: "https://build.nvidia.com")!) {
                    Label("Créer une clé gratuite", systemImage: "arrow.up.right")
                }
                WorkButton(title: "Tester", isWorking: testing) { Task { await test() } }
                    .disabled(!settings.hasAPIKey)
                if let testResult {
                    Text(testResult).font(.footnote).foregroundStyle(.secondary)
                }
            } header: {
                Text("Clé API NVIDIA")
            } footer: {
                Text("Gardée dans le trousseau de l'iPhone. Seul le texte part chez NVIDIA, jamais l'audio.")
            }

            Section {
                Picker("Modèle", selection: $settings.aiModel) {
                    Text("Automatique").tag(ModelPicker.automatic)
                    ForEach(choices, id: \.self) { id in
                        Text(id).tag(id)
                    }
                }
                .pickerStyle(.navigationLink)
                if settings.aiModel.isEmpty {
                    LabeledContent("En ce moment", value: ModelPicker.shortName(router.next))
                        .font(.subheadline)
                }
                // Taken once it is whole: half a name is no model.
                TextField("Nom d'un autre modèle", text: $otherModel)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                    .onSubmit {
                        let name = otherModel.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !name.isEmpty { settings.aiModel = name }
                        otherModel = ""
                    }
                WorkButton(title: "Actualiser la liste", isWorking: loading) { Task { await refresh() } }
                if let catalogError {
                    TroubleLabel(text: catalogError)
                }
            } header: {
                Text("Modèle")
            } footer: {
                Text("« Automatique » prend le meilleur modèle gratuit du moment, et passe au suivant quand NVIDIA en retire un ou qu'il ne répond pas. L'ordre des modèles et les consignes de l'IA se mettent à jour sans réinstaller l'app.")
            }
        }
        .navigationTitle("Intelligence artificielle")
        .task {
            if settings.cachedModels.isEmpty || Date().timeIntervalSince(settings.modelsReadAt) > 86_400 { await refresh() }
        }
    }

    private func refresh() async {
        loading = true
        catalogError = nil
        if let error = await router.refreshCatalog() {
            catalogError = "Liste indisponible : \(error.localizedDescription)"
        }
        loading = false
    }

    private func test() async {
        testing = true
        testResult = "Question envoyée à NVIDIA…"
        let start = Date()
        do {
            let answer = try await router.run(patience: [3], report: { testResult = $0 }) { client in
                var raw = ""
                for try await event in client.stream(
                    messages: [AIChatMessage(role: "user", content: "Réponds seulement : « Prêt ! »")], maxTokens: 512) {
                    if case .content(let piece) = event { raw += piece }
                }
                let text = AIText.clean(raw)
                guard !text.isEmpty else { throw AIError.empty }
                return text
            }
            let seconds = Date().timeIntervalSince(start)
            testResult = "✓ \(answer.output) (\(seconds.formatted(.number.precision(.fractionLength(1)).locale(Locale(identifier: "fr_FR")))) s, \(ModelPicker.shortName(answer.model)))"
        } catch {
            testResult = "✗ \(error.localizedDescription)"
        }
        testing = false
    }
}

// MARK: - Titles and summaries

private struct WritingSettings: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        @Bindable var settings = settings
        Form {
            Section {
                Toggle("Titres automatiques", isOn: $settings.autoTitle)
            } footer: {
                Text("Dit de quoi parle l'enregistrement : écrit par l'IA si une clé NVIDIA est là, sinon tiré des mots-clés. Un titre que tu modifies n'est jamais remplacé.")
            }
            Section {
                Toggle("Résumés automatiques", isOn: $settings.autoSummary)
                    .disabled(!settings.hasAPIKey)
            } footer: {
                Text(settings.hasAPIKey
                     ? "Écrits dès que la transcription précise est terminée. Le texte de chaque enregistrement part alors chez NVIDIA sans que tu le demandes."
                     : "Il faut d'abord une clé NVIDIA : Réglages › Intelligence artificielle.")
            }
        }
        .navigationTitle("Titres et résumés")
    }
}

// MARK: - Live text

private struct LiveSettings: View {
    @Environment(AppSettings.self) private var settings
    @State private var preparing = false
    @State private var prepared: String?

    var body: some View {
        @Bindable var settings = settings
        Form {
            Section {
                Picker("Langue au démarrage", selection: $settings.liveLocaleID) {
                    ForEach(LiveLanguage.all) { language in
                        Text(language.label).tag(language.id)
                    }
                }
                Toggle("Garder l'écran allumé", isOn: $settings.keepScreenOn)
            } footer: {
                Text("Pendant l'enregistrement, le bouton de la langue passe du français à l'anglais. L'enregistrement continue écran verrouillé.")
            }
            Section("Taille du texte") {
                Text("Bonjour à tous, on commence.")
                    .font(.system(size: 17 * settings.textScale))
                Slider(value: $settings.textScale, in: 0.8...2.0, step: 0.1) {
                    Text("Taille du texte")
                } minimumValueLabel: {
                    Image(systemName: "textformat.size.smaller")
                } maximumValueLabel: {
                    Image(systemName: "textformat.size.larger")
                }
                .foregroundStyle(.secondary)
            }
            Section {
                WorkButton(title: "Installer le français et l'anglais", isWorking: preparing) { Task { await prepare() } }
                if let prepared {
                    Text(prepared).font(.footnote).foregroundStyle(.secondary)
                }
            } footer: {
                Text("Le texte en direct est écrit par l'iPhone lui-même, sans internet une fois les langues installées.")
            }
        }
        .navigationTitle("Texte en direct")
    }

    private func prepare() async {
        preparing = true
        prepared = nil
        let outcome = await LiveTranscriber.prepare(localeIDs: ["fr-FR", "en-US"])
        prepared = outcome
            .sorted { $0.key < $1.key }
            .map { "\(LiveLanguage.named($0.key).label) : \($0.value ? "prêt" : "indisponible")" }
            .joined(separator: " · ")
        preparing = false
    }
}

// MARK: - Precise transcription

private struct PreciseSettings: View {
    @Environment(AppSettings.self) private var settings
    @Environment(PreciseEngine.self) private var precise

    var body: some View {
        @Bindable var settings = settings
        Form {
            Section {
                if let download = precise.download {
                    ProgressLine(title: download.label, value: download.fraction)
                } else {
                    Button {
                        Task { await precise.prepareModels() }
                    } label: {
                        Label(
                            settings.preciseModelsReady ? "Vérifier les modèles" : "Télécharger les modèles",
                            systemImage: settings.preciseModelsReady ? "checkmark.circle" : "arrow.down.circle")
                    }
                    .disabled(precise.current != nil)
                }
                if let error = precise.downloadError {
                    TroubleLabel(text: error)
                }
            } footer: {
                Text("Après l'enregistrement, Parakeet réécoute tout sur l'iPhone, sans internet : français, anglais et mélange des deux. À télécharger une fois, en Wi-Fi.")
            }
            Section {
                Picker("Modèle", selection: $settings.preciseModel) {
                    ForEach(PreciseModelChoice.allCases) { choice in
                        Text(choice.label).tag(choice)
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } header: {
                Text("Modèle")
            } footer: {
                Text("Si l'app se ferme pendant la transcription, prends le modèle léger.")
            }
            Section {
                Toggle("Après chaque enregistrement", isOn: $settings.autoPrecise)
                Toggle("Distinguer les voix", isOn: $settings.diarization)
                Toggle("Alléger l'audio ensuite", isOn: $settings.compressAudio)
            } footer: {
                Text("Allégé, l'audio prend 8 fois moins de place.")
            }
        }
        .navigationTitle("Transcription précise")
    }
}

// MARK: - Storage

private struct StorageSettings: View {
    @Environment(SessionStore.self) private var store
    @State private var used: Int64?

    var body: some View {
        Form {
            Section {
                LabeledContent("Enregistrements", value: "\(store.sessions.count)")
                LabeledContent("Place prise", value: used.map(Fmt.bytes) ?? "…")
                if let free = Storage.free {
                    LabeledContent("Libre sur l'iPhone", value: Fmt.bytes(free))
                }
            } footer: {
                Text("Tout est dans l'app Fichiers › Sur mon iPhone › Mes Applis › Sessions. Pour en garder une sauvegarde, copie ce dossier ailleurs (iCloud Drive, PC). Remis au même endroit, tout revient à l'ouverture suivante de l'app.")
            }
        }
        .navigationTitle("Stockage")
        .task { used = store.storageUsed() }
    }
}
