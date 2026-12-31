import SwiftUI
import UIKit
import WhoopProtocol

/// Which vibration comes for what, and the person's own patterns.
struct VibrationsPage: View {
    @Environment(Model.self) private var model
    @AppStorage(RestTimer.zoneKey) private var zones = false
    @AppStorage(Calls.key) private var calls = false
    @State private var edited: Vibration?
    @AppStorage(Quiet.key) private var isQuiet = false
    @AppStorage(Quiet.fromKey) private var from = Quiet.usualFrom
    @AppStorage(Quiet.toKey) private var to = Quiet.usualTo
    @AppStorage(SitReminder.afterKey) private var sitAfter = SitReminder.usualAfter
    @AppStorage(SitReminder.fromKey) private var sitFrom = SitReminder.usualFrom
    @AppStorage(SitReminder.toKey) private var sitTo = SitReminder.usualTo
    private let store = Vibrations.shared

    var body: some View {
        SettingsForm(Text("Vibrations")) {
            SettingsSection {
                ForEach(store.own) { v in
                    HStack(spacing: 14) {
                        Button { model.strap.play(v) } label: {
                            HStack(spacing: 14) { Image(systemName: "play.fill").font(.footnote).foregroundStyle(Color.soft).frame(width: 20).accessibilityHidden(true); Text(verbatim: v.name).lineLimit(1); Spacer(minLength: 8); RhythmPicture(beats: v.beats) }.contentShape(.rect)
                        }
                        .buttonStyle(.plain).accessibilityHint("Vibrate")
                        Button { edited = v } label: { Image(systemName: "pencil").foregroundStyle(Color.soft).frame(width: 34, height: 34).contentShape(.rect) }.buttonStyle(.plain).accessibilityLabel("Edit")
                    }
                }
                Button("New pattern") { edited = Vibration(id: UUID().uuidString, name: "", taps: []) }
            } footer: { Text(isOlder ? "Tap a rhythm, and the band plays it. On a WHOOP 4.0 each buzz is two short ones." : "Tap a rhythm, and the band plays it. How strong it vibrates can't be changed.") }
            SettingsSection("Workout") { ForEach(VibrationEvent.training) { row($0) } }
            SettingsSection {
                row(.sit)
                if store.choice(.sit) != Vibrations.off {
                    RowPicker("After", selection: $sitAfter) { ForEach([30, 45, 60, 90, 120], id: \.self) { Text(verbatim: Double($0).hoursAndMinutes).tag($0) } }
                    DatePicker("From", selection: clock($sitFrom), displayedComponents: .hourAndMinute); DatePicker("To", selection: clock($sitTo), displayedComponents: .hourAndMinute)
                }
            } footer: { Text("The band buzzes when you have hardly moved for that long. Loop sees it with a sync, every 15 minutes in these hours, so it can come a bit later and needs your iPhone near.") }
            .onChange(of: [sitAfter, sitFrom, sitTo]) { model.strap.setRhythm() }
            SettingsSection {
                Toggle("Quiet hours", isOn: $isQuiet).switchTint()
                if isQuiet { DatePicker("From", selection: clock($from), displayedComponents: .hourAndMinute); DatePicker("To", selection: clock($to), displayedComponents: .hourAndMinute) }
            } footer: { Text("Only the alarm and a workout vibrate then.") }
            SettingsSection { ForEach(VibrationEvent.day) { row($0) } } header: { Text("Every day") } footer: { Text("The alarm itself is played by the band on its own, always the same way. Strain goal and bedtime come with the next sync, so they can be a few minutes late.") }
        }
        .sheet(item: $edited) { VibrationEditor(pattern: $0, isNew: $0.taps.isEmpty).environment(model) }
    }

    private func clock(_ m: Binding<Int>) -> Binding<Date> { Binding { Calendar.current.startOfDay(for: .now).addingTimeInterval(Double(m.wrappedValue) * 60) } set: { let c = Calendar.current.dateComponents([.hour, .minute], from: $0); m.wrappedValue = (c.hour ?? 0) * 60 + (c.minute ?? 0) } }
    private var isOlder: Bool { model.strap.paired?.family == DeviceFamily.whoop4.rawValue }

    private func row(_ e: VibrationEvent) -> some View {
        RowPicker(name(e), selection: choice(e)) {
            if e.canBeOff { Text("Off").tag(Vibrations.off) }
            ForEach(store.all) { Text(verbatim: $0.name).tag($0.id) }
        }
    }

