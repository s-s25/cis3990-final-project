import SwiftUI

struct ContentView: View {
    var body: some View {
        Group {
#if DEBUG
            if let sample = SampleScreen.fromLaunchArguments {
                sample
            } else {
                LiveView()
            }
#else
            LiveView()
#endif
        }
        // The camera fills the screen, so the app is dark throughout, in the deck's navy and teal.
        .preferredColorScheme(.dark)
        .tint(Theme.teal)
    }
}
