import AVFoundation
import SwiftUI

@main
struct PodbayApp: App {
    init() {
        // Lets episodes keep playing with the screen locked or the app in the background,
        // with the lock-screen and Control Center controls the site sets up.
        // Only the category is set here; the web view switches the session on itself
        // when an episode starts (switching it on from the app froze Podbay's time display).
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}
