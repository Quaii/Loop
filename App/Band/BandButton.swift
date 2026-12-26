import SwiftUI

/// Leads to the band. Without Bluetooth there would only be an empty page to look for one, so the button itself says no:
/// it turns a deep red, shakes and can be felt.
struct BandButton<Label: View>: View {
    let open: () -> Void
    /// Is told whether it is saying no right now.
    @ViewBuilder let label: (Bool) -> Label
    @Environment(Model.self) private var model
    @Environment(\.accessibilityReduceMotion) private var isStill
    @State private var refusals = 0
    @State private var isRed = false

    var body: some View {
        Button { Task { if await model.strap.canLook() { open() } else { refuse() } } } label: { label(isRed) }
            .keyframeAnimator(initialValue: CGFloat(0), trigger: refusals) { view, x in view.offset(x: isStill ? 0 : x) } keyframes: { _ in
                KeyframeTrack { for x in [-7, 7, -5, 5, -2.5, 0] as [CGFloat] { CubicKeyframe(x, duration: 0.07) } }
            }
            .haptic(.error, trigger: refusals)
            .task(id: refusals) {
                guard isRed else { return }
                try? await Task.sleep(for: .seconds(1.8))
                if !Task.isCancelled { withAnimation(.fade) { isRed = false } }
            }
            #if DEBUG
            .onAppear { if UserDefaults.standard.bool(forKey: "refuses") { isRed = true } }
            #endif
    }

    private func refuse() {
        withAnimation(.quick) { isRed = true }
        refusals += 1
        AccessibilityNotification.Announcement(tr("Bluetooth is off")).post()
    }
}

extension Color {
    static let deepRed = Color(dark: 0xA3121C, light: 0xC22630)
    /// The same red for words, light enough to be read in the dark.
    static let softRed = Color(dark: 0xEE7A78, light: 0xA5141E)
}
