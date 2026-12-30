import SwiftUI

/// What changed in each version, in the app itself, so it needs no connection. A new version adds its entry on top.
struct Release: Identifiable {
    struct Note { let icon: String, tone: Tone, text: String }
    let version: String, notes: [Note]
    var id: String { version }

    @MainActor static var all: [Release] { [
        Release(version: "0.38", notes: [
            Note(icon: "dock.rectangle", tone: .plain, text: tr("A floating bar to choose in Appearance. It works just like the one you know.")),
            Note(icon: "calendar", tone: .stress, text: tr("The calendar shows the whole week again, with the month below the title.")),
            Note(icon: "arrow.down", tone: .health, text: tr("Pull a first page down to sync your band.")),
            Note(icon: "arrow.uturn.backward", tone: .plain, text: tr("Take back what you deleted, and change the times of naps and workouts.")),
            Note(icon: "map.fill", tone: .strain, text: tr("A map while you train, speed for cycling, and the screen stays on.")),
            Note(icon: "number", tone: .sleep, text: tr("Journal questions that you answer with a number.")),
            Note(icon: "bell.slash.fill", tone: .stress, text: tr("Quiet hours for the band, and a message when it is full.")),
            Note(icon: "square.grid.2x2.fill", tone: .heart, text: tr("Log from a widget or by holding the app icon. Widgets also fit a tinted Home Screen.")),
            Note(icon: "chart.bar.fill", tone: .health, text: tr("Your average for each weekday in Look back.")),
            Note(icon: "snowflake", tone: .strain, text: tr("Calmer seasons: snow stays until you really shake, leaves settle softly, and bats beat their wings."))]),
        Release(version: "0.37", notes: [
            Note(icon: "snowflake", tone: .strain, text: tr("Winter in Loop: snow piles up on the cards and slides off when it gets too much.")),
            Note(icon: "leaf.fill", tone: .stress, text: tr("In fall leaves settle on the cards, and at Halloween pumpkins and bats come by.")),
            Note(icon: "iphone.gen3.radiowaves.left.and.right", tone: .health, text: tr("Shake your iPhone and everything falls off. Tilt it and things slide.")),
            Note(icon: "slider.horizontal.3", tone: .plain, text: tr("Pick a season in Appearance, or switch it off."))]),
        Release(version: "0.36", notes: [
            Note(icon: "calendar.badge.checkmark", tone: .strain, text: tr("Your week in Training: up to four goals, with targets from your last 30 days.")),
            Note(icon: "dumbbell.fill", tone: .heart, text: tr("Strength shows your strength time week by week, from lifting to yoga.")),
            Note(icon: "checklist", tone: .sleep, text: tr("44 questions to choose from in the journal, in groups.")),
            Note(icon: "tablecells", tone: .health, text: tr("Export your data as tables, next to the backup.")),
            Note(icon: "arrow.clockwise", tone: .stress, text: tr("The band can be restarted and get a name."))]),
        Release(version: "0.35", notes: [
            Note(icon: "circle.circle.fill", tone: .health, text: tr("Without a connected band, Today shows a calm band icon instead of a red warning."))]),
        Release(version: "0.34", notes: [
            Note(icon: "flame.fill", tone: .stress, text: tr("Tap the flame in Training to see your streak large, with a few words for the day."))]),
        Release(version: "0.33", notes: [
            Note(icon: "minus.circle.fill", tone: .plain, text: tr("Blood tests are gone completely, and imports leave them out too."))]),
        Release(version: "0.32", notes: [
            Note(icon: "dumbbell.fill", tone: .strain, text: tr("Lifting now counts in your strain, by your sets or by time.")),
            Note(icon: "moon.zzz.fill", tone: .sleep, text: tr("Choose how much of your sleep need you aim for, and bedtime follows."))]),
        Release(version: "0.31", notes: [
            Note(icon: "calendar", tone: .stress, text: tr("The calendar has its old size and its handle again, and today stands out.")),
            Note(icon: "moon.stars.fill", tone: .sleep, text: tr("Late night makes Loop much darker and warmer, also by itself.")),
            Note(icon: "figure.run", tone: .strain, text: tr("Training shows your strength over time, your fastest distances and what each sport costs you.")),
            Note(icon: "dumbbell.fill", tone: .heart, text: tr("Strength workouts can be saved and done again.")),
            Note(icon: "square.grid.3x3.fill", tone: .health, text: tr("Look back has a calendar in the colors of your scores.")),
            Note(icon: "bed.double.fill", tone: .sleep, text: tr("All four times of a night can be corrected."))]),
        Release(version: "0.30", notes: [
            Note(icon: "calendar", tone: .stress, text: tr("The calendar now sits beside the title. Pull it down for the month and the year.")),
            Note(icon: "moon.fill", tone: .sleep, text: tr("Sleep shows how long you took to fall asleep and to get up.")),
            Note(icon: "globe", tone: .strain, text: tr("Changing the language now changes every word on Home at once.")),
            Note(icon: "circle.circle.fill", tone: .heart, text: tr("The circles look the same on every page.")),
            Note(icon: "hand.tap.fill", tone: .health, text: tr("Cards open reliably, even while the page is still coming to rest."))]),
        Release(version: "0.29", notes: [
            Note(icon: "hand.draw.fill", tone: .stress, text: tr("Cards on Home follow your finger, and many can also be flat.")),
            Note(icon: "rectangle.grid.2x2.fill", tone: .sleep, text: tr("Sleep, Training and Body show more at first glance.")),
            Note(icon: "circle.dotted", tone: .heart, text: tr("Your body age has a new, softly moving look.")),
            Note(icon: "app.fill", tone: .strain, text: tr("Appearance marks the app icon you picked.")),
            Note(icon: "photo.fill", tone: .health, text: tr("The pictures on Import and Credits are there at once."))]),
        Release(version: "0.28", notes: [
            Note(icon: "sparkles", tone: .stress, text: tr("After an update, Loop shows what is new. Older versions are in Settings.")),
            Note(icon: "arrow.down.circle.fill", tone: .health, text: tr("Loop tells you when there is a new version."))]),
        Release(version: "0.27", notes: [
            Note(icon: "square.grid.2x2.fill", tone: .strain, text: tr("Cards on Home come in three sizes. Pull their corner while editing.")),
            Note(icon: "capsule.fill", tone: .heart, text: tr("One value can always stay in the Dynamic Island.")),
            Note(icon: "square.and.arrow.down.fill", tone: .sleep, text: tr("The import recognises files of eight apps."))]),
        Release(version: "0.26", notes: [
            Note(icon: "figure.arms.open", tone: .health, text: tr("Body begins with your body age.")),
            Note(icon: "figure.run", tone: .strain, text: tr("Training begins with the strain ring and its goal."))]),
        Release(version: "0.25", notes: [
            Note(icon: "moon.fill", tone: .sleep, text: tr("Nights after a gap in the recording are no longer lost.")),
            Note(icon: "arrow.triangle.2.circlepath", tone: .health, text: tr("A sync that got stuck ends by itself and tries again.")),
            Note(icon: "heart.fill", tone: .heart, text: tr("Apple Health keeps its data when saving fails."))]),
        Release(version: "0.24", notes: [Note(icon: "calendar", tone: .stress, text: tr("Body has a calendar and shows how far each value is from your average."))]),
        Release(version: "0.23", notes: [Note(icon: "house.fill", tone: .strain, text: tr("Home starts with fewer cards. The rest waits under Add cards."))]),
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
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Version \(release.version)").font(.headline).accessibilityAddTraits(.isHeader)
            ForEach(release.notes, id: \.text) { n in
                HStack(alignment: .firstTextBaseline, spacing: 14) { RowIcon(n.icon, n.tone); Text(verbatim: n.text).font(.subheadline).fixedSize(horizontal: false, vertical: true) }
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
