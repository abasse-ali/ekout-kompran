import UIKit

/// AltStore installs and renews the app on the iPhone itself, without a PC (steps in README.md).
@MainActor
enum AltStore {
    /// The app's page in AltStore, from the catalog published with each version (tools/altstore.py).
    /// AltStore offers to add the catalog when it does not have it yet.
    static let page = URL(string: "altstore-classic://source?url=https://github.com/abasse-ali/ekout-kompran/releases/latest/download/altstore.json")!
    static let guide = URL(string: "https://github.com/abasse-ali/ekout-kompran#avec-altstore-sans-pc")!

    /// iOS only answers for the schemes listed under LSApplicationQueriesSchemes in project.yml.
    static var isInstalled: Bool { UIApplication.shared.canOpenURL(page) }
}