    /// Picking one plays it right away, and turns on what it belongs to.
    private func choice(_ e: VibrationEvent) -> Binding<String> {
        Binding {
            if e.toggle == RestTimer.zoneKey, !zones { return Vibrations.off }
            if e.toggle == Calls.key, !calls { return Vibrations.off }
            return store.choice(e)
        } set: { id in
            // Turning the zones on for one way must not turn on the other as well.
            if e.toggle == RestTimer.zoneKey, !zones, id != Vibrations.off { store.set(e == .zoneUp ? .zoneDown : .zoneUp, Vibrations.off); zones = true }
            if e.toggle == Calls.key { calls = id != Vibrations.off }
            store.set(e, id)
            if e.toggle == RestTimer.zoneKey, store.choice(.zoneUp) == Vibrations.off, store.choice(.zoneDown) == Vibrations.off { zones = false; store.set(.zoneUp, "2"); store.set(.zoneDown, "1") }
            if e == .sit { model.strap.setRhythm() }
            if let v = store.all.first(where: { $0.id == id }) { model.strap.play(v) }
        }
    }

    private func name(_ e: VibrationEvent) -> LocalizedStringKey {
        switch e {
        case .zoneUp: "Into a higher zone"; case .zoneDown: "Into a lower zone"; case .work: "Interval: work"; case .pause: "Interval: rest"; case .finished: "Intervals finished"; case .rest: "Rest is over"; case .lap: "Lap"
        case .wake: "Waking you again"; case .call: "iPhone rings"; case .logged: "Entry by double tap"; case .workout: "Workout by double tap"; case .goal: "Strain goal reached"; case .bed: "Bedtime"; case .sit: "Sitting too long"
        }
    }
}

/// The buzzes of a pattern as dots, as far apart as they are felt.
struct RhythmPicture: View {
    let beats: [Double]
    var perSecond: CGFloat = 17, dot: CGFloat = 6
    var body: some View {
        ZStack(alignment: .leading) { ForEach(Array(beats.enumerated()), id: \.offset) { _, t in Circle().fill(Color.primary.opacity(0.75)).frame(width: dot, height: dot).offset(x: CGFloat(t) * perSecond) } }
            .frame(width: CGFloat(beats.last ?? 0) * perSecond + dot, alignment: .leading).environment(\.layoutDirection, .leftToRight).accessibilityHidden(true)
    }
}

/// A rhythm is made by tapping it.
private struct VibrationEditor: View {
    @State var pattern: Vibration
    let isNew: Bool
    @Environment(Model.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var began = Date.distantPast
    @State private var last = Date.distantPast
    @State private var isDown = false
    @State private var isDeleting = false
    private let tap = UIImpactFeedbackGenerator(style: .heavy)

    var body: some View {
        NavigationStack {
            SettingsForm(Text(isNew ? "New pattern" : "Edit pattern")) {
                VStack(spacing: 14) {
                    RhythmPicture(beats: pattern.beats, perSecond: 30, dot: 11).frame(height: 24).animation(.quick, value: pattern.taps)
                    Text(pattern.taps.isEmpty ? "Tap your rhythm here" : "Wait a moment to start over").font(.subheadline).foregroundStyle(Color.soft).lineLimit(1).minimumScaleFactor(0.7)
                }
                .frame(maxWidth: .infinity).frame(height: 210).cardSurface().scaleEffect(isDown ? 0.975 : 1).animation(.quick, value: isDown)
                .contentShape(.rect)
                // The moment the finger comes down counts, not when it leaves.
                .gesture(DragGesture(minimumDistance: 0).onChanged { _ in if !isDown { isDown = true; beat() } }.onEnded { _ in isDown = false })
                .keepsSwipes().accessibilityElement().accessibilityLabel("Tap your rhythm here").accessibilityAddTraits([.isButton, .allowsDirectInteraction])
                SettingsSection {
                    TextField("Name", text: $pattern.name).submitLabel(.done)
                    Button("Vibrate") { model.strap.play(pattern) }.disabled(pattern.taps.isEmpty)
                    if !isNew { Button("Delete", role: .destructive) { isDeleting = true }.confirmationDialog("Delete this pattern?", isPresented: $isDeleting, titleVisibility: .visible) { Button("Delete", role: .destructive) { Vibrations.shared.delete(pattern); dismiss() } } }
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save() }.disabled(pattern.taps.isEmpty) }
            }
        }
        .onAppear { tap.prepare() }
    }

    private func beat() {
        let now = Date.now
        if now.timeIntervalSince(last) > 2.5 { began = now; pattern.taps = [] }
        let at = now.timeIntervalSince(began)
        guard pattern.taps.count < Vibration.most, at <= Vibration.longest else { return }
        last = now; pattern.taps.append(at)
        if Haptics.isOn { tap.impactOccurred(); tap.prepare() }
    }

    private func save() {
        let name = pattern.name.trimmingCharacters(in: .whitespaces)
        pattern.name = name.isEmpty ? tr("Your own") + " \(Vibrations.shared.own.count + 1)" : name
        Vibrations.shared.keep(pattern); dismiss()
    }
}
