import Engine
import SwiftUI
import Vault

/// The coach as a chat that looks and feels like Messages.
struct CoachPage: View {
    @Environment(Model.self) private var model
    @AppStorage(CoachService.key) private var service = CoachService.none
    @AppStorage(HomeScene.key) private var scene = HomeScene.recovery
    @State private var typed = ""
    @State private var page: Page?
    @FocusState private var isTyping: Bool
    private enum Page: String, Identifiable { case talks, sent, settings; var id: Self { self } }

    var body: some View {
        let coach = model.coach
        Group {
            ScrollViewReader { reader in
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(Array(coach.lines.enumerated()), id: \.element.id) { i, l in
                            let before = i > 0 ? coach.lines[i - 1] : nil, after = i + 1 < coach.lines.count ? coach.lines[i + 1] : nil
                            if before.map({ l.at.timeIntervalSince($0.at) > 3_600 }) ?? true { Text(verbatim: stamp(l.at)).font(.caption2.weight(.medium)).foregroundStyle(Color.soft).padding(.vertical, 12) }
                            Said(line: l, hasTail: after?.isMine != l.isMine, isLookingUp: coach.isLookingUp && after == nil).padding(.top, before?.isMine == l.isMine ? 2 : 9).id(l.id)
                        }
                        if let t = coach.trouble { Label { Text(verbatim: t) } icon: { Image(systemName: "exclamationmark.circle.fill") }.font(.footnote).foregroundStyle(.red).padding(.top, 10).frame(maxWidth: .infinity, alignment: .leading) }
                        Color.clear.frame(height: 1).id("end")
                    }
                    .padding(.horizontal, 14).padding(.vertical, 10)
                }
                .defaultScrollAnchor(.bottom)
                .onChange(of: coach.lines) { reader.scrollTo("end", anchor: .bottom) }
            }
            .scrollDismissesKeyboard(.interactively)
            .scenicPage(scene.mood(.dusk)) { Color.clear.frame(height: 0) }.toolbarBackground(.hidden, for: .navigationBar)
            .overlay { if coach.lines.isEmpty { if service == .none { setUp } else if !isTyping { hello } } }
            .modifier(PageTitle(title: Text("Coach")))
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button { page = .talks } label: { Image(systemName: "list.bullet") }.accessibilityLabel("Earlier talks") }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        if service != .none {
                            Button("New talk", systemImage: "square.and.pencil") { coach.clear() }
                            Button("What was sent", systemImage: "eye") { page = .sent }
                        }
                        Button("Settings", systemImage: "gearshape") { page = .settings }
                    } label: { Image(systemName: "ellipsis") }.accessibilityLabel("More")
                }
            }
            .bottomBar {
                VStack(spacing: 8) {
                    if coach.lines.isEmpty, service != .none { ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 8) { ForEach(ideas, id: \.self) { q in Button { send(q) } label: { Text(verbatim: q).font(.subheadline).padding(.horizontal, 14).padding(.vertical, 9).background(Bubble.theirs, in: .capsule) }.buttonStyle(CardPress()) } }.padding(.horizontal, 14) }.keepsSwipes() }
                    HStack(alignment: .bottom, spacing: 6) {
                        TextField("Message", text: $typed, prompt: Text("Message").foregroundStyle(Color.soft), axis: .vertical).lineLimit(1...6).focused($isTyping).padding(.leading, 17).padding(.vertical, 13)
                        if coach.isAnswering || !typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Button { if coach.isAnswering { coach.stop() } else { send(typed); typed = "" } } label: {
                                Image(systemName: coach.isAnswering ? "stop.fill" : "arrow.up").font(.system(size: coach.isAnswering ? 11 : 15, weight: .bold)).foregroundStyle(.white).frame(width: 34, height: 34).background(coach.isAnswering ? Color(.systemGray) : Bubble.mine, in: .circle)
                            }
                            .buttonStyle(.plain).padding(7).accessibilityLabel(coach.isAnswering ? "Stop" : "Send")
                        }
                    }
                    .frame(minHeight: 48).cardSurface(in: .rect(cornerRadius: 24)).padding(.horizontal, 14)
                }
                .padding(.bottom, 14)
                // Without anybody to answer, a tap leads to where that is set up.
                .allowsHitTesting(service != .none).opacity(service == .none ? 0.5 : 1)
                .overlay { if service == .none { Color.clear.contentShape(.rect).onTapGesture { page = .settings }.accessibilityHidden(true) } }
            }
            .haptic(.impact, trigger: coach.lines.count)
            .sheet(item: $page) { p in NavigationStack { switch p { case .talks: TalksPage(); case .sent: SentPage(); case .settings: CoachSettings() } } }
        }
    }

    private var setUp: some View {
        VStack(spacing: 6) {
            Image(systemName: "sparkles").font(.system(size: 30)).foregroundStyle(Color.soft).accessibilityHidden(true)
            Text("Set up your coach").font(.title3.weight(.semibold))
            Text("Ask about your sleep, training and recovery").font(.footnote).foregroundStyle(Color.soft)
            Button { page = .settings } label: { Text("Set up").font(.headline).onAccent().padding(.horizontal, 30).frame(height: 46).background(Color.plain, in: .capsule) }.buttonStyle(CardPress()).padding(.top, 14)
            // What one could ask, so that it is clear what this is good for.
            VStack(spacing: 9) { ForEach(ideas.prefix(3), id: \.self) { q in Text(verbatim: "“\(q)”").font(.subheadline).foregroundStyle(Color.soft) } }.padding(.top, 30)
        }
        .lineLimit(1).minimumScaleFactor(0.75).padding(.horizontal, 24)
    }

    private var hello: some View {
        VStack(spacing: 6) {
            Image(systemName: "sparkles").font(.system(size: 30)).foregroundStyle(Color.soft).accessibilityHidden(true)
            Text("Ask about your days").font(.title3.weight(.semibold))
            Text(verbatim: service == .apple ? tr("Stays on this iPhone") : tr("Answers come from \(service.name)")).font(.footnote).foregroundStyle(Color.soft)
        }
        .lineLimit(1).allowsHitTesting(false)
    }

    /// What one would ask right now.
    private var ideas: [String] {
        let today = Calendar.current.startOfDay(for: .now), r = model.days[today], hour = Calendar.current.component(.hour, from: .now)
        var out: [String] = []
        if let v = r.flatMap(Score.recovery.value) { out.append(v < 50 ? tr("Why is my recovery low?") : tr("What can I do with today?")) }
        if let w = model.workouts(on: today).last { out.append(tr("How was my \(AppLanguage.current.locale.language.languageCode?.identifier == "en" ? w.name.lowercased() : w.name) today?")) } else if hour < 17 { out.append(tr("Should I train today?")) }
        if let v = r.flatMap(Score.sleep.value), v < 70 { out.append(tr("Why did I sleep badly?")) }
        if hour >= 17 { out.append(tr("When should I go to bed?")) }
        out.append(tr("How was my week?"))
        if Coach.looksUp { out.append(tr("Show my HRV of the last months")) }
        return Array(out.prefix(5))
    }
    private func stamp(_ d: Date) -> String { Calendar.current.isDateInToday(d) ? tr("Today") + " " + d.formatted(.inApp.hour().minute()) : d.formatted(.inApp.weekday(.abbreviated).day().month(.abbreviated).hour().minute()) }
    private func send(_ q: String) { model.coach.ask(q.trimmingCharacters(in: .whitespacesAndNewlines), service, model) }

    private struct Said: View {
        let line: Coach.Line, hasTail: Bool, isLookingUp: Bool
        var body: some View {
            VStack(alignment: line.isMine ? .trailing : .leading, spacing: 3) {
                if !line.text.isEmpty || line.charts.isEmpty {
                    Group { if line.text.isEmpty { HStack(spacing: 8) { Dots(); if isLookingUp { Text("Looking it up").font(.footnote).foregroundStyle(Color.soft) } } } else { Text(LocalizedStringKey(stringLiteral: line.text)).textSelection(.enabled) } }
                        .foregroundStyle(line.isMine ? AnyShapeStyle(.white) : AnyShapeStyle(.primary)).tint(line.isMine ? .white : .blue)
                        .padding(.horizontal, 13).padding(.vertical, 8)
                        .background { Bubble(isMine: line.isMine, hasTail: hasTail && line.charts.isEmpty).fill(line.isMine ? Bubble.mine : Bubble.theirs) }
                }
                ForEach(line.charts) { CoachChartView(chart: $0) }
            }
            .frame(maxWidth: .infinity, alignment: line.isMine ? .trailing : .leading)
            .padding(line.isMine ? .leading : .trailing, 56).accessibilityElement(children: .contain)
        }
    }
}

