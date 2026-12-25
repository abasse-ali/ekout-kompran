import Foundation

extension Signature {
    private static let reminders = ["signature-2-days", "signature-1-day", "signature-3-hours"]

    /// Replaces the reminders by those of the present signature. They stay true if the app was signed
    /// again by itself meanwhile without being opened: iOS cannot tell them.
    static func planReminders() {
        Notifier.cancel(reminders)
        guard let end else { return }
        let renew = "Allume le PC (Sideloadly ouvert, même Wi-Fi) ou branche l'iPhone. Déjà fait ? Ouvre l'app : la nouvelle date s'affiche. Ne la supprime pas."
        for (id, before, title) in [
            (reminders[0], 2 * 86_400.0, "Mes Applis s'arrête dans 2 jours"),
            (reminders[1], 86_400.0, "Mes Applis s'arrête demain"),
            (reminders[2], 3 * 3600.0, "Mes Applis s'arrête dans 3 heures"),
        ] {
            Notifier.post(id: id, title: "\(title), sauf si elle a été renouvelée", body: renew, at: daytime(end.addingTimeInterval(-before)))
        }
    }
}
