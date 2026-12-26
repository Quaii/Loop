import Link
import SwiftUI

/// The introduction. Every page either shows a piece of the app as it really looks, or sets something up.
struct OnboardingView: View {
    enum Step: Int, CaseIterable { case welcome, scores, access, connect, history, about, body, focus, look, daily, ready }

    static let key = "introductionPage"
    let finish: () -> Void
    @Environment(Model.self) private var model
    @Environment(\.scenePhase) private var phase
    @Environment(\.openURL) private var openURL
    /// Kept, because iOS closes the app when a permission is changed in the Settings app.
    @AppStorage(OnboardingView.key) private var step = Step.welcome
    @AppStorage(Notices.key) private var notices = false
    @AppStorage(HomeScene.key) private var scene = HomeScene.recovery
    @AppStorage(Color.colorfulKey) private var colorful = true
    @State private var access = Access()

    private var strap: Strap { model.strap }
    private var isConnected: Bool { strap.paired != nil && strap.state == .connected }
    private var isAsking: Bool { access.asking != nil }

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
        .task { await access.read() }
        .onChange(of: phase) { if phase == .active { Task { await access.read() } } }
    }

    // MARK: Pages

    @ViewBuilder private var content: some View {
        switch step {
        case .welcome:
            page(tr("Your body, on your iPhone"), tr("Sleep, recovery and strain, straight from your WHOOP. No account and no cloud. Your data stays with you.")) {
                VStack(spacing: 34) {
                    Spacer(minLength: 0)
                    BandPicture(family: BandPicture.families[1], height: 230).floatsIn(after: 0.1)
                    Card { RingRow(sleep: 88, recovery: 72, strain: 11.4) }.floatsIn(after: 0.35)
                }
                .padding(.bottom, 20)
            }
        case .scores:
            fitting {
                heading(tr("Three numbers a day"), tr("Each one opens a page with everything behind it."))
                ScoreGuide()
                Spacer(minLength: 0)
            }
        case .access:
            fitting {
                Spacer(minLength: 0)
                NoticePreview()
                Spacer(minLength: 0)
                heading(tr("Allow two things"), tr("Bluetooth is needed. Notifications are up to you."))
                SettingsSection { ForEach(Access.Item.allCases, content: accessRow) }
            }
        case .connect: fitting { BandFinder(); Spacer(minLength: 0) }
        case .history:
            fitting {
                heading(tr("Bring your history"), tr("With what you already have, recovery works from the first day. You can also do this later."))
                HistoryImport()
                NoopImport()
                SettingsSection { PageLink { MacPage() } label: { Text("Restore from my Mac") } } footer: { Text("If you used Loop on another iPhone before.") }
                Spacer(minLength: 0)
            }
        case .about:
            scrolling {
                heading(tr("About you"), tr("Your heart rate zones, your energy and your body age depend on this. All of it stays on this iPhone."))
                AboutFields()
            }
        case .body:
            scrolling {
                heading(tr("Your body"), tr("Energy, zones and fitness are worked out with this. Your waist is optional and makes fitness and body age better."))
                BodyWheels()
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
                SettingsSection { Toggle("Morning message", isOn: $notices).switchTint().onChange(of: notices) { if notices { Task { notices = await Notices.ask(); await access.read() } } } } footer: { Text("Your recovery, once you are up and the band has sent the night.") }
                SettingsSection { PageLink { AlarmPage() } label: { LabeledContent("Alarm") { Text(model.alarm.next()?.formatted(.inApp.weekday(.abbreviated).hour().minute()) ?? tr("Off")) } } } footer: { Text("The band wakes you by vibrating.") }
                SettingsSection { PageLink { MacPage() } label: { LabeledContent("Backup on Mac") { Text(model.keeper.mac?.name ?? tr("Off")) } } } footer: { Text("Your data is only on this iPhone. A backup on your own Mac keeps it safe.") }
                Spacer(minLength: 0)
            }
        case .ready:
            fitting {
                heading(tr("That's it"), tr("Wear the band day and night. The app fills up by itself."))
                SettingsSection {
                    comes("heart", "Heart rate", tr("Right away"))
                    comes("bed.double", "Sleep and strain", tr("Tomorrow"))
                    comes("arrow.clockwise.heart", "Recovery", model.tuning.whoop.isEmpty ? tr("After four nights") : tr("Tomorrow"))
                    comes("chart.bar", "What is usual for you", model.tuning.whoop.isEmpty ? tr("After five days") : tr("Tomorrow"))
                }
                #if targetEnvironment(simulator)
                if strap.paired == nil {
                    SettingsSection { Button("Look around with a sample first") { Task { await model.showSample(); finish() } }.choiceRow() } footer: { Text("You can connect your band later, at the top right of Home.") }
                }
                #endif
                Note("Don't swipe the app away, or iOS stops the band from sending. All values are estimates, not a medical check.")
                Spacer(minLength: 0)
            }
        }
    }

    private func comes(_ icon: String, _ name: LocalizedStringKey, _ time: String) -> some View {
        LabeledContent { Text(time) } label: { HStack(spacing: 12) { Image(systemName: icon).frame(width: 26); Text(name) } }.lineLimit(1).minimumScaleFactor(0.75)
    }

    private func accessRow(_ item: Access.Item) -> some View {
        HStack(spacing: 14) {
            Image(systemName: item.symbol).frame(width: 30).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).font(.headline)
                Text(item.reason).font(.subheadline).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
            }
            Spacer(minLength: 0)
            switch access[item] {
            case _ where access.asking == item: ProgressView()
            case .allowed: Image(systemName: "checkmark.circle.fill").font(.title2).foregroundStyle(.green).accessibilityLabel("Allowed")
            case .open: Image(systemName: "circle").font(.title2).foregroundStyle(.quaternary).accessibilityLabel("Not asked yet")
            case .denied: Button("Settings", action: openSettings).buttonStyle(.bordered).tint(.primary).accessibilityLabel("Open the Settings app")
            }
        }
    }

    // MARK: Around the pages

    private func move(_ offset: Int) { if let next = Step(rawValue: step.rawValue + offset) { step = next } }
    private func openSettings() { openURL(URL(string: UIApplication.openSettingsURLString)!) }

    private var topBar: some View {
        HStack {
            if step != .welcome {
                Button { move(-1) } label: { Image(systemName: "chevron.backward").font(.title3.weight(.medium)).frame(width: 44, height: 44).glass(in: .circle, interactive: true) }.accessibilityLabel("Back")
            }
            Spacer()
            if step == .connect && !isConnected { Button("Later") { move(1) }.fontWeight(.medium).frame(minWidth: 44, minHeight: 44).contentShape(.rect) }
        }
        .overlay { if step != .welcome { IntroProgress(page: step.rawValue, count: Step.allCases.count) } }
        .buttonStyle(.plain).frame(height: 44).padding(.horizontal, 20).padding(.top, 8)
    }

    private var isWaiting: Bool { step == .access && isAsking || step == .connect && !isConnected && ![.refused, .denied].contains(strap.state) }

    private var mainLabel: String {
        switch step {
        case .access where access[.bluetooth] == .denied: tr("Open the Settings app")
        case .access where Access.Item.allCases.contains { access[$0] == .open }: tr("Allow access")
        case .connect where strap.state == .refused: tr("Try again")
        case .connect where strap.state == .denied: tr("Open the Settings app")
        case .connect where strap.mustChoose: tr("Choose your band")
        case .connect where strap.paired != nil && !isConnected && strap.state != .off: tr("Connecting")
        case .connect where !isConnected && strap.state != .off: tr("Searching")
        case .ready: tr("Start")
        default: tr("Continue")
        }
    }

    private func mainAction() {
        switch step {
        case .access where access[.bluetooth] == .denied: openSettings()
        case .access where Access.Item.allCases.contains { access[$0] == .open }: Task { await access.askForAll(); if access[.bluetooth] == .allowed { move(1) } }
        case .connect where strap.state == .refused: strap.unpair(); strap.search()
        case .connect where strap.state == .denied: openSettings()
        case .ready: finish()
        default: move(1)
        }
    }

    private var mainButton: some View {
        Button(action: mainAction) {
            Group { if isWaiting { Text(mainLabel).foregroundStyle(.secondary) } else { Text(mainLabel).onAccent() } }
                .font(.headline).frame(maxWidth: .infinity).frame(height: 56)
                .background(isWaiting ? AnyShapeStyle(Color.primary.opacity(0.09)) : AnyShapeStyle(.tint), in: .capsule).contentShape(.capsule)
        }
        .buttonStyle(.plain).disabled(isWaiting)
        .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 12)
    }

    private func page<Art: View>(_ title: String, _ text: String, @ViewBuilder art: () -> Art) -> some View {
        let picture = art()
        return ViewThatFits(in: .vertical) {
            VStack(alignment: .leading, spacing: 12) {
                picture.frame(maxWidth: .infinity, maxHeight: .infinity)
                heading(title, text)
            }
            // With very large text there is no room for the picture.
            ScrollView { heading(title, text) }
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

    private func scrolling<Page: View>(@ViewBuilder _ page: () -> Page) -> some View {
        ScrollView { VStack(alignment: .leading, spacing: 24, content: page).padding(.horizontal, 20).padding(.vertical, 18).cardRows() }
            // Rows fade out below the bar and above the button.
            .mask { VStack(spacing: 0) {
                LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 16)
                Color.black
                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 16)
            } }
    }

    private func heading(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.title.bold()).lineLimit(1).minimumScaleFactor(0.6).accessibilityAddTraits(.isHeader)
            Text(text).font(.body).foregroundStyle(Color.primary.opacity(0.68))
        }
        .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 4)
    }
}