/// The bubble of a message. The last of a group has a tail.
struct Bubble: Shape {
    let isMine: Bool, hasTail: Bool
    static let mine = Color(dark: 0x0A84FF, light: 0x007AFF), theirs = Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 1, alpha: 0.17) : UIColor(white: 1, alpha: 0.8) })

    func path(in r: CGRect) -> Path {
        var p = Path(roundedRect: r, cornerRadius: min(18, r.height / 2), style: .continuous)
        guard hasTail else { return p }
        // Drawn on the right side and mirrored for the other one. SwiftUI mirrors shapes by itself where people read from right to left.
        var t = Path()
        t.move(to: CGPoint(x: r.maxX - 16, y: r.maxY - 1))
        t.addQuadCurve(to: CGPoint(x: r.maxX + 5, y: r.maxY), control: CGPoint(x: r.maxX - 4, y: r.maxY + 1))
        t.addQuadCurve(to: CGPoint(x: r.maxX, y: r.maxY - 14), control: CGPoint(x: r.maxX - 1, y: r.maxY - 4))
        t.addLine(to: CGPoint(x: r.maxX - 16, y: r.maxY - 14))
        t.closeSubpath()
        p = p.union(isMine ? t : t.applying(CGAffineTransform(translationX: r.minX + r.maxX, y: 0).scaledBy(x: -1, y: 1)))
        return p
    }
}

