import AVFoundation
import SwiftUI

@main
struct PodbayApp: App {
    init() {
        // Lets episodes keep playing with the screen locked or the app in the background,
        // with the lock-screen and Control Center controls the site sets up.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, policy: .longFormAudio)
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}
