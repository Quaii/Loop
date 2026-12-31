import SwiftUI
import WhoopProtocol

/// What each band can measure, and how sure the app can be of it. One band at a time, starting with the person's own.
struct AbilitiesPage: View {
    @Environment(Model.self) private var model
    @Environment(\.tones) private var tones
    @State private var picked: Kind?

    private enum Kind: Int, CaseIterable, Identifiable {
        case four, five, mg
        var id: Self { self }
        var name: String { switch self { case .four: "4.0"; case .five: "5.0"; case .mg: "MG" } }
        var family: String { (self == .four ? DeviceFamily.whoop4 : .whoop5).rawValue }
    }
    private enum Can: CaseIterable {
        case yes, estimate, trial, no
        var name: LocalizedStringKey { switch self { case .yes: "Measured by the band"; case .estimate: "Estimated from it"; case .trial: "Experimental"; case .no: "Not possible" } }
    }
    private struct Ability: Identifiable { let id: String, name: LocalizedStringKey, icon: String, tone: Tone, can: [Can] }

    private static let all: [Ability] = [
        .init(id: "pulse", name: "Heart rate", icon: "heart.fill", tone: .heart, can: [.yes, .yes, .yes]),
        .init(id: "hrv", name: "HRV", icon: "waveform.path.ecg", tone: .health, can: [.yes, .yes, .yes]),
        .init(id: "temperature", name: "Skin temperature", icon: "thermometer.medium", tone: .stress, can: [.estimate, .yes, .yes]),
        .init(id: "steps", name: "Steps", icon: "figure.walk", tone: .steps, can: [.estimate, .yes, .yes]),
        .init(id: "alarm", name: "Alarm", icon: "alarm.fill", tone: .stress, can: [.yes, .trial, .trial]),
        .init(id: "tap", name: "Double tap", icon: "hand.tap.fill", tone: .sleep, can: [.yes, .yes, .yes]),
        .init(id: "sleep", name: "Sleep stages", icon: "moon.fill", tone: .sleep, can: [.estimate, .estimate, .estimate]),
        .init(id: "scores", name: "Recovery and strain", icon: "arrow.clockwise.heart.fill", tone: .health, can: [.estimate, .estimate, .estimate]),
        .init(id: "breath", name: "Breathing rate", icon: "lungs.fill", tone: .strain, can: [.estimate, .estimate, .estimate]),
        .init(id: "stress", name: "Stress", icon: "bolt.fill", tone: .stress, can: [.estimate, .estimate, .estimate]),
        .init(id: "energy", name: "Energy", icon: "flame.fill", tone: .strain, can: [.estimate, .estimate, .estimate]),
        .init(id: "workouts", name: "Workouts", icon: "figure.run", tone: .strain, can: [.estimate, .estimate, .estimate]),
        .init(id: "ecg", name: "ECG", icon: "waveform.path.ecg.rectangle.fill", tone: .heart, can: [.no, .no, .trial]),
        .init(id: "oxygen", name: "Blood oxygen", icon: "drop.fill", tone: .heart, can: [.no, .trial, .trial]),
        .init(id: "pressure", name: "Blood pressure", icon: "gauge.with.needle.fill", tone: .strain, can: [.no, .no, .no]),
    ]

    private var own: Kind? { model.strap.paired.map { $0.family == DeviceFamily.whoop4.rawValue ? .four : $0.model == "MG" ? .mg : .five } }

    var body: some View {
        let kind = picked ?? own ?? .five
        SettingsForm(Text("What the band can do")) {
            VStack(spacing: 14) {
                ZStack { BandPicture(family: kind.family, height: 150).id(kind.family).transition(.opacity) }.frame(height: 160)
                Picker("Band", selection: Binding { kind } set: { k in withAnimation(.fade) { picked = k } }) { ForEach(Kind.allCases) { Text(verbatim: $0.name).tag($0) } }.pickerStyle(.segmented).labelsHidden()
            }
            ForEach(Can.allCases, id: \.self) { can in
                let some = Self.all.filter { $0.can[kind.rawValue] == can }
                if !some.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(can.name).font(.subheadline.weight(.semibold)).foregroundStyle(Color.soft).padding(.leading, 6).accessibilityAddTraits(.isHeader)
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 2), spacing: 10) { ForEach(some) { tile($0, isOff: can == .no) } }
                    }
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                Text("Good to know").font(.subheadline.weight(.semibold)).foregroundStyle(Color.soft).padding(.leading, 6).accessibilityAddTraits(.isHeader)
                note("One app at a time", "link", "While WHOOP, NOOP or a similar app is connected to the band, nothing arrives here.")
                note("Careful with updates", "arrow.down.circle.fill", "From firmware 50.43 on, a band keeps its recordings from other apps. Don't update the band in the WHOOP app if you want to use it here.")
                note("Blood oxygen", "drop.fill", "Some 5.0 and MG bands send a percentage for the night, others don't. How exact it is isn't known. With a 4.0 only days imported from WHOOP have it.")
                note("Not a medical check", "cross.case.fill", "All values are estimates for everyday life.")
            }
        }
        .haptic(.selection, trigger: picked)
    }

    private func tile(_ a: Ability, isOff: Bool) -> some View {
        HStack(spacing: 10) {
            Image(systemName: a.icon).font(.body.weight(.medium)).foregroundStyle(isOff ? Color.soft : tones(a.tone)).frame(width: 26).accessibilityHidden(true)
            Text(a.name).font(.subheadline.weight(.medium)).foregroundStyle(isOff ? Color.soft : .primary).lineLimit(1).minimumScaleFactor(0.65).frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 12).frame(height: 52).cardSurface().opacity(isOff ? 0.6 : 1).accessibilityElement(children: .combine)
    }

    private func note(_ title: LocalizedStringKey, _ icon: String, _ text: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) { Image(systemName: icon).foregroundStyle(Color.soft).accessibilityHidden(true); Text(title) }.font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
            Text(text).font(.subheadline).foregroundStyle(Color.soft).fixedSize(horizontal: false, vertical: true)
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading).cardSurface().accessibilityElement(children: .combine)
    }
}
