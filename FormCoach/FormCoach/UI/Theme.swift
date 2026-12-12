import FormCoachCore
import SwiftUI

/// The app's colors, from the project deck: navy and teal, with warm accents for form errors.
enum Theme {
    static let navy = Color(red: 0x1B / 255, green: 0x2A / 255, blue: 0x4A / 255)
    static let teal = Color(red: 0x2A / 255, green: 0x9D / 255, blue: 0x8F / 255)
    /// Form errors. Coral rather than red, which would read as the app failing rather than the rep.
    static let coral = Color(red: 0xE7 / 255, green: 0x6F / 255, blue: 0x51 / 255)
    /// Something to fix before starting, such as the phone's orientation.
    static let amber = Color(red: 0xE9 / 255, green: 0xC4 / 255, blue: 0x6A / 255)
    /// Cards over the camera, dark enough to read against a bright room.
    static let overlay = navy.opacity(0.8)
    /// Sheets: a little lighter than the cards, so grouped rows stand out.
    static let sheet = Color(red: 0x14 / 255, green: 0x1F / 255, blue: 0x38 / 255)
    static let cornerRadius: CGFloat = 20
}

extension View {
    /// A navy card for content drawn over the camera.
    func overlayCard(cornerRadius: CGFloat = Theme.cornerRadius) -> some View {
        background(Theme.overlay, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

extension FeedbackSource {
    /// Small enough to sit under a cue without competing with it.
    var symbolName: String {
        switch self {
        case .rules: "ruler"
        case .model: "brain"
        }
    }
}

extension TimeInterval {
    /// Minutes and seconds, such as 1:05.
    var clockText: String {
        let total = Int(rounded(.down))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
