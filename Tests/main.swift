// The parts of the app that are plain logic, checked in a few seconds on the Mac that builds it:
//   swiftc -swift-version 5 -o /tmp/checks Tests/main.swift <files listed in build-ipa.yml> && /tmp/checks
import Foundation

var failures = 0
func check<T: Equatable>(_ what: String, _ got: T, _ expected: T) {
    if got == expected { return }
    failures += 1
    print("✗ \(what)\n    obtenu  : \(got)\n    attendu : \(expected)")
}

// MARK: What the AI is told

let guideFile = FileManager.default.contents(atPath: "EkoutKompran/AI/guide.json") ?? Data()
check("le guide de l'IA est lisible", AIGuide.read(guideFile) != nil, true)
AIGuide.current = AIGuide.read(guideFile)!
func changed(_ change: (inout [String: Any]) -> Void) -> AIGuide? {
    var content = try! JSONSerialization.jsonObject(with: guideFile) as! [String: Any]
    change(&content)
    return AIGuide.read(try! JSONSerialization.data(withJSONObject: content))
}
check("un guide avec un champ de plus reste lisible", changed { $0["nouveau"] = 1 } != nil, true)
check("un guide coupé est refusé", AIGuide.read(guideFile.prefix(guideFile.count / 2)) == nil, true)
check("un guide sans consigne est refusé", changed { $0["base"] = "" } == nil, true)
check("un guide au motif faux est refusé", changed {
    var models = $0["models"] as! [String: Any]
    models["families"] = ["nemotron-["]
    $0["models"] = models
} == nil, true)
check("la partie est dite au modèle", AIPrompts.notesMessages(part: "texte", index: 2, count: 5)[1].content.contains("la partie 2/5 d'une"), true)
check("chaque document a sa consigne", Set(AIKind.documentKinds.map(AIPrompts.task)).count, AIKind.documentKinds.count)

// MARK: Which model writes

let ultra = "nvidia/nemotron-3-ultra-550b-a55b"
let superModel = "nvidia/nemotron-3.5-super-vl-120b-a12b"
let catalog = [
    "01-ai/yi-large", "google/gemma-3-12b-it", "minimaxai/minimax-m3.1-flash", "meta/llama-3.3-70b-instruct",
    "nvidia/llama-3.1-nemoguard-8b-content-safety", "nvidia/nemotron-3.5-lightning-30b-a3b", "nvidia/nemotron-parse",
    ultra, superModel, "nvidia/nv-embed-v1", "qwen/qwen4-coder-480b", "openai/gpt-oss-120b",
]
let ranked = ModelPicker.candidates(in: catalog)
check("le meilleur d'abord", ranked.first, ultra)
check("puis Super", ranked.dropFirst().first, superModel)
check("ni sécurité, ni vecteurs, ni code", ranked.filter { $0.contains("guard") || $0.contains("embed") || $0.contains("coder") || $0.contains("parse") }, [])
check("aucun doublon", Set(ranked).count, ranked.count)
check("la version la plus récente d'une famille", ModelPicker.candidates(in: [ultra, "nvidia/nemotron-3.5-ultra-600b"]).first, "nvidia/nemotron-3.5-ultra-600b")

check("catalogue illisible : les modèles connus", ModelPicker.order(chosen: "", last: nil, catalog: [], gone: []), ModelPicker.known)
check("un modèle retiré n'est plus demandé", ModelPicker.order(chosen: "", last: nil, catalog: catalog, gone: [ultra]).first, superModel)
check("le dernier qui a répondu passe devant", ModelPicker.order(chosen: "", last: superModel, catalog: catalog, gone: []).first, superModel)
check("un choix fait à la main passe avant tout", ModelPicker.order(chosen: "a/b", last: superModel, catalog: catalog, gone: []).prefix(2), ["a/b", superModel])
check("sauf s'il a été retiré", ModelPicker.order(chosen: ultra, last: nil, catalog: catalog, gone: [ultra]).contains(ultra), false)
check("tous retirés : on redemande", ModelPicker.order(chosen: "", last: nil, catalog: [ultra], gone: [ultra]).isEmpty, false)
check("l'ancien modèle par défaut est reconnu", AIGuide.current.models.retired.contains("mistralai/mistral-large-4-1t-a52b"), true)
check("nom court", ModelPicker.shortName(ultra), "nemotron-3-ultra-550b-a55b")

