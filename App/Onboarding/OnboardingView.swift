import Link
import SwiftUI

/// The introduction. Every page either shows a piece of the app as it really looks, or sets something up.
struct OnboardingView: View {
    enum Step: Int, CaseIterable { case welcome, connect, history, about, focus, look, daily }

    static let key = "introductionStep"
    let finish: () -> Void
    @Environment(Model.self) private var model
    @Environment(\.openURL) private var openURL
    /// Kept, because iOS closes the app when a permission is changed in the Settings app.
    @AppStorage(OnboardingView.key) private var step = Step.welcome
    @AppStorage(Notices.key) private var notices = false
    @AppStorage(HomeScene.key) private var scene = HomeScene.recovery
    @AppStorage(Color.colorfulKey) private var colorful = true

    private var strap: Strap { model.strap }
    private var isConnected: Bool { strap.paired != nil && strap.state == .connected }

    var body: some View {
        // The backup on the Mac has a page of its own.
        NavigationStack { introduction.toolbar(.hidden, for: .navigationBar) }
    }

    private var introduction: some View {
        VStack(spacing: 0) {
            topBar
            content.frame(maxWidth: .infinity, maxHeight: .infinity).id(step).transition(.rise)
            mainButton
        }
        .background { Landscape(mood: scene.mood(.sage)) }
        .animation(.fade, value: step)
    }

    // MARK: Pages

    @ViewBuilder private var content: some View {
        switch step {
        case .welcome:
            page(tr("Your body, on your iPhone"), tr("Sleep, recovery and strain, straight from your WHOOP. Loop is fully independent of the WHOOP app and of WHOOP's servers."), small: tr("Loop is not made by WHOOP and has no connection to it. It is not a medical device.")) {
                VStack(spacing: 24) {
                    Spacer(minLength: 0)
                    BandPicture(family: BandPicture.families[1], height: 200).floatsIn(after: 0.1)
                    Card { RingRow(sleep: 88, recovery: 72, strain: 11.4) }.floatsIn(after: 0.35)
                }
                .padding(.bottom, 20)
            }
        case .connect: 
            fitting {
                BandFinder()
                #if targetEnvironment(simulator)
                if strap.paired == nil { SettingsSection { Button("Look around with a sample first") { Task { await model.showSample(); finish() } }.choiceRow() } }
                #endif
                Spacer(minLength: 0)
            }
        case .history:
            fitting {
                heading(tr("Bring your history"), tr("With what you already have, recovery works from the first day."))
                LoopImport()
                HistoryImport()
                NoopImport()
                SettingsSection { PageLink { MacPage() } label: { Text("Restore from my Mac") } } footer: { Text("If you used Loop on another iPhone before.") }
                Spacer(minLength: 0)
            }
        case .about:
            fitting {
                heading(tr("About you"), tr("Your heart rate zones, energy, fitness and body age are worked out with this."))
                AboutFields()
                BodyFields()
            }
        case .focus:
            fitting {
                heading(tr("What matters to you?"), tr("Home shows the cards that fit. Pick as many as you like, or none to see everything."))
                FocusPicker()
                Spacer(minLength: 0)
            }
        case .look:
            fitting {
                heading(tr("Make it yours"), tr("The background is on every page. It can follow your recovery or always stay the same."))
                Card { RingRow(sleep: 88, recovery: 72, strain: 11.4) }
                SettingsSection { ScenePicker() }
                SettingsSection { Toggle("Colorful values", isOn: $colorful).switchTint() }
                Spacer(minLength: 0)
            }
        case .daily:
            fitting {
                heading(tr("Every day"), tr("All of this is optional and can be changed in Settings."))
                SettingsSection { Toggle("Morning message", isOn: $notices).switchTint().onChange(of: notices) { if notices { Task { notices = await Notices.ask() } } } } footer: { Text("Your recovery, once you are up and the band has sent the night.") }
                SettingsSection { PageLink { AlarmPage() } label: { LabeledContent("Alarm") { Text(model.alarm.next()?.formatted(.inApp.weekday(.abbreviated).hour().minute()) ?? tr("Off")) } } } footer: { Text(strap.paired.map { $0.family != "whoop4" } ?? false ? "The band wakes you by vibrating. On a WHOOP 5.0 or MG this is experimental, so don't rely on it alone." : "The band wakes you by vibrating.") }
                SettingsSection { PageLink { MacPage() } label: { LabeledContent("Backup on Mac") { Text(model.keeper.mac?.name ?? tr("Off")) } } } footer: { Text("Your data is stored on this iPhone. A backup on your own Mac keeps it safe.") }
                Note("Don't swipe the app away, or iOS stops the band from sending. All values are estimates, not a medical check.")
                Spacer(minLength: 0)
            }
        }
    }

