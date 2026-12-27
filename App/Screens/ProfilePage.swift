import Engine
import PhotosUI
import SwiftUI

extension Model {
    func change(_ what: (inout Person) -> Void) { var p = person; what(&p); if p != person { let new = p; Task { await set(new) } } }
    func bind<T>(_ path: WritableKeyPath<Person, T>) -> Binding<T> { Binding { self.person[keyPath: path] } set: { v in self.change { $0[keyPath: path] = v } } }
    /// A measurement in the unit it is shown in. Zero stands for no answer.
    func bind(_ path: WritableKeyPath<Person, Double>, _ scale: Units.Scale, _ isImperial: Bool) -> Binding<Int> { Binding { scale.shown(self.person[keyPath: path], isImperial) } set: { v in self.change { $0[keyPath: path] = scale.kept(v, isImperial) } } }
    func bind(_ path: WritableKeyPath<Person, Double?>, _ isImperial: Bool) -> Binding<Int> { Binding { self.person[keyPath: path].map { Units.Scale.length.shown($0, isImperial) } ?? 0 } set: { v in self.change { $0[keyPath: path] = v == 0 ? nil : Units.Scale.length.kept(v, isImperial) } } }
    /// The resting pulse of the last weeks.
    var calmPulse: Double { let v = days.sorted { $0.key > $1.key }.prefix(28).compactMap { $0.value.daily.restingHr }; return v.isEmpty ? 60 : Double(v.reduce(0, +)) / Double(v.count) }
}

/// The person's picture. It lies beside their settings and in the same form, so a backup has it too.
@MainActor @Observable final class OwnPhoto {
    static let shared = OwnPhoto()
    private(set) var image: UIImage?
    @ObservationIgnored private let file = URL.applicationSupportDirectory.appending(path: "Health/settings/photo.json")
    private init() { read() }
    func read() { image = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([String: Data].self, from: $0)["jpeg"] }.flatMap(UIImage.init) }

    func take(_ item: PhotosPickerItem) async {
        guard let data = try? await item.loadTransferable(type: Data.self), let full = UIImage(data: data) else { return }
        // Small and square. That also leaves out where and when it was taken.
        let side = 480.0, scale = side / min(full.size.width, full.size.height), size = CGSize(width: full.size.width * scale, height: full.size.height * scale)
        let f = UIGraphicsImageRendererFormat(); f.scale = 1
        let small = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: f).image { _ in full.draw(in: CGRect(x: (side - size.width) / 2, y: (side - size.height) / 2, width: size.width, height: size.height)) }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let jpeg = small.jpegData(compressionQuality: 0.85) { try? JSONEncoder().encode(["jpeg": jpeg]).write(to: file, options: .atomic) }
        image = small
    }
    func remove() { try? FileManager.default.removeItem(at: file); image = nil }
}

struct PhotoButton: View {
    var size: CGFloat = 104
    /// Without words below it. The photo is then removed by holding it.
    var isAlone = false
    private let photo = OwnPhoto.shared
    @State private var picked: PhotosPickerItem?

    var body: some View {
        VStack(spacing: 6) {
            PhotosPicker(selection: $picked, matching: .images) {
                Group {
                    if let image = photo.image { Image(uiImage: image).resizable().scaledToFill() }
                    else { Image(systemName: "person.fill").font(.system(size: size * 0.42)).foregroundStyle(Color.soft).frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.homeCard) }
                }
                .frame(width: size, height: size).clipShape(.circle).contentShape(.circle)
            }
            .buttonStyle(.plain).accessibilityLabel(photo.image == nil ? "Choose a photo" : "Change the photo")
            .contextMenu { if photo.image != nil { Button("Remove the photo", systemImage: "trash", role: .destructive) { withAnimation(.fade) { photo.remove() } } } }
            if isAlone { EmptyView() }
            else if photo.image == nil { Text("Choose a photo").font(.subheadline).foregroundStyle(Color.soft) }
            else { Button("Remove the photo") { withAnimation(.fade) { photo.remove() } }.buttonStyle(.plain).font(.subheadline).foregroundStyle(Color.soft) }
        }
        .frame(maxWidth: .infinity)
        .onChange(of: picked) { if let picked { Task { await photo.take(picked); self.picked = nil } } }
    }
}

