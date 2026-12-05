import SwiftUI
import UIKit

struct ShutterButton: View {
    let isEnabled: Bool
    let capture: () -> Void
    @State private var pressing = false

    var body: some View {
        ZStack {
            Circle().stroke(.white.opacity(0.8), lineWidth: 4)
            Circle().fill(Color.pinkBase).padding(7)
            Circle().trim(from: 0, to: pressing ? 1 : 0)
                .stroke(Color.pinkInk, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                .rotationEffect(.degrees(-90)).padding(3)
                .animation(.linear(duration: pressing ? 0.65 : 0.15), value: pressing)
            Image(systemName: "camera.fill").foregroundStyle(Color.pinkInk).font(.title2)
        }
        .frame(width: 82, height: 82)
        .opacity(isEnabled ? 1 : 0.45)
        .onLongPressGesture(minimumDuration: 0.65, maximumDistance: 35) {
            guard isEnabled else { return }
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            capture()
        } onPressingChanged: { down in
            pressing = down && isEnabled
        }
        .accessibilityLabel("Hold to photograph shelf")
        .accessibilityHint("Hold for a moment, or double tap with VoiceOver")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { if isEnabled { capture() } }
    }
}