// MARK: What to do after an error of NVIDIA

let degraded = AIError.http(400, "Function id '87ea0ddc-cff1-4bca-bf8b-3bd98a35ddd0': DEGRADED function cannot be invoked")
let notOpen = AIError.http(404, "Function 'b0fcd392': Not found for account")
let busy = AIError.http(503, "ResourceExhausted: worker local total request limit reached")
check("modèle en panne : un autre", AIError.fate(of: degraded), .another)
check("modèle fermé à ce compte : plus demandé", AIError.fate(of: notOpen), .gone)
check("modèle retiré : plus demandé", AIError.fate(of: AIError.http(410, "")), .gone)
check("NVIDIA occupé : attendre", AIError.fate(of: busy), .busy)
check("aucune réponse : un autre", AIError.fate(of: URLError(.timedOut)), .another)
check("connexion perdue un instant : attendre", AIError.fate(of: URLError(.networkConnectionLost)), .busy)
check("pas de réseau : inutile d'insister", AIError.fate(of: URLError(.notConnectedToInternet)), .hopeless)
check("clé refusée : inutile d'insister", AIError.fate(of: AIError.http(401, "")), .hopeless)
check("texte trop long : à couper, pas un autre modèle", AIError.fate(of: AIError.http(400, "This model's maximum context length is 131072 tokens.")), .hopeless)
check("personne ne répond", AIError.verdict(on: [notOpen, degraded]).localizedDescription, AIError.noModel.localizedDescription)
check("un modèle était seulement occupé", AIError.verdict(on: [notOpen, busy, degraded]).localizedDescription, busy.localizedDescription)
check("tous refusent la clé", AIError.verdict(on: [AIError.http(403, ""), AIError.http(403, "")]).localizedDescription, AIError.http(403, "").localizedDescription)

// MARK: Until when the app opens

var calendar = Calendar(identifier: .gregorian)
calendar.timeZone = TimeZone(identifier: "Europe/Paris")!
func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
    calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
}

let profile = Data([0x30, 0x82, 0x01, 0xFF, 0x00]) + Data("""
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>Name</key><string>Essai</string>
<key>ExpirationDate</key><date>2026-12-31T07:58:12Z</date></dict></plist>
""".utf8) + Data([0xA0, 0x82, 0x00, 0xFF])
check("date lue dans le profil", Signature.expiry(in: profile), ISO8601DateFormatter().date(from: "2026-12-31T07:58:12Z"))
check("profil illisible", Signature.expiry(in: Data("rien".utf8)), nil)
check("profil coupé", Signature.expiry(in: Data("<?xml version".utf8)), nil)

let end = date(31, 9)
check("7 jours : tranquille", Signature.urgency(end, now: date(24, 9)), .calm)
check("2 jours : bientôt", Signature.urgency(end, now: date(29, 9)), .soon)
check("5 heures : maintenant", Signature.urgency(end, now: date(31, 4)), .now)
check("encore 7 jours", Signature.left(end, now: date(24, 9)), "encore 7 jours")
check("encore 1 jour", Signature.left(end, now: date(30, 8)), "encore 1 jour")
check("encore 5 h", Signature.left(end, now: date(31, 3, 30)), "encore 5 h")
check("encore 1 min", Signature.left(end, now: date(31, 9, 10)), "encore 1 min")

check("rappel en journée : inchangé", Signature.daytime(date(30, 14), calendar: calendar), date(30, 14))
check("rappel tard le soir : avancé", Signature.daytime(date(30, 23), calendar: calendar), date(30, 20, 30))
check("rappel la nuit : la veille au soir", Signature.daytime(date(30, 5), calendar: calendar), date(29, 20, 30))