/// Three dots, one after the other a little darker, while an answer is on its way.
private struct Dots: View {
    @Environment(\.accessibilityReduceMotion) private var isStill
    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.3)) { t in
            let now = isStill ? -1 : Int(t.date.timeIntervalSinceReferenceDate / 0.3) % 4
            HStack(spacing: 5) { ForEach(0..<3, id: \.self) { i in Circle().fill(Color.secondary.opacity(i == now ? 0.9 : 0.4)).frame(width: 8, height: 8) } }.animation(.easeInOut(duration: 0.3), value: now)
        }
        .frame(height: 20).accessibilityLabel("The answer is on its way")
    }
}

private struct TalksPage: View {
    @Environment(Model.self) private var model
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        List {
            ForEach(model.coach.talks) { t in
                Button { model.coach.open(t); dismiss() } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack { Text(verbatim: t.title).font(.headline); Spacer(minLength: 8); Text(verbatim: t.at.formatted(.inApp.day().month(.abbreviated))).font(.subheadline).foregroundStyle(Color.soft) }
                        Text(verbatim: t.lines.last { !$0.isMine }?.text ?? "").font(.subheadline).foregroundStyle(Color.soft)
                    }
                    .lineLimit(1).contentShape(.rect)
                }
                .buttonStyle(.plain).listRowBackground(Color.clear)
            }
            .onDelete { for i in $0.map({ model.coach.talks[$0] }) { model.coach.remove(i) } }
        }
        .listStyle(.plain).scrollContentBackground(.hidden).background { Landscape(mood: .dusk) }.toolbarBackground(.hidden, for: .navigationBar).overlay { if model.coach.talks.isEmpty { Empty(icon: "bubble.left", title: "No talks yet", text: "They stay on this iPhone and in your backups.") } }
        .modifier(PageTitle(title: Text("Earlier talks")))
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
    }
}

/// Everything that left the app, word for word.
private struct SentPage: View {
    @Environment(Model.self) private var model
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        let sent = Array(model.coach.sent.enumerated().reversed())
        SettingsForm(Text("What was sent"), mood: .dusk) {
            if sent.isEmpty { Empty(icon: "eye", title: "Nothing was sent", text: "Since the app was opened. Answers made on this iPhone never show up here.") }
            ForEach(sent, id: \.offset) { _, s in
                SettingsSection { Text(verbatim: s.text).font(.caption2.monospaced()).foregroundStyle(Color.soft).textSelection(.enabled).environment(\.layoutDirection, .leftToRight) } header: { Text(verbatim: "\(s.to), \(s.at.formatted(.inApp.hour().minute()))") }
            }
        }
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
    }
}

/// One quiet sentence on Home. It is only there when the person wants it and there is one.
struct CoachLine: View {
    let day: Date
    @Environment(Model.self) private var model
    var body: some View {
        if let t = model.coach.line(for: Model.key(day)) {
            HStack(alignment: .firstTextBaseline, spacing: 9) { Image(systemName: "sparkles").foregroundStyle(Color.soft).accessibilityHidden(true); Text(verbatim: t) }
                .font(.subheadline).padding(14).frame(maxWidth: .infinity, alignment: .leading).cardSurface()
        }
    }
}
