import Analytics
import Engine
import SwiftUI
import Vault

/// Corrects what the app got wrong about a day. The recordings themselves never change.
struct EditDay: View {
    let day: Date, record: DayRecord
    /// The night, or with strain the workouts.
    let part: Score
    @Environment(Model.self) private var model
    @State private var asleep = Date.now
    @State private var awake = Date.now
    @State private var lay = Date.now
    @State private var up = Date.now
    @State private var from = Date.now
    @State private var to = Date.now
    @State private var isReady = false
    @State private var hasOwnNight = false

    /// Always the newest, because every change is calculated at once.
    private var now: DayRecord { model.days[day] ?? record }
    private var isImported: Bool { record.origin != .band }

    var body: some View {
        SettingsForm(part == .sleep ? Text("Edit the night") : Text("Edit workouts")) {
            if model.isCalculating { SettingsSection { HStack(spacing: 10) { ProgressView(); Text("Calculating") } } }
            if isImported { SettingsSection { Text("This day comes from the WHOOP app. Only its workouts can be named.") } }
            else if part == .sleep {
                SettingsSection {
                    DatePicker("Lay down", selection: $lay, in: nightRange)
                    DatePicker("Fell asleep", selection: $asleep, in: nightRange)
                    DatePicker("Woke up", selection: $awake, in: nightRange)
                    DatePicker("Got up", selection: $up, in: nightRange)
                    Button("Save the night") { save() }.disabled(lay > asleep || up < awake || awake.timeIntervalSince(asleep) < 1_800 || awake.timeIntervalSince(asleep) > 64_800)
                    if hasOwnNight { Button("Back to automatic") { correct { $0.night = nil; $0.lay = nil; $0.up = nil } } }
                }
            }
            if part == .sleep, !isImported, now.night != nil {
                let naps = NightCourse.naps(now)
                SettingsSection("Naps") {
                    ForEach(naps, id: \.time) { nap in
                        HStack(spacing: 10) {
                            Text(verbatim: "\(nap.time.lowerBound.clockTime) – \(nap.time.upperBound.clockTime)").monospacedDigit()
                            Spacer(minLength: 0)
                            Text(verbatim: nap.asleep.hoursAndMinutes).foregroundStyle(Color.soft).monospacedDigit()
                            Button { correct { c in c.naps?.removeAll { $0.overlaps(nap.time) }; c.removedNaps = (c.removedNaps ?? []) + [nap.time] } } label: { Image(systemName: "trash") }
                                .buttonStyle(.borderless).foregroundStyle(.red).accessibilityLabel("Remove nap")
                        }
                        .lineLimit(1)
                    }
                    DatePicker("Start", selection: $from, in: dayRange)
                    DatePicker("End", selection: $to, in: dayRange)
                    Button("Add a nap") { let t = seconds(from, to); correct { c in c.naps = (c.naps ?? []) + [t]; c.removedNaps?.removeAll { $0.overlaps(t) } } }
                        .disabled(to.timeIntervalSince(from) < 300 || to.timeIntervalSince(from) > 18_000 || seconds(from, to).lowerBound < now.night?.upperBound ?? 0 || naps.contains { $0.time.overlaps(seconds(from, to)) })
                }
            }
            if part == .strain, !now.workouts.isEmpty {
                SettingsSection {
                    ForEach(now.workouts, id: \.startTs) { w in WorkoutEditor(workout: w, canRemove: !isImported, correct: correct).id("\(w.startTs)-\(w.endTs)") }
                }
            }
            if part == .strain, !isImported {
                SettingsSection("Add a workout") {
                    DatePicker("Start", selection: $from, in: dayRange)
                    DatePicker("End", selection: $to, in: dayRange)
                    Button("Add") { let t = seconds(from, to); correct { c in c.added.append(.init(time: t)); c.removed.removeAll { $0.overlaps(t) } } }
                        .disabled(to.timeIntervalSince(from) < 60 || to.timeIntervalSince(from) > 43_200)
                }
            }
        }
        .environment(\.calendar, .current)
        .task {
            guard !isReady else { return }
            isReady = true
            if let n = now.night { asleep = Date(timeIntervalSince1970: Double(n.lowerBound)); awake = Date(timeIntervalSince1970: Double(n.upperBound)) }
            else { asleep = day.addingTimeInterval(-3_600); awake = day.addingTimeInterval(7 * 3_600) }
            lay = now.bed?.lay?.date ?? asleep; up = now.bed?.up?.date ?? awake
            // A time found by itself can lie a little beyond the night.
            lay = min(lay, asleep); up = max(up, awake)
            let start = part == .sleep ? 13.0 : 17, length = part == .sleep ? 1_800.0 : 3_600
            from = min(day.addingTimeInterval(start * 3_600), .now); to = min(day.addingTimeInterval(start * 3_600 + length), .now)
            hasOwnNight = await isOwn()
        }
    }

    private func isOwn() async -> Bool { let c = await model.correction(record); return c.night != nil || c.lay != nil || c.up != nil }
    /// Only what was really changed is kept, so that the rest still follows the recordings.
    private func save() {
        let night = seconds(asleep, awake), isNew = now.night.map { abs($0.lowerBound - night.lowerBound) >= 60 || abs($0.upperBound - night.upperBound) >= 60 } ?? true
        let from = Int(lay.timeIntervalSince1970), to = Int(up.timeIntervalSince1970), old = now.bed
        correct { c in
            if isNew { c.night = night }
            if abs((old?.lay ?? night.lowerBound) - from) >= 60 { c.lay = from }
            if abs((old?.up ?? night.upperBound) - to) >= 60 { c.up = to }
        }
    }

    private var nightRange: ClosedRange<Date> { day.addingTimeInterval(-12 * 3_600)...max(min(day.addingTimeInterval(18 * 3_600), .now), day) }
    private var dayRange: ClosedRange<Date> { day...max(min(day.addingTimeInterval(86_399), .now), day) }
    private func seconds(_ a: Date, _ b: Date) -> Range<Int> { let s = Int(a.timeIntervalSince1970); return s..<max(s + 1, Int(b.timeIntervalSince1970)) }

    private func correct(_ change: @escaping (inout Correction) -> Void) {
        Task {
            await model.correct(record, change)
            hasOwnNight = await isOwn()
        }
    }
}

private struct WorkoutEditor: View {
    let workout: WorkoutRow, canRemove: Bool
    let correct: (@escaping (inout Correction) -> Void) -> Void
    @State private var name = ""
    @FocusState private var isTyping: Bool

    var body: some View {
        let time = workout.startTs..<max(workout.startTs + 1, workout.endTs)
        HStack(spacing: 10) {
            TextField("Workout", text: $name).focused($isTyping).submitLabel(.done).onAppear { name = workout.sport.isEmpty ? "" : workout.name }
                .onChange(of: isTyping) { if !isTyping, name != workout.name { let n = name.trimmingCharacters(in: .whitespaces); correct { c in c.names.removeAll { $0.time.overlaps(time) }; c.names.append(.init(time: time, name: n)) } } }
            Text(verbatim: workout.startTs.clockTime).foregroundStyle(Color.soft).monospacedDigit()
            if canRemove {
                Button { correct { c in c.added.removeAll { $0.time.overlaps(time) }; c.names.removeAll { $0.time.overlaps(time) }; c.removed.append(time) } } label: { Image(systemName: "trash") }
                    .buttonStyle(.borderless).foregroundStyle(.red).accessibilityLabel("Remove workout")
            }
        }
        .lineLimit(1)
    }
}