check("signée par Sideloadly : date exacte", Signature.situation(end, byAltStore: false, now: date(24, 9)), .until(end))
check("signée par AltStore : au moins jusque-là", Signature.situation(end, byAltStore: true, now: date(31, 8)), .atLeast(end))
check("ouverte après sa date : renouvelée par AltStore", Signature.situation(end, byAltStore: true, now: date(31, 10)), .renewed)
let start = date(8, 9)
check("AltStore : la veille, puis tous les six jours", Signature.weekly(from: start, count: 3, now: date(2, 9)), [date(7, 9), date(13, 9), date(19, 9)])
check("AltStore : le rappel suivant seulement", Signature.weekly(from: start, count: 2, now: date(14, 9)), [date(19, 9), date(25, 9)])

check("menu : tranquille", Renewal(situation: .until(end), now: date(24, 9)).title, "Installée jusqu'au 31 décembre")
check("menu : ce qui reste", Renewal(situation: .until(end), now: date(24, 9)).left, "Encore 7 jours")
check("menu : bientôt", Renewal(situation: .until(end), now: date(30, 9)).title, "À renouveler avant \(Signature.day(end))")
check("menu : AltStore ne met jamais en rouge", Renewal(situation: .atLeast(end), now: date(31, 8)).urgency, .soon)
check("menu : renouvelée, plus de date", Renewal(situation: .renewed, now: date(31, 10)).left, nil)

// MARK: A newer version

