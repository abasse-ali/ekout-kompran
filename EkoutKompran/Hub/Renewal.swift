import Foundation

/// Until when the app opens, and what to do before that, in the words of the menu.
struct Renewal: Equatable {
    let situation: Signature.Situation
    var now = Date()

    /// Nil when the app was signed another way: nothing to renew.
    static var current: Renewal? {
        Signature.end.map { Renewal(situation: Signature.situation($0, byAltStore: Signature.byAltStore)) }
    }

    /// Never "now" with AltStore: it may have renewed the app without the app knowing.
    var urgency: Signature.Urgency {
        switch situation {
        case .until(let end): Signature.urgency(end, now: now)
        case .atLeast(let end): Signature.urgency(end, now: now) == .calm ? .calm : .soon
        case .renewed: .calm
        }
    }

    var title: String {
        switch situation {
        case .until(let end):
            urgency == .calm ? "Installée jusqu'au \(Signature.date(end))" : "À renouveler avant \(Signature.day(end))"
        case .atLeast(let end):
            urgency == .calm ? "Installée jusqu'au \(Signature.date(end)) au moins" : "À vérifier avant \(Signature.day(end))"
        case .renewed:
            "Renouvelée par AltStore"
        }
    }

    /// "Encore 6 jours"
    var left: String? {
        switch situation {
        case .until(let end), .atLeast(let end): Self.sentence(Signature.left(end, now: now))
        case .renewed: nil
        }
    }

    /// The day and the hour.
    var exactly: String? {
        switch situation {
        case .until(let end), .atLeast(let end): Self.sentence(Signature.day(end))
        case .renewed: nil
        }
    }

    var advice: String {
        switch situation {
        case .until where urgency == .calm:
            "Le PC la renouvelle tout seul quand il est allumé, Sideloadly lancé, avec l'iPhone branché ou sur le même Wi-Fi."
        case .until:
            "Branche l'iPhone au PC allumé, Sideloadly lancé : elle se renouvelle toute seule. Tes enregistrements et tes chapitres sont gardés, même après cette date : ne supprime pas l'app."
        case .atLeast where urgency == .calm:
            "AltStore la renouvelle sans PC. La date exacte est dans AltStore, page My Apps."
        case .atLeast:
            "Dans AltStore, page My Apps, touche Refresh All, avec le Wi-Fi et LocalDevVPN. Si AltStore l'a déjà renouvelée, la date y est plus lointaine. Ne supprime pas l'app."
        case .renewed:
            "La date exacte est dans AltStore, page My Apps. Pour la repousser : Refresh All, avec le Wi-Fi et LocalDevVPN."
        }
    }

    private static func sentence(_ text: String) -> String { text.prefix(1).uppercased() + text.dropFirst() }
}
