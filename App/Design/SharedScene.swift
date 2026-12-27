#if os(iOS)
import SwiftUI

/// The one landscape that lies behind all four parts. It stands still while the parts slide over it, so there is no edge between two of them.
@MainActor @Observable final class SharedScene {
    static let shared = SharedScene()
    /// The color of the day that Home shows.
    var mood = Mood.dusk
    /// First pages that lie below another page right now, and the one in front. The sky rests while nobody sees it.
    fileprivate var covered: Set<UUID> = []
    fileprivate var front: UUID?
    var isSeen: Bool { front.map { !covered.contains($0) } ?? true }
}

/// Draws it. A view of its own, so that a new color doesn't work out the parts again.
struct SharedLandscape: View {
    @AppStorage(HomeScene.key) private var scene = HomeScene.recovery
    var body: some View { Landscape(mood: scene.mood(SharedScene.shared.mood)).environment(\.isInFront, SharedScene.shared.isSeen) }
}

/// Lies behind the first page of a part instead of a landscape and lets the shared one through.
struct SeeThrough: View {
    @State private var id = UUID()
    @Environment(\.isInFront) private var isInFront
    var body: some View {
        PageBacking(color: .clear, isClear: true).ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
            .onAppear { SharedScene.shared.covered.remove(id); if isInFront { SharedScene.shared.front = id } }
            .onDisappear { SharedScene.shared.covered.insert(id) }
            .onChange(of: isInFront) { if isInFront { SharedScene.shared.front = id } }
    }
}
#endif