let page = #"{"tag_name":"v57","name":"Mes Applis","body":"Ekout Kompran 1.2 : idées de demandes (#12)\n\n## Nouveau\n- Rien"}"#
check("numéro et nouveautés d'une version", UpdateWatch.release(in: Data(page.utf8)), UpdateWatch.Release(number: 57, news: "Ekout Kompran 1.2 : idées de demandes"))
check("version sans notes", UpdateWatch.release(in: Data(#"{"tag_name":"v58","body":null}"#.utf8)), UpdateWatch.Release(number: 58, news: ""))
check("réponse sans version", UpdateWatch.release(in: Data(#"{"message":"Not Found"}"#.utf8)), nil)

// MARK: Search in the recordings

func recording(_ title: String, _ lines: [String]) -> RecordingSession {
    var session = RecordingSession(title: title, liveLocale: "fr-FR")
    session.liveSegments = lines.enumerated().map { TranscriptSegment(start: Double($0.offset * 10), end: Double($0.offset * 10 + 9), text: $0.element) }
    return session
}
let meeting = recording("Réunion d'équipe", ["Bonjour à tous.", "On parle du budget de l'été.", "Le Budget est validé."])
let course = recording("Cours d'histoire", ["La révolution commence.", "Le roi convoque les états généraux."])
let all = [meeting, course]
check("sans accent ni majuscule", SessionSearch.find("reunion", in: all).map(\.id), [meeting.id])
check("dans ce qui est dit", SessionSearch.find("états généraux", in: all).first?.time, 10)
check("un mot du titre, un mot prononcé", SessionSearch.find("équipe budget", in: all).first?.excerpt, "On parle du budget de l'été.")
check("le titre seul : pas d'extrait", SessionSearch.find("histoire", in: all).first?.excerpt, nil)
check("tous les mots sont demandés", SessionSearch.find("budget révolution", in: all).count, 0)
check("rien de tapé", SessionSearch.find("  ", in: all).count, 0)
check("passages d'une transcription", SessionSearch.filter(meeting.liveSegments, for: "budget").map(\.start), [10, 20])
check("les deux mots ensemble d'abord", SessionSearch.filter(meeting.liveSegments, for: "budget validé").map(\.start), [20])
check("mots éloignés : chacun", SessionSearch.filter(meeting.liveSegments, for: "bonjour validé").map(\.start), [0, 20])
check("recherche vide : tout", SessionSearch.filter(meeting.liveSegments, for: "").count, 3)
let long = String(repeating: "Un début qui n'en finit pas. ", count: 12) + "Voici enfin le trésor caché. " + String(repeating: "Et la suite. ", count: 20)
let cut = SessionSearch.excerpt(long, around: ["tresor"])
check("extrait court", cut.count <= 142, true)
check("extrait autour du mot", cut.contains("trésor"), true)
check("extrait coupé des deux côtés", cut.hasPrefix("…") && cut.hasSuffix("…"), true)
let bold = SessionSearch.highlighted("Le Budget, le budget.", "budget")
check("mots en gras", bold.runs.filter { $0.inlinePresentationIntent == .stronglyEmphasized }.count, 2)

// MARK: The recordings, month by month

func made(_ year: Int, _ month: Int, _ day: Int) -> RecordingSession {
    RecordingSession(title: "\(day)", createdAt: calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!, liveLocale: "fr-FR")
}
let months = RecordingMonth.group(
    [made(2026, 12, 25), made(2026, 12, 2), made(2026, 8, 30), made(2025, 12, 31)], now: date(25, 12), calendar: calendar)
check("un titre par mois, l'année si c'en est une autre", months.map(\.title), ["Décembre", "Août", "Décembre 2025"])
check("dans l'ordre", months.map { $0.sessions.map(\.title) }, [["25", "2"], ["30"], ["31"]])
check("aucun enregistrement", RecordingMonth.group([]).count, 0)

// MARK: The text as a conversation

var talk = recording("Entretien", [])
talk.preciseSegments = [
    TranscriptSegment(start: 0, end: 9, text: "Bonjour.", speaker: "S1"),
    TranscriptSegment(start: 10, end: 19, text: "On commence.", speaker: "S1"),
    TranscriptSegment(start: 20, end: 29, text: "Oui, bonjour.", speaker: "S2"),
    TranscriptSegment(start: 30, end: 39, text: "Très bien.", speaker: "S1"),
]
talk.speakerNames = ["S1": "Camille"]
let lines = TranscriptLine.build(talk.preciseSegments!, of: talk)
check("la voix est nommée quand elle change", lines.map(\.startsTurn), [true, false, true, true])
check("avec son nom", lines.map(\.speaker), ["Camille", "Camille", "Intervenant 2", "Camille"])
check("passages trouvés : chacun dit qui parle", TranscriptLine.build(talk.preciseSegments!, of: talk, query: "bonjour").map(\.startsTurn), [true, true])
check("une seule voix : pas de nom", TranscriptLine.build(Array(talk.preciseSegments!.prefix(2)), of: talk).map(\.speaker), [nil, nil])
check("passage entendu", TranscriptLine.heard(at: 25, in: lines), talk.preciseSegments![2].id)
check("avant le premier mot", TranscriptLine.heard(at: -1, in: lines), nil)
check("initiales", ["Camille", "Intervenant 2", "élodie martin", "  "].map(RecordingSession.initial), ["C", "2", "É", "?"])

// MARK: What the AI writes

let written = MarkdownBlock.parse("""
## À faire
- [ ] Affiches
- [x] Budget
| Qui | Quoi | Quand |
|---|:---:|---|
| Camille | Planning \\| vacances | vendredi |
| Sam | Compte rendu |
Fin.
```
code | brut
```
""")
check("texte en blocs", written, [
    .heading(2, "À faire"), .bullet(0, "☐ Affiches"), .bullet(0, "☑ Budget"),
    .table(["Qui", "Quoi", "Quand"], [["Camille", "Planning | vacances", "vendredi"], ["Sam", "Compte rendu", ""]]),
    .paragraph("Fin."), .code("code | brut"),
])
check("une barre dans une phrase n'est pas un tableau", MarkdownBlock.parse("| seul"), [.paragraph("| seul")])
check("bloc de code pas encore fermé (texte en train d'arriver)", MarkdownBlock.parse("```\nabc"), [.code("abc")])

// MARK: Older files stay readable

let old = #"{"id":"7B2D8E1C-5C52-4F0B-9C0B-0A1B2C3D4E5F","title":"Ancien","createdAt":"2026-11-02T10:00:00Z","state":"ready","liveSegments":[]}"#
let decoder = JSONDecoder()
decoder.dateDecodingStrategy = .iso8601
check("un ancien enregistrement s'ouvre", (try? decoder.decode(RecordingSession.self, from: Data(old.utf8)))?.title, "Ancien")

if failures > 0 {
    print("\(failures) vérification(s) en échec")
    exit(1)
}
print("Tout est bon.")
