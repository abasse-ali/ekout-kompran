import Foundation

struct AISource: Sendable {
    var text: String
    var isNotes: Bool
}

enum AIPrompts {
    /// Up to this many characters, the whole transcript goes in one request (~35 000 tokens).
    static let directLimit = 120_000
    /// Size of each part when a transcript is too long.
    static let chunkSize = 50_000

    static let base = """
    Tu es un assistant expert en prise de notes. On te donne la transcription automatique d'un enregistrement \
    (cours, conférence, réunion ou entretien), en français et/ou en anglais. La reconnaissance vocale peut contenir \
    des erreurs (mots mal reconnus, ponctuation approximative) : corrige-les grâce au contexte, sans jamais inventer \
    d'information absente de l'enregistrement. Les repères [hh:mm:ss] indiquent le moment dans l'enregistrement.
    Réponds en français, en Markdown simple (titres ##, listes à puces, **gras**), sans préambule ni conclusion inutile.
    """

    static func task(_ kind: AIKind) -> String {
        switch kind {
        case .summary:
            return """
            Rédige un résumé de cet enregistrement :
            1. Un paragraphe de synthèse (5 à 8 phrases) qui dit de quoi il s'agit et ce qu'il faut en retenir.
            2. ## Points clés : les idées principales, dans l'ordre, en liste à puces.
            3. ## À retenir : chiffres, dates, noms, définitions et références importants (omets la section s'il n'y en a pas).
            """
        case .report:
            return """
            Rédige un compte rendu structuré de cet enregistrement :
            ## Contexte (objet, participants si identifiables, date si mentionnée)
            ## Sujets abordés (un sous-titre ### par sujet, avec les points discutés et les arguments)
            ## Décisions
            ## Actions à mener (liste : action — responsable — échéance, quand ils sont mentionnés)
            ## Questions en suspens
            Écris « Aucune » sous une section vide.
            """
        case .studySheet:
            return """
            Rédige une fiche de révision complète de ce cours :
            ## Plan du cours
            ## Notions et définitions (le terme en **gras**, puis sa définition)
            ## Points essentiels à retenir
            ## Exemples et cas cités
            ## Questions d'auto-évaluation (8 à 12 questions numérotées)
            ## Corrigé (les réponses, numérotées pareil)
            """
        case .answer:
            return ""
        }
    }

    static let chatRules = """
    Tu réponds aux demandes de l'utilisateur à propos de cet enregistrement. Appuie-toi uniquement sur son contenu ; \
    si une information n'y figure pas, dis-le clairement. Tu peux aussi rédiger à partir du contenu (e-mail, article, \
    plan, liste de tâches…) quand on te le demande. Cite les repères [hh:mm:ss] utiles.
    """

    static func material(_ source: AISource) -> String {
        source.isNotes
            ? "NOTES DÉTAILLÉES (prises sur l'intégralité de l'enregistrement, partie par partie) :\n\n\(source.text)"
            : "TRANSCRIPTION :\n\n\(source.text)"
    }

    static func documentMessages(kind: AIKind, source: AISource, title: String) -> [AIChatMessage] {
        [
            AIChatMessage(role: "system", content: base),
            AIChatMessage(role: "user", content: "\(task(kind))\n\nEnregistrement : « \(title) »\n\n\(material(source))"),
        ]
    }

    static func chatMessages(source: AISource, title: String, chat: [AIChatMessage]) -> [AIChatMessage] {
        var history = Array(chat.suffix(12))
        while let first = history.first, !first.isUser { history.removeFirst() }
        let system = "\(base)\n\n\(chatRules)\n\nEnregistrement : « \(title) »\n\n\(material(source))"
        return [AIChatMessage(role: "system", content: system)] + history.map {
            AIChatMessage(role: $0.role, content: $0.content)
        }
    }

    static func notesMessages(part: String, index: Int, count: Int) -> [AIChatMessage] {
        [
            AIChatMessage(role: "system", content: base),
            AIChatMessage(role: "user", content: """
            Voici la partie \(index)/\(count) d'une longue transcription. Prends des notes détaillées et fidèles : \
            idées, arguments, définitions, exemples, chiffres, noms, décisions, actions, questions. Garde l'ordre et \
            les repères [hh:mm:ss]. Ne résume pas trop : ces notes serviront à rédiger le document final.

            TRANSCRIPTION (partie \(index)/\(count)) :

            \(part)
            """),
        ]
    }

    /// Cuts a long transcript into parts, at line breaks.
    static func split(_ text: String, size: Int) -> [String] {
        var parts: [String] = []
        var current = ""
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            if current.count + line.count + 1 > size, !current.isEmpty {
                parts.append(current)
                current = ""
            }
            current += line + "\n"
        }
        if !current.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { parts.append(current) }
        return parts
    }

    /// Stable fingerprint of a transcript (to reuse notes already taken on it).
    static func fingerprint(_ text: String) -> String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01B3
        }
        return String(hash, radix: 16) + "-\(text.count)"
    }
}

enum AIText {
    /// Removes the reasoning some models write between <think> tags.
    static func clean(_ raw: String) -> String {
        var text = raw
        while let open = text.range(of: "<think>") {
            if let close = text.range(of: "</think>", range: open.upperBound..<text.endIndex) {
                text.removeSubrange(open.lowerBound..<close.upperBound)
            } else {
                text.removeSubrange(open.lowerBound..<text.endIndex)
            }
        }
        if let close = text.range(of: "</think>") {
            text = String(text[close.upperBound...])
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