/// Who the person is, on one screen. What is rarely changed lies one tap further.
struct ProfilePage: View {
    @Environment(Model.self) private var model
    @AppStorage(Units.body) private var units = Units.automatic

    var body: some View {
        let p = model.person, isImperial = Units.isImperial(Units.body)
        SettingsForm(Text("Profile")) {
            HStack(spacing: 16) {
                PhotoButton(size: 72, isAlone: true).fixedSize()
                VStack(alignment: .leading, spacing: 2) {
                    LargeName()
                    Text("\(Int(p.age())) years old").font(.subheadline).foregroundStyle(Color.soft)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 6).padding(.bottom, -8)
            SettingsSection {
                BornRow()
                SexRow()
                RowPicker("Height", selection: model.bind(\.heightCm, .height, isImperial)) { rows(.height, 120...230, isImperial) }
                RowPicker("Weight", selection: model.bind(\.weightKg, .weight, isImperial)) { rows(.weight, 30...220, isImperial) }
            }
            SettingsSection {
                PageLink { MeasuresPage() } label: { row("Body measurements", "ruler.fill", .steps, p.tapeFat.map { "≈ \($0.digits(0)) %" }) }
                PageLink { ZonesPage() } label: { row("Heart rate zones", "heart.fill", .heart, p.zoneStarts == nil ? tr("Automatic") : tr("Your own")) }
                PageLink { StepsPage() } label: { row("Steps", "figure.walk", .health, p.stepScale.map { "\(Int(($0 * 100).rounded())) %" } ?? tr("Automatic")) }
                PageLink { UnitsPage() } label: { row("Units", "scalemass.fill", .strain, isImperial ? "lb, ft" : "kg, cm") }
                HStack(spacing: 14) { RowIcon("sunrise.fill", .stress); RowPicker("Day begins", selection: Binding { p.countsFromMidnight == true } set: { v in model.change { $0.countsFromMidnight = v } }) { Text("When you fall asleep").tag(false); Text("At midnight").tag(true) } }
            } footer: { Text("WHOOP counts strain and steps from one night's sleep to the next. Changes here count for the last seven days and from now on.") }
        }
    }

    private func row(_ name: LocalizedStringKey, _ icon: String, _ tone: Tone, _ value: String?) -> some View {
        HStack(spacing: 14) { RowIcon(icon, tone); LabeledContent(name) { if let value { Text(verbatim: value).monospacedDigit() } } }.lineLimit(1).minimumScaleFactor(0.75)
    }
}

/// The name as large as a title, to be written right there.
private struct LargeName: View {
    @AppStorage(OwnName.key) private var name = ""
    var body: some View {
        TextField("Name", text: $name, prompt: Text("Your name").foregroundStyle(Color.soft)).font(.title2.weight(.bold)).textContentType(.givenName).submitLabel(.done).onSubmit { name = OwnName.tidy(name) }
    }
}

private struct MeasuresPage: View {
    @Environment(Model.self) private var model
    var body: some View {
        let p = model.person, isImperial = Units.isImperial(Units.body)
        SettingsForm(Text("Body measurements")) {
            SettingsSection {
                measure("Waist", \.waistCm, 50...180, isImperial)
                measure("Neck", \.neckCm, 25...60, isImperial)
                if p.sex != "male" { measure("Hip", \.hipCm, 60...180, isImperial) }
                if let fat = p.tapeFat { LabeledContent("Body fat") { Text(verbatim: "≈ \(fat.digits(0)) %") } }
            } footer: { Text("Your waist makes fitness and body age better. With waist and neck, and hip for women, body fat can be estimated, to about 4 points.") }
        }
    }
    private func measure(_ name: LocalizedStringKey, _ path: WritableKeyPath<Person, Double?>, _ range: ClosedRange<Double>, _ isImperial: Bool) -> some View {
        RowPicker(name, selection: model.bind(path, isImperial)) { Text("No answer").tag(0); rows(.length, range, isImperial) }
    }
}

private struct UnitsPage: View {
    @AppStorage(Units.body) private var units = Units.automatic
    @AppStorage(Units.distance) private var distance = Units.automatic
    @AppStorage(Units.warmth) private var warmth = Units.automatic
    var body: some View {
        SettingsForm(Text("Units")) {
            SettingsSection {
                RowPicker("Body", selection: $units) { Text("Automatic").tag(Units.automatic); Text(verbatim: "kg, cm").tag(Units.metric); Text(verbatim: "lb, ft").tag(Units.imperial) }
                RowPicker("Distance", selection: $distance) { Text("Automatic").tag(Units.automatic); Text(verbatim: "km").tag(Units.metric); Text(verbatim: "mi").tag(Units.imperial) }
                RowPicker("Temperature", selection: $warmth) { Text("Automatic").tag(Units.automatic); Text(verbatim: "°C").tag(Units.metric); Text(verbatim: "°F").tag(Units.imperial) }
            }
        }
    }
}

@MainActor private func rows(_ scale: Units.Scale, _ range: ClosedRange<Double>, _ isImperial: Bool) -> some View {
    ForEach(scale.all(range, isImperial), id: \.self) { Text(verbatim: scale.text($0, isImperial)).tag($0) }
}

/// Name, birthday and sex.
struct PersonFields: View { var body: some View { SettingsSection { NameField(); BornRow(); SexRow() } } }

private struct BornRow: View {
    @Environment(Model.self) private var model
    var body: some View {
        let c = Calendar(identifier: .gregorian), now = Date.now
        DatePicker("Born", selection: model.bind(\.birthday), in: (c.date(byAdding: .year, value: -110, to: now) ?? now)...(c.date(byAdding: .year, value: -10, to: now) ?? now), displayedComponents: .date).padding(.vertical, -4)
    }
}
private struct SexRow: View {
    @Environment(Model.self) private var model
    var body: some View { RowPicker("Sex", selection: model.bind(\.sex)) { Text("No answer").tag("nonbinary"); Text("Female").tag("female"); Text("Male").tag("male") } }
}

/// The page about the person in the introduction begins with this.
struct AboutFields: View {
    var body: some View { PhotoButton(size: 76); PersonFields() }
}

/// And goes on with this: the numbers of the body, on the same page.
struct BodyFields: View {
    @Environment(Model.self) private var model
    @AppStorage(Units.body) private var units = Units.automatic