    // MARK: Around the pages

    private func move(_ offset: Int) { if let next = Step(rawValue: step.rawValue + offset) { step = next } }
    private func openSettings() { openURL(URL(string: UIApplication.openSettingsURLString)!) }

    private var topBar: some View {
        HStack {
            if step != .welcome {
                Button { move(-1) } label: { Image(systemName: "chevron.backward").font(.title3.weight(.medium)).frame(width: 44, height: 44).cardSurface(in: .circle) }.accessibilityLabel("Back")
            }
            Spacer()
            if step == .connect && !isConnected { Button("Later") { move(1) }.fontWeight(.medium).frame(minWidth: 44, minHeight: 44).contentShape(.rect) }
        }
        .overlay { if step != .welcome { IntroProgress(page: step.rawValue, count: Step.allCases.count) } }
        .buttonStyle(.plain).frame(height: 44).padding(.horizontal, 20).padding(.top, 8)
    }

    private var isWaiting: Bool { step == .connect && !isConnected && ![.refused, .denied].contains(strap.state) }

    private var mainLabel: String {
        switch step {
        case .connect where strap.state == .refused: tr("Try again")
        case .connect where strap.state == .denied: tr("Open the Settings app")
        case .connect where strap.mustChoose: tr("Choose your band")
        case .connect where strap.paired != nil && !isConnected && strap.state != .off: tr("Connecting")
        case .connect where !isConnected && strap.state != .off: tr("Searching")
        // Nothing was brought in, so going on means leaving this out.
        case .history where model.tuning.whoop.isEmpty && (model.source != .own || model.days.isEmpty): tr("Skip")
        case .daily: tr("Start")
        default: tr("Continue")
        }
    }

    private func mainAction() {
        switch step {
        case .connect where strap.state == .refused: strap.unpair(); strap.search()
        case .connect where strap.state == .denied: openSettings()
        case .daily: finish()
        default: move(1)
        }
    }

    private var mainButton: some View {
        Button(action: mainAction) {
            Group { if isWaiting { Text(mainLabel).foregroundStyle(Color.soft) } else { Text(mainLabel).onAccent() } }
                .font(.headline).frame(maxWidth: .infinity).frame(height: 56)
                .background(isWaiting ? AnyShapeStyle(Color.primary.opacity(0.09)) : AnyShapeStyle(.tint), in: .capsule).contentShape(.capsule)
        }
        .buttonStyle(.plain).disabled(isWaiting)
        .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 12)
    }

    private func page<Art: View>(_ title: String, _ text: String, small: String? = nil, @ViewBuilder art: () -> Art) -> some View {
        let picture = art()
        return ViewThatFits(in: .vertical) {
            VStack(alignment: .leading, spacing: 12) {
                picture.frame(maxWidth: .infinity, maxHeight: .infinity)
                heading(title, text, small)
            }
            // With very large text there is no room for the picture.
            ScrollView { heading(title, text, small) }
        }
        .padding(.horizontal, 24).padding(.bottom, 20)
    }

    /// A page that fills the screen and only scrolls when it doesn't fit, for example with large text.
    /// It is always the same view: one that is swapped for another when the keyboard comes would close its sheets and stop the search for the band.
    private func fitting<Page: View>(@ViewBuilder _ page: () -> Page) -> some View {
        let page = page()
        return GeometryReader { room in
            ScrollView {
                VStack(alignment: .leading, spacing: 20) { page }.padding(.horizontal, 20).padding(.top, 14).padding(.bottom, 10)
                    .frame(minHeight: room.size.height, alignment: .top).cardRows()
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    private func heading(_ title: String, _ text: String, _ small: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.title.bold()).lineLimit(1).minimumScaleFactor(0.6).accessibilityAddTraits(.isHeader)
            Text(text).font(.body).foregroundStyle(Color.soft)
            if let small { Text(small).font(.footnote).foregroundStyle(Color.soft) }
        }
        .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 4)
    }
}
