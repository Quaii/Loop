import SwiftUI

/// The people whose work this app stands on.
struct CreditsPage: View {
    private struct Maker: Identifiable { let user: String, project: String, part: LocalizedStringKey; var id: String { user } }
    private static let first = Maker(user: "ryanbr", project: "noop", part: "Where it all began")
    private static let others = [
        Maker(user: "DX23876", project: "noop_forge", part: "Protocol and calculations"), Maker(user: "b-nnett", project: "goose", part: "WHOOP 5.0 and MG"),
        Maker(user: "johnmiddleton12", project: "my-whoop", part: "WHOOP 4.0"), Maker(user: "OpenStrap", project: "edge", part: "Reading the ECG"), Maker(user: "majcheradam", project: "whoop-formulas", part: "Formulas of the scores"), Maker(user: "kbank918", project: "BioLog", part: "Strain and regularity"),
    ]

    var body: some View {
        SettingsForm(Text("Credits")) {
            VStack(spacing: 10) {
                link(Self.first) {
                    HStack(spacing: 14) {
                        Face(user: Self.first.user, size: 58)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: "NOOP").font(.title3.weight(.bold))
                            Text(verbatim: "@\(Self.first.user)").font(.subheadline).foregroundStyle(Color.soft)
                            Text(Self.first.part).font(.subheadline)
                        }
                        Spacer(minLength: 0)
                        arrow
                    }
                    .padding(16).cardSurface()
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 2), spacing: 10) {
                    ForEach(Self.others) { m in link(m) { card(m.project, "@\(m.user)", m.part) { Face(user: m.user, size: 36) } } }
                }
                Link(destination: URL(string: "https://open-meteo.com")!) {
                    HStack(spacing: 10) {
                        Sign(icon: "cloud.sun.fill", size: 36)
                        VStack(alignment: .leading, spacing: 1) { Text(verbatim: "Open-Meteo").font(.subheadline.weight(.semibold)); Text("Weather").font(.caption).foregroundStyle(Color.soft) }.frame(maxWidth: .infinity, alignment: .leading)
                        arrow
                    }
                    .padding(12).padding(.trailing, 4).cardSurface()
                }
                .buttonStyle(CardPress()).accessibilityElement(children: .combine)
            }
            .lineLimit(1).minimumScaleFactor(0.7)
            SettingsSection { PageLink { LicensesPage() } label: { Text("Licenses") } } footer: { Text("Loop is not made by WHOOP and has no connection to it. It is not a medical device.") }
        }
    }

    private var arrow: some View { Image(systemName: "arrow.up.forward").font(.caption.weight(.bold)).foregroundStyle(.tertiary).accessibilityHidden(true) }

    /// The name stands beside the picture, and below both what comes from it.
    private func card(_ project: String, _ user: String, _ part: LocalizedStringKey, @ViewBuilder _ face: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 10) {
                face()
                VStack(alignment: .leading, spacing: 1) { Text(verbatim: project).font(.subheadline.weight(.semibold)); Text(verbatim: user).font(.caption).foregroundStyle(Color.soft) }.frame(maxWidth: .infinity, alignment: .leading)
            }
            Text(part).font(.footnote)
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading).cardSurface()
    }

    private func link(_ m: Maker, @ViewBuilder _ label: () -> some View) -> some View {
        Link(destination: URL(string: "https://github.com/\(m.user)/\(m.project)")!, label: label).buttonStyle(CardPress()).accessibilityElement(children: .combine)
    }
}

