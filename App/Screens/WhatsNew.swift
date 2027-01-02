import SwiftUI

/// What changed in each version, in the app itself, so it needs no connection. A new version adds its entry on top.
struct Release: Identifiable {
    /// What a line is about. Each has a part of its own, always in this order.
    enum Kind: CaseIterable {
        case new, better, fixed
        var name: LocalizedStringKey { switch self { case .new: "New"; case .better: "Improved"; case .fixed: "Fixed" } }
        var icon: String { switch self { case .new: "plus"; case .better: "arrow.up"; case .fixed: "checkmark" } }
        var tone: Tone { switch self { case .new: .health; case .better: .strain; case .fixed: .stress } }
    }
    struct Note {
        let kind: Kind, icon: String, tone: Tone, text: String
        init(_ kind: Kind = .new, icon: String, tone: Tone, text: String) { self.kind = kind; self.icon = icon; self.tone = tone; self.text = text }
    }
    let version: String, notes: [Note]
    var id: String { version }

    @MainActor static var all: [Release] { [
        Release(version: "0.45", notes: [
            Note(icon: "sidebar.left", tone: .strain, text: tr("Arrange the sidebar: hold a link to move it, take it away or add others, such as your weight, the calendar or your body age.")),
            Note(icon: "exclamationmark.triangle.fill", tone: .stress, text: tr("The introduction says right away if the firmware of your band won't work with Loop, and the band's page says until when it still sends its recordings.")),
            Note(.better, icon: "link", tone: .strain, text: tr("Loop says when your band needs to be paired again, and how: take it off and hold it upright first, because it refuses to pair while it thinks it is being worn.")),
            Note(.better, icon: "arrow.triangle.2.circlepath", tone: .health, text: tr("If a part of the history arrives damaged, Loop asks for it once more before the band erases it.")),
            Note(.better, icon: "doc.text.magnifyingglass", tone: .plain, text: tr("\"How is my band doing?\" can share a log of the connection, for when syncing has trouble.")),
            Note(.better, icon: "airplane", tone: .strain, text: tr("Every day keeps the time zone you spent it in, so your older nights stay where they were after a trip.")),
            Note(.better, icon: "questionmark.circle.fill", tone: .plain, text: tr("Days and nights without results say why, if the band knows: not arrived yet, not worn, or an empty battery.")),
            Note(.better, icon: "moon.fill", tone: .sleep, text: tr("Lying awake before you fall asleep no longer counts as sleep, because the band notices it. For the 5.0 and MG.")),
            Note(.better, icon: "bell.fill", tone: .stress, text: tr("Loop tells you that nothing arrives from your band even after you swiped it away. It needs the battery message in Settings.")),
            Note(.better, icon: "bolt.fill", tone: .health, text: tr("New calculations take it slower in the background, so iOS no longer has a reason to stop Loop.")),
            Note(.better, icon: "figure", tone: .health, text: tr("Body age is as large as the rings on the other pages, and softer.")),
            Note(.fixed, icon: "clock.fill", tone: .sleep, text: tr("After the battery has run empty, the band's clock starts anew. What it records until the next sync now gets its real time instead of being lost.")),
            Note(.fixed, icon: "clock.arrow.circlepath", tone: .sleep, text: tr("If the band loses the time while it is connected, Loop sets it again right away.")),
            Note(.fixed, icon: "antenna.radiowaves.left.and.right", tone: .strain, text: tr("Connecting a band no longer says that Loop is searching while Bluetooth is off.")),
            Note(.fixed, icon: "rectangle.on.rectangle", tone: .plain, text: tr("The title and the buttons at the top no longer shift when a page opens.")),
            Note(.fixed, icon: "doc.text.fill", tone: .plain, text: tr("Licenses say more clearly who owns the pictures and where the protocol comes from.")),
            Note(.fixed, icon: "heart.fill", tone: .heart, text: tr("The sample data no longer calls an ordinary resting heart rate unusual.")),
        ]),
        Release(version: "0.44", notes: [
            Note(icon: "alarm.fill", tone: .stress, text: tr("Choose how the band's alarm feels, gentle, normal or strong, and how long it vibrates. For the 5.0 and MG, as an experiment.")),
            Note(icon: "stop.fill", tone: .heart, text: tr("Stop the band while it vibrates: tap it twice, or tap Stop on your iPhone. Taking a call stops it too.")),
            Note(icon: "pencil", tone: .plain, text: tr("Loop can ask a 5.0 or MG to show its new name in Bluetooth too. Whether it does is still an experiment.")),
            Note(.better, icon: "moon.fill", tone: .sleep, text: tr("Sleep stages are worked out in a new way, and the band's own signal helps to find the time you were awake.")),
            Note(.better, icon: "figure.walk", tone: .health, text: tr("Steps only count when you really walk, not when you just move your hand.")),
            Note(.better, icon: "heart.fill", tone: .heart, text: tr("Your resting heart rate is now the average in deep sleep, closer to WHOOP. It reads a few beats higher than before.")),
        ]),
        Release(version: "0.43", notes: [
            Note(icon: "drop.fill", tone: .heart, text: tr("Blood oxygen from the band itself, as an experiment. Only some 5.0 and MG bands send it.")),
            Note(.better, icon: "calendar", tone: .strain, text: tr("All goals are in one place now: Your week, on Training. Steps, water, workouts and weight moved there.")),
            Note(.better, icon: "dumbbell.fill", tone: .heart, text: tr("Strength shows your time and your last workouts, without one-rep max.")),
            Note(.better, icon: "waveform", tone: .health, text: tr("Vibrations fit on one short page.")),
            Note(.better, icon: "chart.xyaxis.line", tone: .sleep, text: tr("Look back is simpler: your values, the calendar and one report.")),
        ]),
        Release(version: "0.42", notes: [
            Note(icon: "alarm.fill", tone: .stress, text: tr("Lying awake after the alarm no longer counts as sleep.")),
            Note(icon: "square.on.square", tone: .sleep, text: tr("Nights like this one: the three most alike, and how the days after them went.")),
            Note(icon: "heart.fill", tone: .heart, text: tr("After a hard workout you see how fast your heart calms down.")),
            Note(icon: "figure.stand", tone: .health, text: tr("The band can buzz when you have sat for too long. Turn it on in Vibrations.")),
            Note(icon: "chart.line.downtrend.xyaxis", tone: .strain, text: tr("Body tells you when several values slowly get worse over a week.")),
            Note(icon: "trash.fill", tone: .plain, text: tr("Delete everything at once, at the bottom of Backup.")),
            Note(.better, icon: "circle.dashed", tone: .sleep, text: tr("Unusual nights have a ring in the charts. Touch one to see what went with it.")),
        ]),
        Release(version: "0.41", notes: [
            Note(icon: "fireworks", tone: .heart, text: tr("New Year as a season: fireworks behind the cards, and confetti that lands on them. Shake your iPhone for more.")),
            Note(.better, icon: "arrow.triangle.2.circlepath", tone: .health, text: tr("Pull Today down, and the battery ring shows how the band syncs.")),
            Note(.better, icon: "circle.dotted.circle", tone: .plain, text: tr("The battery on Today is a ring, the same as in Settings.")),
        ]),
        Release(version: "0.40", notes: [
            Note(.better, icon: "chart.xyaxis.line", tone: .heart, text: tr("Charts have room around them again, the same on every card.")),
        ]),
        Release(version: "0.39", notes: [
            Note(icon: "square.grid.2x2.fill", tone: .health, text: tr("Arrange Sleep, Training and Body yourself: hold a card, or tap Edit page at the bottom.")),
            Note(icon: "pencil", tone: .plain, text: tr("Rename your band right beside its name. The firmware now stands there too.")),
            Note(icon: "list.bullet.rectangle.fill", tone: .stress, text: tr("This list now shows what is new, what got better and what was fixed.")),
            Note(.better, icon: "calendar", tone: .stress, text: tr("The days are in the line of the title again. Only as many are hidden as the title needs.")),
            Note(.better, icon: "dock.rectangle", tone: .strain, text: tr("The floating bar follows the corners of the screen, and keeps its shape when you pull it up.")),
            Note(.better, icon: "chart.xyaxis.line", tone: .heart, text: tr("Charts run from edge to edge, and those of today end at the current time.")),
            Note(.better, icon: "textformat.size", tone: .plain, text: tr("Larger text in The day so far and below the charts.")),
            Note(.better, icon: "hand.draw.fill", tone: .sleep, text: tr("Each card wiggles in its own way, and the handle is always in the same corner.")),
            Note(.better, icon: "moon.stars.fill", tone: .sleep, text: tr("Bats fly alone, beat their wings calmly and glide in between.")),
            Note(.fixed, icon: "leaf.fill", tone: .stress, text: tr("Leaves reach the lower cards too, instead of gathering at the top.")),
            Note(.fixed, icon: "snowflake", tone: .strain, text: tr("Leaves no longer hang in the air when you open Settings or another page.")),
            Note(.fixed, icon: "circle.grid.2x2.fill", tone: .plain, text: tr("The icons in the floating bar are centered."))]),
        Release(version: "0.38", notes: [
            Note(icon: "dock.rectangle", tone: .plain, text: tr("A floating bar to choose in Appearance. It works just like the one you know.")),
            Note(.better, icon: "calendar", tone: .stress, text: tr("The calendar shows the whole week again, with the month below the title.")),
            Note(icon: "arrow.down", tone: .health, text: tr("Pull a first page down to sync your band.")),
            Note(icon: "arrow.uturn.backward", tone: .plain, text: tr("Take back what you deleted, and change the times of naps and workouts.")),
            Note(icon: "map.fill", tone: .strain, text: tr("A map while you train, speed for cycling, and the screen stays on.")),
            Note(icon: "number", tone: .sleep, text: tr("Journal questions that you answer with a number.")),
            Note(icon: "bell.slash.fill", tone: .stress, text: tr("Quiet hours for the band, and a message when it is full.")),
            Note(icon: "square.grid.2x2.fill", tone: .heart, text: tr("Log from a widget or by holding the app icon. Widgets also fit a tinted Home Screen.")),
            Note(icon: "chart.bar.fill", tone: .health, text: tr("Your average for each weekday in Look back.")),
            Note(.better, icon: "snowflake", tone: .strain, text: tr("Calmer seasons: snow stays until you really shake, leaves settle softly, and bats beat their wings."))]),
        Release(version: "0.37", notes: [
            Note(icon: "snowflake", tone: .strain, text: tr("Winter in Loop: snow piles up on the cards and slides off when it gets too much.")),
            Note(icon: "leaf.fill", tone: .stress, text: tr("In fall leaves settle on the cards, and at Halloween pumpkins and bats come by.")),
            Note(icon: "iphone.gen3.radiowaves.left.and.right", tone: .health, text: tr("Shake your iPhone and everything falls off. Tilt it and things slide.")),
            Note(.better, icon: "slider.horizontal.3", tone: .plain, text: tr("Pick a season in Appearance, or switch it off."))]),
        Release(version: "0.36", notes: [
            Note(icon: "calendar.badge.checkmark", tone: .strain, text: tr("Your week in Training: up to four goals, with targets from your last 30 days.")),
            Note(icon: "dumbbell.fill", tone: .heart, text: tr("Strength shows your strength time week by week, from lifting to yoga.")),
            Note(icon: "checklist", tone: .sleep, text: tr("44 questions to choose from in the journal, in groups.")),
            Note(icon: "tablecells", tone: .health, text: tr("Export your data as tables, next to the backup.")),
            Note(icon: "arrow.clockwise", tone: .stress, text: tr("The band can be restarted and get a name."))]),
        Release(version: "0.35", notes: [
            Note(.better, icon: "circle.circle.fill", tone: .health, text: tr("Without a connected band, Today shows a calm band icon instead of a red warning."))]),
        Release(version: "0.34", notes: [
            Note(icon: "flame.fill", tone: .stress, text: tr("Tap the flame in Training to see your streak large, with a few words for the day."))]),
        Release(version: "0.33", notes: [
            Note(.better, icon: "minus.circle.fill", tone: .plain, text: tr("Blood tests are gone completely, and imports leave them out too."))]),
        Release(version: "0.32", notes: [
            Note(icon: "dumbbell.fill", tone: .strain, text: tr("Lifting now counts in your strain, by your sets or by time.")),
            Note(icon: "moon.zzz.fill", tone: .sleep, text: tr("Choose how much of your sleep need you aim for, and bedtime follows."))]),
        Release(version: "0.31", notes: [
            Note(.better, icon: "calendar", tone: .stress, text: tr("The calendar has its old size and its handle again, and today stands out.")),
            Note(icon: "moon.stars.fill", tone: .sleep, text: tr("Late night makes Loop much darker and warmer, also by itself.")),
            Note(icon: "figure.run", tone: .strain, text: tr("Training shows your strength over time, your fastest distances and what each sport costs you.")),
            Note(icon: "dumbbell.fill", tone: .heart, text: tr("Strength workouts can be saved and done again.")),
            Note(icon: "square.grid.3x3.fill", tone: .health, text: tr("Look back has a calendar in the colors of your scores.")),
            Note(.better, icon: "bed.double.fill", tone: .sleep, text: tr("All four times of a night can be corrected."))]),
        Release(version: "0.30", notes: [
            Note(.better, icon: "calendar", tone: .stress, text: tr("The calendar now sits beside the title. Pull it down for the month and the year.")),
            Note(icon: "moon.fill", tone: .sleep, text: tr("Sleep shows how long you took to fall asleep and to get up.")),
            Note(.fixed, icon: "globe", tone: .strain, text: tr("Changing the language now changes every word on Home at once.")),
            Note(.better, icon: "circle.circle.fill", tone: .heart, text: tr("The circles look the same on every page.")),
            Note(.fixed, icon: "hand.tap.fill", tone: .health, text: tr("Cards open reliably, even while the page is still coming to rest."))]),
        Release(version: "0.29", notes: [
            Note(.better, icon: "hand.draw.fill", tone: .stress, text: tr("Cards on Home follow your finger, and many can also be flat.")),
            Note(.better, icon: "rectangle.grid.2x2.fill", tone: .sleep, text: tr("Sleep, Training and Body show more at first glance.")),
            Note(.better, icon: "circle.dotted", tone: .heart, text: tr("Your body age has a new, softly moving look.")),
            Note(.better, icon: "app.fill", tone: .strain, text: tr("Appearance marks the app icon you picked.")),
            Note(.fixed, icon: "photo.fill", tone: .health, text: tr("The pictures on Import and Credits are there at once."))]),
        Release(version: "0.28", notes: [
            Note(icon: "sparkles", tone: .stress, text: tr("After an update, Loop shows what is new. Older versions are in Settings.")),
            Note(icon: "arrow.down.circle.fill", tone: .health, text: tr("Loop tells you when there is a new version."))]),
        Release(version: "0.27", notes: [
            Note(icon: "square.grid.2x2.fill", tone: .strain, text: tr("Cards on Home come in three sizes. Pull their corner while editing.")),
            Note(icon: "capsule.fill", tone: .heart, text: tr("One value can always stay in the Dynamic Island.")),
            Note(icon: "square.and.arrow.down.fill", tone: .sleep, text: tr("The import recognises files of eight apps."))]),
        Release(version: "0.26", notes: [
            Note(.better, icon: "figure.arms.open", tone: .health, text: tr("Body begins with your body age.")),
            Note(.better, icon: "figure.run", tone: .strain, text: tr("Training begins with the strain ring and its goal."))]),
        Release(version: "0.25", notes: [
            Note(.fixed, icon: "moon.fill", tone: .sleep, text: tr("Nights after a gap in the recording are no longer lost.")),
            Note(.fixed, icon: "arrow.triangle.2.circlepath", tone: .health, text: tr("A sync that got stuck ends by itself and tries again.")),
            Note(.fixed, icon: "heart.fill", tone: .heart, text: tr("Apple Health keeps its data when saving fails."))]),
        Release(version: "0.24", notes: [Note(icon: "calendar", tone: .stress, text: tr("Body has a calendar and shows how far each value is from your average."))]),
        Release(version: "0.23", notes: [Note(.better, icon: "house.fill", tone: .strain, text: tr("Home starts with fewer cards. The rest waits under Add cards."))]),
        Release(version: "0.22", notes: [Note(icon: "bell.fill", tone: .heart, text: tr("Live activities for syncing, bedtime, alarm and snooze."))]),
    ] }

