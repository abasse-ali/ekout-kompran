import SwiftUI

/// Stands for AltStore in the simulator: shows the address it was opened with.
@main
struct FauxAltStore: App {
    @State private var received = "rien reçu"

    var body: some Scene {
        WindowGroup {
            Text(received)
                .padding()
                .onOpenURL { received = $0.absoluteString }
        }
    }
}