/// The picture from the person's GitHub profile. Without a connection it is the first letter.
struct Face: View {
    let user: String, size: CGFloat
    var body: some View {
        AsyncImage(url: URL(string: "https://github.com/\(user).png?size=\(Int(size * 3))"), transaction: Transaction(animation: .fade)) { phase in
            if let image = phase.image { image.resizable().scaledToFill() }
            else { Text(verbatim: user.prefix(1).uppercased()).font(.system(size: size * 0.42, weight: .semibold)).foregroundStyle(Color.soft).frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.primary.opacity(0.08)) }
        }
        .frame(width: size, height: size).clipShape(.circle).accessibilityHidden(true)
    }
}
private struct Sign: View {
    let icon: String, size: CGFloat
    var body: some View { Image(systemName: icon).font(.system(size: size * 0.42)).foregroundStyle(Color.soft).frame(width: size, height: size).background(Color.primary.opacity(0.08), in: .circle).accessibilityHidden(true) }
}

/// Which license each part is under. A tap opens its whole text.
struct LicensesPage: View {
    private enum License: String {
        case polyform = "PolyForm Noncommercial", mit = "MIT", openData = "CC BY 4.0"
    }
    private struct Work: Identifiable {
        let name: String, by: String, user: String?, license: License, file: String?, use: LocalizedStringKey
        /// Lines that have to go with every copy.
        var notice: [String] = []
        var id: String { name }
    }
    private static let noop = "Required Notice: Copyright 2026 NoopApp", forge = "Required Notice: Copyright 2026 DX23876 (NOOP Forge) – https://github.com/DX23876/noop_forge"
    private static let works = [
        Work(name: "NOOP", by: "@ryanbr", user: "ryanbr", license: .polyform, file: "LICENSE", use: "Where it all began", notice: [noop]),
        Work(name: "NOOP Forge", by: "@DX23876", user: "DX23876", license: .polyform, file: "LICENSE", use: "Protocol and calculations", notice: [noop, forge]),
        Work(name: "BioLog", by: "@kbank918", user: "kbank918", license: .polyform, file: "LICENSE", use: "Strain and regularity", notice: [noop]),
        Work(name: "OpenStrap", by: "@OpenStrap", user: "OpenStrap", license: .mit, file: "OpenStrap-LICENSE.txt", use: "Reading the ECG"),
        Work(name: "whoop-formulas", by: "@majcheradam", user: "majcheradam", license: .mit, file: "whoop-formulas-LICENSE.txt", use: "Formulas of the scores"),
        Work(name: "Aura", by: "@gdorgian", user: "gdorgian", license: .polyform, file: "LICENSE", use: "Its icon on the import page",
             notice: [noop, "Required Notice: Copyright 2026 DX23876 (NOOP Forge) – https://github.com/DX23876/noop", "Required Notice: Copyright 2026 gdorgian (Aura) – https://github.com/gdorgian/aura – https://x.com/Busy__K"]),
        Work(name: "Zhoop", by: "@hackyguru", user: "hackyguru", license: .polyform, file: "LICENSE", use: "Its icon on the import page", notice: [noop]),
        Work(name: "Atria", by: "@adidshaft", user: "adidshaft", license: .mit, file: "Atria-LICENSE.txt", use: "Its icon on the import page"),
        Work(name: "Open-Meteo", by: "open-meteo.com", user: nil, license: .openData, file: nil, use: "Weather"),
    ]

    var body: some View {
        SettingsForm(Text("Licenses")) {
            NavigationLink { LicenseText(title: "Loop", file: "LICENSE", notice: [Self.noop, Self.forge]) } label: {
                VStack(alignment: .leading, spacing: 8) {
                    HStack { Text(verbatim: "Loop").font(.title3.weight(.bold)); Spacer(minLength: 8); badge(.polyform) }
                    Text("Loop contains parts of NOOP and NOOP Forge. That is why it may be used and passed on, but not to earn money.").font(.subheadline).foregroundStyle(Color.soft).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                }
                .padding(16).frame(maxWidth: .infinity, alignment: .leading).cardSurface()
            }
            .buttonStyle(CardPress())
            VStack(spacing: 10) {
                ForEach(Self.works) { w in
                    if let file = w.file { NavigationLink { LicenseText(title: w.name, file: file, notice: w.notice) } label: { card(w) }.buttonStyle(CardPress()) }
                    else { Link(destination: URL(string: "https://creativecommons.org/licenses/by/4.0/")!) { card(w) }.buttonStyle(CardPress()) }
                }
            }
            VStack(alignment: .leading, spacing: 12) {
                fact("dot.radiowaves.left.and.right", "How the bands speak was learned from my-whoop and goose. No code was taken from them.")
                fact("photo", "The pictures of the bands and of the battery pack belong to WHOOP, Inc.")
                fact("sparkles", "The logos of the services for the coach belong to their companies.")
            }
            .padding(16).frame(maxWidth: .infinity, alignment: .leading).cardSurface()
        }
    }

