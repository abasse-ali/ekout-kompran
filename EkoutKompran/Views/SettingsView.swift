import SwiftUI

struct SettingsView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(PreciseEngine.self) private var precise
    @Environment(SessionStore.self) private var store
    @Environment(ModelRouter.self) private var router
    @Environment(\.dismiss) private var dismiss

    @State private var loadingModels = false
    @State private var modelsError: String?
    @State private var testing = false
    @State private var testResult: String?
    @State private var preparingLanguages = false
    @State private var languagesResult: String?
    @State private var storage: Int64 = 0

    private var modelChoices: [String] {
        // The ones that write well first, then the rest of the catalog.
        let best = settings.cachedModels.isEmpty ? ModelPicker.known : ModelPicker.candidates(in: settings.cachedModels)
        var list = best + settings.cachedModels.filter { !best.contains($0) }
        let chosen = settings.aiModel
        if !chosen.isEmpty, !list.contains(chosen) { list.insert(chosen, at: 0) }
        return list
    }

    var body: some View {
        @Bindable var settings = settings
        NavigationStack {
            Form {
                // MARK: AI
                Section {
                    SecureField("nvapi-…", text: $settings.apiKey)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.body.monospaced())
                    Link(destination: URL(string: "https://build.nvidia.com")!) {
                        Label("Obtenir une clé gratuite sur build.nvidia.com", systemImage: "arrow.up.right.square")
                    }
                } header: {
                    Text("Clé API NVIDIA")
                } footer: {
                    Text("Stockée dans le trousseau de l'iPhone. Seul le texte de la transcription est envoyé à NVIDIA, jamais l'audio.")
                }

                Section {
                    Picker("Modèle", selection: $settings.aiModel) {
                        Text("Automatique").tag(ModelPicker.automatic)
                        ForEach(modelChoices, id: \.self) { id in
                            Text(id).tag(id)
                        }
                    }
                    .pickerStyle(.navigationLink)
                    if settings.aiModel.isEmpty {
                        LabeledContent("En ce moment", value: ModelPicker.shortName(router.next))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    TextField("Identifiant d'un autre modèle", text: $settings.aiModel)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.footnote.monospaced())
                    Button {
                        Task { await refreshModels() }
                    } label: {
                        HStack {
                            Text("Actualiser la liste des modèles")
                            if loadingModels { Spacer(); ProgressView() }
                        }
                    }
                    .disabled(loadingModels)
                    Button {
                        Task { await testModel() }
                    } label: {
                        HStack {
                            Text("Tester le modèle")
                            if testing { Spacer(); ProgressView() }
                        }
                    }
                    .disabled(testing || !settings.hasAPIKey)
                    if let modelsError {
                        Text(modelsError).font(.caption).foregroundStyle(.red)
                    }
                    if let testResult {
                        Text(testResult).font(.caption).foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Modèle d'IA")
                } footer: {
                    Text("« Automatique » (conseillé) prend le meilleur modèle gratuit du moment, et passe tout seul au suivant quand NVIDIA en retire un ou qu'il ne répond pas. L'ordre des modèles et les consignes données à l'IA se mettent à jour sans réinstaller l'app.")
                }

                // MARK: Titles
                Section {
                    Toggle("Titres automatiques selon le contenu", isOn: $settings.autoTitle)
                    Toggle("Résumé automatique", isOn: $settings.autoSummary)
                        .disabled(!settings.hasAPIKey)
                } footer: {
                    Text("Titre : dit de quoi parle l'enregistrement, rédigé par l'IA si une clé NVIDIA est configurée, sinon tiré des mots-clés. Un titre que tu modifies n'est jamais remplacé.\nRésumé : écrit dès que la transcription précise est terminée. Le texte de chaque enregistrement est alors envoyé à NVIDIA sans que tu le demandes.")
                }

                // MARK: Live
                Section {
                    Picker("Langue au démarrage", selection: $settings.liveLocaleID) {
                        ForEach(LiveLanguage.all) { language in
                            Text(language.label).tag(language.id)
                        }
                    }
                    Toggle("Garder l'écran allumé", isOn: $settings.keepScreenOn)
                    VStack(alignment: .leading) {
                        Text("Taille du texte : \(Int(settings.textScale * 100)) %")
                        Slider(value: $settings.textScale, in: 0.8...2.0, step: 0.1)
                    }
                    Button {
                        Task { await prepareLanguages() }
                    } label: {
                        HStack {
                            Text("Installer le français et l'anglais hors ligne")
                            if preparingLanguages { Spacer(); ProgressView() }
                        }
                    }
                    .disabled(preparingLanguages)
                    if let languagesResult {
                        Text(languagesResult).font(.caption).foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Transcription en direct")
                } footer: {
                    Text("Faite par l'iPhone, sans internet. Pendant l'enregistrement, le bouton 🌐 passe du français à l'anglais. L'enregistrement continue écran verrouillé.")
                }

                // MARK: Precise
                Section {
                    Picker("Modèle", selection: $settings.preciseModel) {
                        ForEach(PreciseModelChoice.allCases) { choice in
                            Text(choice.label).tag(choice)
                        }
                    }
                    .pickerStyle(.navigationLink)
                    Toggle("Lancer après chaque enregistrement", isOn: $settings.autoPrecise)
                    Toggle("Identifier les intervenants", isOn: $settings.diarization)
                    Toggle("Compresser l'audio ensuite (÷8)", isOn: $settings.compressAudio)
                    if let download = precise.download {
                        ProgressView(value: download.fraction) {
                            Text(download.label).font(.caption)
                        }
                    } else {
                        Button {
                            Task { await precise.prepareModels() }
                        } label: {
                            Label(settings.preciseModelsReady ? "Vérifier / mettre à jour les modèles" : "Télécharger les modèles (Wi-Fi conseillé)",
                                  systemImage: settings.preciseModelsReady ? "checkmark.circle" : "arrow.down.circle")
                        }
                        .disabled(precise.current != nil)
                    }
                    if let error = precise.downloadError {
                        Text(error).font(.caption).foregroundStyle(.red)
                    }
                } header: {
                    Text("Transcription précise (sur l'iPhone)")
                } footer: {
                    Text("Après l'enregistrement, Parakeet (NVIDIA) retranscrit tout l'audio sur l'iPhone, sans internet : français, anglais et mélange des deux. Si l'app se ferme pendant le traitement sur un ancien iPhone, choisis Parakeet Redux.")
                }

                // MARK: Storage
                Section("Stockage") {
                    LabeledContent("Enregistrements", value: "\(store.sessions.count)")
                    LabeledContent("Espace utilisé", value: Fmt.bytes(storage))
                    if let free = Storage.free {
                        LabeledContent("Libre sur l'iPhone", value: Fmt.bytes(free))
                    }
                    Text("Tout est dans l'app Fichiers > Sur mon iPhone > Mes Applis > Sessions. Pour en garder une sauvegarde, copie ce dossier ailleurs (iCloud Drive, PC) ; remis au même endroit, tout revient à l'ouverture suivante de l'app.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Réglages")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("OK") { dismiss() }
                }
            }
            .task {
                storage = store.storageUsed()
                if settings.cachedModels.isEmpty || Date().timeIntervalSince(settings.modelsReadAt) > 86_400 { await refreshModels() }
            }
        }
    }

    private func refreshModels() async {
        loadingModels = true
        modelsError = nil
        if let error = await router.refreshCatalog() {
            modelsError = "Liste indisponible : \(error.localizedDescription)"
        }
        loadingModels = false
    }

    private func testModel() async {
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
            testResult = "✓ \(answer.output) (\(String(format: "%.1f", seconds)) s, \(ModelPicker.shortName(answer.model)))"
        } catch {
            testResult = "✗ \(error.localizedDescription)"
        }
        testing = false
    }

    private func prepareLanguages() async {
        preparingLanguages = true
        languagesResult = nil
        let outcome = await LiveTranscriber.prepare(localeIDs: ["fr-FR", "en-US"])
        languagesResult = outcome
            .sorted { $0.key < $1.key }
            .map { "\(LiveLanguage.named($0.key).label) : \($0.value ? "prêt" : "indisponible")" }
            .joined(separator: " · ")
        preparingLanguages = false
    }
}
