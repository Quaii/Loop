import SwiftUI

/// Everything that can be started or entered, in one of Apple's menus.
struct PlusMenu: View {
    @Environment(Model.self) private var model
    private enum Page: String, Identifiable { case workout, log, journal, weight; var id: Self { self } }
    @State private var page: Page?

    var body: some View {
        if model.training.session != nil {
            Button { model.training.isPresented = true } label: { Image(systemName: Sports.icon(model.training.session?.sport ?? "")).modifier(Quiet()) }.buttonStyle(CardPress()).accessibilityLabel("Back to the workout")
        } else {
            Menu {
                Button("Start a workout", systemImage: "figure.run") { page = .workout }
                Section {
                    Button("Glass of water", systemImage: "drop") { Task { await model.put(.water(ml: 250)) } }
                    Button("Coffee", systemImage: "cup.and.saucer") { Task { await model.put(.caffeine(mg: 95)) } }
                    Button("Write it down", systemImage: "text.cursor") { page = .log }
                }
                Section { Button("Journal", systemImage: "book.closed") { page = .journal }; Button("Weight", systemImage: "scalemass") { page = .weight } }
            } label: { Image(systemName: "plus").modifier(Quiet()) }
            .buttonStyle(CardPress()).accessibilityLabel("Add")
            .sheet(item: $page) { p in
                switch p {
                case .workout: StartWorkoutPage()
                case .log: TypedLog()
                case .journal: closable { JournalPage() }
                case .weight: closable { WeightPage() }
                }
            }
        }
    }
    /// The same size, weight and color as the icons beside it.
    private struct Quiet: ViewModifier { func body(content: Content) -> some View { content.font(.system(size: 20, weight: .medium)).foregroundStyle(.secondary).frame(height: 24).padding(.bottom, 8.5).frame(maxWidth: .infinity).frame(height: 50).contentShape(.rect) } }
    private func closable(@ViewBuilder _ content: () -> some View) -> some View { NavigationStack { content().toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { page = nil } } } } }
}