    var body: some View {
        let isImperial = Units.isImperial(Units.body)
        SettingsSection {
            Picker("Units", selection: Binding { isImperial ? Units.imperial : .metric } set: { units = $0 }) { Text(verbatim: "kg, cm").tag(Units.metric); Text(verbatim: "lb, ft").tag(Units.imperial) }.pickerStyle(.segmented)
            RowPicker("Height", selection: model.bind(\.heightCm, .height, isImperial)) { rows(.height, 120...230, isImperial) }
            RowPicker("Weight", selection: model.bind(\.weightKg, .weight, isImperial)) { rows(.weight, 30...220, isImperial) }
            RowPicker("Waist", selection: model.bind(\.waistCm, isImperial)) { Text("No answer").tag(0); rows(.length, 50...180, isImperial) }
        }
    }
}

struct ZonesPage: View {
    @Environment(Model.self) private var model

    var body: some View {
        let p = model.person, live = LiveWorkout(person: p, resting: model.calmPulse, highest: nil), starts = (1...5).map { live.start(of: $0) }
        SettingsForm(Text("Heart rate zones")) {
            SettingsSection {
                RowPicker("Highest heart rate", selection: Binding { p.maxHeartRate.map(Int.init) ?? 0 } set: { v in model.change { $0.maxHeartRate = v == 0 ? nil : Double(v) } }) {
                    Text("Automatic").tag(0)
                    ForEach(140...230, id: \.self) { Text("\($0) bpm").tag($0) }
                }
            } footer: { Text("Only enter it if you know it. Otherwise the app starts from your age and learns from your workouts.") }
            SettingsSection {
                Toggle("Own zones", isOn: Binding { p.zoneStarts != nil } set: { on in model.change { $0.zoneStarts = on ? starts : nil } }).switchTint()
                ForEach(1...5, id: \.self) { z in
                    if p.zoneStarts == nil { LabeledContent { Text("from \(starts[z - 1]) bpm").monospacedDigit() } label: { Text("Zone \(z)") } }
                    else {
                        // A zone always begins above the one before it.
                        Stepper(value: Binding { starts[z - 1] } set: { v in model.change { $0.zoneStarts?[z - 1] = v } }, in: (z == 1 ? 60 : starts[z - 2] + 1)...max(z == 5 ? 225 : starts[z] - 1, z == 1 ? 60 : starts[z - 2] + 1)) {
                            HStack { Text("Zone \(z)"); Spacer(minLength: 4); Text("from \(starts[z - 1]) bpm").foregroundStyle(Color.soft).monospacedDigit() }.lineLimit(1).minimumScaleFactor(0.7)
                        }
                    }
                }
            } footer: { Text("The zones WHOOP uses lie between your resting and your highest heart rate. Strain is not changed by zones of your own.") }
        }
    }
}

struct StepsPage: View {
    @Environment(Model.self) private var model
    @AppStorage(PhoneSteps.key) private var usesPhone = false