    static let current = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
    static func isNewer(_ a: String, than b: String) -> Bool { a.compare(b, options: .numeric) == .orderedDescending }

    /// The version whose news the person has seen.
    static let seenKey = "seenVersion"
    /// Everything since then. Nil means an app from before there was a changelog: then only this version counts.
    @MainActor static func unseen(since seen: String?) -> [Release] {
        all.filter { r in !isNewer(r.version, than: current) && (seen.map { isNewer(r.version, than: $0) } ?? (r.version == current)) }
    }
}

/// Asks the repository on GitHub for its newest release. While that isn't public, or without a connection, nothing is shown.
@MainActor @Observable final class Updates {
    static let shared = Updates()
    static let page = URL(string: "https://github.com/Quaii/Loop/releases/latest")!
    private static let source = URL(string: "https://api.github.com/repos/Quaii/Loop/releases/latest")!, key = "newestVersion", askedKey = "askedForUpdate"

    private var newest = UserDefaults.standard.string(forKey: key)
    /// The number of a version newer than this one.
    var available: String? { newest.flatMap { Release.isNewer($0, than: Release.current) ? $0 : nil } }

    func ask() async {
        let d = UserDefaults.standard
        if let last = d.object(forKey: Self.askedKey) as? Date, abs(last.timeIntervalSinceNow) < 6 * 3_600 { return }
        var q = URLRequest(url: Self.source, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        q.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        guard let (data, response) = try? await URLSession.shared.data(for: q) else { return }
        d.set(Date.now, forKey: Self.askedKey)
        struct Answer: Decodable { let tag_name: String }
        guard (response as? HTTPURLResponse)?.statusCode == 200, let tag = try? JSONDecoder().decode(Answer.self, from: data).tag_name else { return }
        let v = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        guard (1...12).contains(v.count), v.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == ".") }) else { return }
        newest = v; d.set(v, forKey: Self.key)
    }
}

