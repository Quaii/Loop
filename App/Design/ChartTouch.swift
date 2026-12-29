import SwiftUI

/// The still part of a chart. It is only drawn again when what it shows has changed, not for every step of a finger on it.
/// The mark under the finger lies in a second, almost empty chart on top with the same scales.
struct Still<Key: Equatable, Content: View>: View, Equatable {
    let key: Key
    let content: () -> Content
    /// The words and numbers on the axis are the app's language too.
    private let language = AppLanguage.current
    init(_ key: Key, @ViewBuilder content: @escaping () -> Content) { self.key = key; self.content = content }
    var body: some View { content() }
    nonisolated static func == (a: Self, b: Self) -> Bool { MainActor.assumeIsolated { a.key == b.key && a.language == b.language } }
}
