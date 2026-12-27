import Engine
import PDFKit
import SwiftUI
import Vault
import Vision
import VisionKit

/// Reads the text of a lab report on this iPhone. Nothing is sent anywhere, and the pictures aren't kept.
enum LabScan {
    static func read(_ images: [CGImage]) async -> [BloodValue] {
        await Task.detached(priority: .userInitiated) { LabReport.values(images.flatMap(lines)) }.value
    }

    /// The pages of a PDF, or the one picture in the file.
    static func pages(_ url: URL) -> [CGImage] {
        guard let pdf = PDFDocument(url: url) else { return (try? Data(contentsOf: url)).flatMap(UIImage.init(data:)).flatMap(upright).map { [$0] } ?? [] }
        return (0..<min(pdf.pageCount, 12)).compactMap { pdf.page(at: $0) }.compactMap { p in
            let box = p.bounds(for: .mediaBox), scale = min(2_400 / max(box.width, box.height, 1), 4)
            return p.thumbnail(of: CGSize(width: box.width * scale, height: box.height * scale), for: .mediaBox).cgImage
        }
    }
    /// Turned the way it is looked at, and not larger than needed.
    static func upright(_ image: UIImage) -> CGImage? {
        let part = min(1, 3_000 / max(image.size.width, image.size.height, 1)), size = CGSize(width: image.size.width * part, height: image.size.height * part), f = UIGraphicsImageRendererFormat()
        f.scale = 1
        return UIGraphicsImageRenderer(size: size, format: f).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }.cgImage
    }

    /// The text comes in pieces. Those at the same height are one row of the table.
    private static func lines(_ image: CGImage) -> [String] {
        let ask = VNRecognizeTextRequest()
        ask.recognitionLevel = .accurate; ask.usesLanguageCorrection = false; ask.automaticallyDetectsLanguage = true
        guard (try? VNImageRequestHandler(cgImage: image).perform([ask])) != nil else { return [] }
        let pieces = (ask.results ?? []).compactMap { o in o.topCandidates(1).first.map { (box: o.boundingBox, text: $0.string) } }.sorted { $0.box.midY > $1.box.midY }
        var rows: [[(box: CGRect, text: String)]] = []
        for p in pieces {
            if let last = rows.last?.last, abs(last.box.midY - p.box.midY) < min(last.box.height, p.box.height) * 0.6 { rows[rows.count - 1].append(p) } else { rows.append([p]) }
        }
        return rows.map { $0.sorted { $0.box.minX < $1.box.minX }.map(\.text).joined(separator: "  ") }
    }
}

/// Apple's camera for paper: it finds the sheet and straightens it.
struct PaperCamera: UIViewControllerRepresentable {
    let done: ([CGImage]) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(done) }
    func makeUIViewController(context: Context) -> VNDocumentCameraViewController { let c = VNDocumentCameraViewController(); c.delegate = context.coordinator; return c }
    func updateUIViewController(_ c: VNDocumentCameraViewController, context: Context) {}

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let done: ([CGImage]) -> Void
        init(_ done: @escaping ([CGImage]) -> Void) { self.done = done }
        func documentCameraViewController(_ c: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) { done((0..<min(scan.pageCount, 12)).compactMap { LabScan.upright(scan.imageOfPage(at: $0)) }) }
        func documentCameraViewControllerDidCancel(_ c: VNDocumentCameraViewController) { done([]) }
        func documentCameraViewController(_ c: VNDocumentCameraViewController, didFailWithError error: Error) { done([]) }
    }
}

/// What was read, to be checked before any of it is kept.
struct CheckBlood: View {
    let found: [BloodValue]
    @Environment(Model.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var values: [Double?] = []
    @State private var isIn: [Bool] = []
    @State private var at = Date.now

    var body: some View {
        NavigationStack {
            SettingsForm(Text("Check the values"), mood: .clay) {
                SettingsSection { DatePicker("Day", selection: $at, in: ...Date.now, displayedComponents: .date) } footer: { Text("The day the blood was taken.") }
                if values.count == found.count {
                    SettingsSection {
                        ForEach(found.indices, id: \.self) { i in
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(verbatim: Blood.name(found[i].marker))
                                    if let r = Self.range(found[i]) { Text(verbatim: r).font(.footnote).foregroundStyle(Color.soft).monospacedDigit() }
                                }
                                Spacer(minLength: 6)
                                TextField("Result", value: $values[i], format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing).fontWeight(.semibold).monospacedDigit().frame(width: 72)
                                Text(verbatim: found[i].unit).font(.subheadline).foregroundStyle(Color.soft)
                                Toggle(Blood.name(found[i].marker), isOn: $isIn[i]).labelsHidden().switchTint()
                            }
                            .lineLimit(1).minimumScaleFactor(0.7).opacity(isIn[i] ? 1 : 0.5)
                        }
                    } footer: { Text("Compare every number with your report. Reading can go wrong, above all with commas. Switch off what isn't right.") }
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Add", action: add).disabled(!isIn.contains(true)) }
            }
        }
        .onAppear { values = found.map(\.value); isIn = found.map { _ in true } }
    }
    static func range(_ v: BloodValue) -> String? {
        if let l = v.low { return v.high.map { "\(l.formatted()) – \($0.formatted())" } ?? "> \(l.formatted())" }
        return v.high.map { "< \($0.formatted())" }
    }
    private func add() {
        let t = Int(at.timeIntervalSince1970), new = found.indices.compactMap { i -> Entry? in
            guard isIn[i], let value = values[i] else { return nil }
            var v = found[i]; v.value = value
            return Entry(.blood(v), at: t)
        }
        Task { await model.put(new); dismiss() }
    }
}