    var body: some View {
        let isFour = model.strap.paired?.family == "whoop4", scale = Int(((model.person.stepScale ?? 1) * 100).rounded())
        let today = Calendar.current.startOfDay(for: .now)
        SettingsForm(Text("Steps")) {
            VStack(spacing: 10) {
                if let r = model.days[today], let pace = model.stepsPace(on: today, r) { PaceTile(pace: pace, day: today) }
                WeeksCard(nil, tone: .steps, value: { r in r.day == Model.key(.now) ? nil : r.daily.steps.map(Double.init) }) { $0.digits(0) }
                SpanTiles(growsToday: true, value: { $0.daily.steps.map(Double.init) }) { $0.digits(0) }
            }
            let place = model.person.place ?? .wrist
            SettingsSection {
                RowPicker("Worn on", selection: Binding { place } set: { p in Task { await model.set(place: p); if p != .wrist, !usesPhone { usesPhone = true } } }) { Text("Wrist").tag(Person.Place.wrist); Text("Upper arm").tag(Person.Place.arm); Text("Elsewhere").tag(Person.Place.elsewhere) }
            } footer: { Text("Away from the wrist the band moves differently and counts other steps. How much that is gets learned from your iPhone.") }
            if isFour || place != .wrist {
                SettingsSection {
                    Toggle("Learn from this iPhone", isOn: $usesPhone).switchTint().onChange(of: usesPhone) { if usesPhone { Task { await model.countSteps() } } }
                    if usesPhone { LabeledContent("Days compared") { Text(verbatim: "\(model.learned)") } }
                } footer: { !isFour ? Text("It takes three days on which you carry your iPhone and wear the band.") : Text("A WHOOP 4.0 doesn't count steps, so they are estimated from how much your arm moves. How much that is worth is learned from the steps your iPhone counts. It takes three days on which you carry both.") }
            }
            SettingsSection {
                Stepper(value: Binding { scale } set: { v in model.change { $0.stepScale = v == 100 ? nil : Double(v) / 100 } }, in: 10...300, step: 5) {
                    HStack { Text("Adjust"); Spacer(minLength: 4); Text(verbatim: "\(scale) %").foregroundStyle(Color.soft).monospacedDigit() }
                }
            } footer: { Text("If the steps are always too many or too few: walk 1,000 steps and see how many are added. With 1,250, set 80 %.") }
        }
    }
}