/// All versions, the newest first.
struct WhatsNewPage: View {
    var body: some View {
        SettingsForm(Text("What's new")) {
            VStack(spacing: 10) {
                UpdateCard()
                ForEach(Release.all) { ReleaseCard(release: $0) }
            }
        }
    }
}

/// Only there when a newer version is out.
struct UpdateCard: View {
    @Environment(\.tones) private var tones
    var body: some View {
        if let v = Updates.shared.available {
            Link(destination: Updates.page) {
                HStack(spacing: 14) {
                    Image(systemName: "arrow.down.circle.fill").font(.system(size: 30)).foregroundStyle(tones(.health)).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Update available").font(.headline)
                        Text("Version \(v)").font(.subheadline).foregroundStyle(Color.soft)
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "arrow.up.forward").font(.caption.weight(.bold)).foregroundStyle(.tertiary).accessibilityHidden(true)
                }
                .lineLimit(1).minimumScaleFactor(0.75).padding(16).cardSurface()
            }
            .buttonStyle(CardPress()).accessibilityElement(children: .combine)
        }
    }
}

private struct ReleaseCard: View {
    let release: Release
    @Environment(\.tones) private var tones
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Version \(release.version)").font(.title3.weight(.bold)).accessibilityAddTraits(.isHeader)
            ForEach(Release.Kind.allCases, id: \.self) { kind in
                let notes = release.notes.filter { $0.kind == kind }
                if !notes.isEmpty {
                    HStack(spacing: 8) {
                        Image(systemName: kind.icon).font(.system(size: 10, weight: .heavy)).foregroundStyle(Color(.systemBackground)).frame(width: 18, height: 18).background(tones(kind.tone), in: .circle).accessibilityHidden(true)
                        Text(kind.name).font(.subheadline.weight(.semibold)).accessibilityAddTraits(.isHeader)
                    }
                    .padding(.top, 18).padding(.bottom, 10)
                    VStack(alignment: .leading, spacing: 11) {
                        ForEach(notes, id: \.text) { n in
                            HStack(alignment: .firstTextBaseline, spacing: 12) {
                                Image(systemName: n.icon).font(.system(size: 14)).foregroundStyle(Color.soft).frame(width: 20).accessibilityHidden(true)
                                Text(verbatim: n.text).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .padding(.leading, 26)
                }
            }
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading).cardSurface()
    }
}

/// Shows the news once after an update.
struct NewsAfterUpdate: ViewModifier {
    /// Nothing comes up over the tour or a workout.
    let mayShow: Bool
    @AppStorage(Release.seenKey) private var seen: String?
    @State private var news: [Release] = []
    @State private var isShown = false

    func body(content: Content) -> some View {
        content
            .task(id: mayShow) {
                #if DEBUG
                // The sample is for pictures. To look at the news there: -showsNews YES
                if UserDefaults.standard.bool(forKey: "showsSample"), !UserDefaults.standard.bool(forKey: "showsNews") { return }
                #endif
                guard mayShow, seen != Release.current else { return }
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                news = Release.unseen(since: seen)
                if news.isEmpty { seen = Release.current } else { isShown = true }
            }
            .sheet(isPresented: $isShown, onDismiss: { seen = Release.current }) {
                NavigationStack {
                    SettingsForm(Text("What's new")) { VStack(spacing: 10) { ForEach(news) { ReleaseCard(release: $0) } } }
                        .safeAreaInset(edge: .bottom) { MainButton("Continue") { isShown = false }.padding(.horizontal, 16).padding(.bottom, 8) }
                }
            }
    }
}
