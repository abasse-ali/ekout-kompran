import Foundation

extension Signature {
    private static let reminders = ["signature-2-days", "signature-1-day", "signature-3-hours"]
    private static let weeklyReminders = (1...4).map { "signature-week-\($0)" }

    /// Replaces the reminders by those of the present signature. They stay true if the app was signed
    /// again by itself meanwhile without being opened: iOS cannot tell them.
    static func planReminders() {
        Notifier.cancel(reminders + weeklyReminders)
        guard let end else { return }
        if byAltStore {
            for (id, date) in zip(weeklyReminders, weekly(from: end, count: weeklyReminders.count)) {
                Notifier.post(
                    id: id,
                    title: "Mes Applis : renouvellement de la semaine",
                    body: "Dans AltStore, page My Apps, touche Refresh All (Wi-Fi allumé, LocalDevVPN connecté). Si AltStore l'a déjà fait tout seul, rien à faire.",
                    at: daytime(date)
                )
            }
            return
        }
        let renew = "Branche l'iPhone au PC allumé, Sideloadly lancé. Déjà fait ? Ouvre l'app : la nouvelle date s'affiche. Ne la supprime pas."
        for (id, before, title) in [
            (reminders[0], 2 * 86_400.0, "Mes Applis s'arrête dans 2 jours"),
            (reminders[1], 86_400.0, "Mes Applis s'arrête demain"),
            (reminders[2], 3 * 3600.0, "Mes Applis s'arrête dans 3 heures"),
        ] {
            Notifier.post(id: id, title: "\(title), sauf si elle a été renouvelée", body: renew, at: daytime(end.addingTimeInterval(-before)))
        }
    }
}
