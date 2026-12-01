import SwiftUI

struct SettingsView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(PreciseEngine.self) private var precise
    @Environment(SessionStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var loadingModels = false
    @State private var modelsError: String?
    @State private var testing = false
    @State private var testResult: String?
    @State private var preparingLanguages = false
    @State private var languagesResult: String?
    @State private var storage: Int64 = 0

    private var modelChoices: [String] {
        var list = settings.cachedModels
        if list.isEmpty { list = [AppSettings.defaultModel, "nvidia/nemotron-3.5-lightning-30b-a3b", "moonshotai/kimi-k3.1-pro"] }
        if !list.contains(settings.aiModel) { list.insert(settings.aiModel, at: 0) }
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
                        ForEach(modelChoices, id: \.self) { id in
                            Text(id).tag(id)
                        }
                    }
                    .pickerStyle(.navigationLink)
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
                    Text("Par défaut : Mistral Large (excellent en français). Si un modèle ne répond plus, choisis-en un autre dans la liste.")
                }

                // MARK: Titles
                Section {
                    Toggle("Titres automatiques selon le contenu", isOn: $settings.autoTitle)
                } footer: {
                    Text("Chaque enregistrement ou fichier importé reçoit un titre qui dit de quoi il parle : rédigé par le modèle d'IA si une clé NVIDIA est configurée, sinon tiré des mots-clés. Un titre que tu modifies toi-même n'est jamais remplacé.")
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
                    Text("L'audio est aussi accessible dans l'app Fichiers > Sur mon iPhone > Ekout Kompran.")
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
                if settings.cachedModels.isEmpty { await refreshModels() }
            }
        }
    }

    private func refreshModels() async {
        loadingModels = true
        modelsError = nil
        do {
            let list = try await NvidiaClient.listModels(apiKey: settings.apiKey.trimmingCharacters(in: .whitespacesAndNewlines))
            if !list.isEmpty { settings.cachedModels = list }
        } catch {
            modelsError = "Liste indisponible : \(error.localizedDescription)"
        }
        loadingModels = false
    }

    private func testModel() async {
        testing = true
        testResult = nil
        let client = NvidiaClient(
            apiKey: settings.apiKey.trimmingCharacters(in: .whitespacesAndNewlines),
            model: settings.aiModel.trimmingCharacters(in: .whitespacesAndNewlines))
        let start = Date()
        do {
            var raw = ""
            for try await event in client.stream(
                messages: [AIChatMessage(role: "user", content: "Réponds seulement : « Prêt ! »")], maxTokens: 512) {
                if case .content(let piece) = event { raw += piece }
            }
            let answer = AIText.clean(raw)
            let seconds = Date().timeIntervalSince(start)
            testResult = "✓ \(answer.isEmpty ? "Réponse vide" : answer) (\(String(format: "%.1f", seconds)) s)"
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