    private func card(_ w: Work) -> some View {
        HStack(spacing: 12) {
            if let user = w.user { Face(user: user, size: 40) } else { Sign(icon: "cloud.sun.fill", size: 40) }
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 6) { Text(verbatim: w.name).font(.headline).layoutPriority(1); Text(verbatim: w.by).font(.footnote).foregroundStyle(Color.soft) }
                Text(w.use).font(.footnote).foregroundStyle(Color.soft)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            badge(w.license, isShort: true)
        }
        .lineLimit(1).minimumScaleFactor(0.7).padding(14).frame(maxWidth: .infinity, alignment: .leading).cardSurface().accessibilityElement(children: .combine)
    }
    private func badge(_ l: License, isShort: Bool = false) -> some View {
        Text(verbatim: isShort && l == .polyform ? "PolyForm" : l.rawValue).font(.caption.weight(.semibold)).lineLimit(1).fixedSize().padding(.horizontal, 9).frame(height: 24).background(Color.primary.opacity(0.1), in: .capsule)
    }
    private func fact(_ icon: String, _ text: LocalizedStringKey) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) { Image(systemName: icon).foregroundStyle(Color.soft).frame(width: 22).accessibilityHidden(true); Text(text).fixedSize(horizontal: false, vertical: true) }.font(.subheadline)
    }
}

/// A license to read: its headings as headings and its paragraphs as paragraphs, not the bare file.
private struct LicenseText: View {
    let title: String, file: String, notice: [String]

    private enum Piece { case heading(String), words(String) }
    private var pieces: [Piece] {
        let name = file as NSString, url = Bundle.main.url(forResource: name.deletingPathExtension, withExtension: name.pathExtension.isEmpty ? nil : name.pathExtension)
        let text = url.flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
        return text.replacingOccurrences(of: "\r", with: "").components(separatedBy: "\n\n").compactMap { part in
            // The file breaks its lines at a fixed width. Here they run as wide as the screen is.
            let line = part.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: " ")
            guard !line.isEmpty else { return nil }
            return line.hasPrefix("#") ? .heading(line.trimmingCharacters(in: CharacterSet(charactersIn: "# "))) : .words(line)
        }
    }

    var body: some View {
        SettingsForm(Text(verbatim: title)) {
            if !notice.isEmpty { VStack(alignment: .leading, spacing: 8) { ForEach(notice, id: \.self) { Text(verbatim: $0) } }.font(.subheadline.weight(.medium)).padding(16).frame(maxWidth: .infinity, alignment: .leading).cardSurface() }
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Array(pieces.enumerated()), id: \.offset) { i, p in
                    switch p {
                    case .heading(let t): Text(verbatim: t).font(.headline).padding(.top, i == 0 ? 0 : 10).accessibilityAddTraits(.isHeader)
                    case .words(let t): Text((try? AttributedString(markdown: t)) ?? AttributedString(t)).font(.subheadline).foregroundStyle(Color.soft).lineSpacing(3)
                    }
                }
            }
            .textSelection(.enabled).padding(16).frame(maxWidth: .infinity, alignment: .leading).cardSurface()
        }
        .environment(\.layoutDirection, .leftToRight)
    }
}
