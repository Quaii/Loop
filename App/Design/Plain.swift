import SwiftUI

extension View {
    /// Switches are green, as everywhere on iOS.
    func switchTint() -> some View { tint(.green) }
    /// For words on a surface filled with the tint, which is black on white and white on black.
    func onAccent() -> some View { foregroundStyle(Color(.systemBackground)) }
}

extension Color {
    /// The app's own color: black on white, white on black. On glass, `.primary` would turn grey.
    static let plain = Color(.label)
}
