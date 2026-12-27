import UIKit
import UniformTypeIdentifiers

extension UTType {
    /// A backup of the NOOP app, and one of this app. Info.plist tells iOS about both, which is what makes the filter work.
    static let noopBackup = UTType(filenameExtension: "noopbak") ?? UTType(importedAs: "local.pulse.noopbak")
    /// Covers .loop and the endings from before 0.19, as project.yml declares them.
    static let loopBackup = UTType(exportedAs: "local.pulse.backup")
}

/// Apple's file picker, shown directly. Two of SwiftUI's own on one page get mixed up, and then the wrong kinds of files can be picked.
@MainActor enum FilePicker {
    private static var current: Listener?

    /// - Parameter copies: hands over a copy, also of a file that is still in iCloud. Folders can't be copied.
    static func pick(_ types: [UTType], copies: Bool = true) async -> URL? {
        guard current == nil, var top = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first?.rootViewController else { return nil }
        while let next = top.presentedViewController, !next.isBeingDismissed { top = next }
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: copies)
        picker.shouldShowFileExtensions = true
        #if DEBUG
        // To look at a folder of the simulator: -pickFrom <path>
        if let p = UserDefaults.standard.string(forKey: "pickFrom") { picker.directoryURL = URL(fileURLWithPath: p, isDirectory: true) }
        #endif
        return await withCheckedContinuation { c in
            let l = Listener { current = nil; c.resume(returning: $0) }
            current = l
            picker.delegate = l; picker.presentationController?.delegate = l
            top.present(picker, animated: true)
        }
    }

    private final class Listener: NSObject, UIDocumentPickerDelegate, UIAdaptivePresentationControllerDelegate {
        private var done: ((URL?) -> Void)?
        init(_ done: @escaping (URL?) -> Void) { self.done = done }
        /// Swiping it away and cancelling may both be told. Only the first counts.
        private func end(_ url: URL?) { let d = done; done = nil; d?(url) }
        func documentPicker(_ c: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) { end(urls.first) }
        func documentPickerWasCancelled(_ c: UIDocumentPickerViewController) { end(nil) }
        func presentationControllerDidDismiss(_ p: UIPresentationController) { end(nil) }
    }
}
