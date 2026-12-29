import Observation
import os
import SwiftUI

/// The language of the app itself.
enum AppLanguage: String, CaseIterable, Identifiable {
    case system = "", english = "en", german = "de", french = "fr", spanish = "es", portuguese = "pt-BR", polish = "pl", russian = "ru", arabic = "ar", chinese = "zh-Hans", japanese = "ja", korean = "ko"

    static let key = "appLanguage"
    var id: String { rawValue }
    /// Languages are named in their own language, so everybody finds theirs.
    var name: String {
        switch self {
        case .system: tr("Same as this device")
        case .english: "English"
        case .german: "Deutsch"
        case .french: "Français"
        case .spanish: "Español"
        case .portuguese: "Português (Brasil)"
        case .polish: "Polski"
        case .russian: "Русский"
        case .arabic: "العربية"
        case .chinese: "简体中文"
        case .japanese: "日本語"
        case .korean: "한국어"
        }
    }

    /// Asked for with every text on screen, so it is kept in memory. A view that asks is drawn anew when another language is chosen.
    static var current: AppLanguage {
        watch.registrar.access(watch, keyPath: \.turn)
        return memory.withLock { $0.language }
    }
    private final class Watch: Observable, Sendable {
        let registrar = ObservationRegistrar()
        var turn: Int { 0 }
    }
    private static let watch = Watch()

    private struct Memory: Sendable {
        var language = AppLanguage(rawValue: UserDefaults.standard.string(forKey: AppLanguage.key) ?? "") ?? .system
        var locales: [AppLanguage: Locale] = [:]
        var bundles: [AppLanguage: Bundle] = [:]
    }
    private static let memory = OSAllocatedUnfairLock(initialState: Memory())

    /// Screens change at once. What iOS itself shows for the app, such as permission questions, follows at the next start.
    @MainActor static func choose(_ language: AppLanguage) {
        UserDefaults.standard.set(language.rawValue, forKey: key)
        watch.registrar.withMutation(of: watch, keyPath: \.turn) { memory.withLock { $0.language = language } }
        if language == .system { UserDefaults.standard.removeObject(forKey: "AppleLanguages") } else { UserDefaults.standard.set([language.rawValue], forKey: "AppleLanguages") }
        #if os(iOS)
        // Navigation bars and lists belong to the system, which would keep the old reading direction until the next start.
        UIView.appearance().semanticContentAttribute = language.layoutDirection == .rightToLeft ? .forceRightToLeft : .forceLeftToRight
        #endif
    }

    /// Dates and numbers keep the format of the user's region.
    var locale: Locale {
        guard self != .system else { return .autoupdatingCurrent }
        if let known = Self.memory.withLock({ $0.locales[self] }) { return known }
        let made = makeLocale()
        Self.memory.withLock { $0.locales[self] = made }
        return made
    }

    private func makeLocale() -> Locale {
        var parts = Locale.Components(locale: .current)
        parts.languageComponents = Locale.Language.Components(identifier: rawValue)
        if parts.languageComponents.region == nil { parts.languageComponents.region = Locale.current.region }
        return Locale(components: parts)
    }

    /// Arabic is read from right to left, so its screens are mirrored.
    var layoutDirection: LayoutDirection { locale.language.characterDirection == .rightToLeft ? .rightToLeft : .leftToRight }

    var bundle: Bundle {
        guard self != .system else { return .main }
        if let known = Self.memory.withLock({ $0.bundles[self] }) { return known }
        guard let path = Bundle.main.path(forResource: rawValue, ofType: "lproj"), let found = Bundle(path: path) else { return .main }
        Self.memory.withLock { $0.bundles[self] = found }
        return found
    }
}

extension [String] {
    /// One after the other, with the comma of the app's language.
    var listed: String {
        let code = AppLanguage.current.locale.language.languageCode?.identifier
        return joined(separator: code == "ar" ? "، " : code == "ja" || code == "zh" ? "、" : ", ")
    }
}

/// A text of the app in the language chosen for it, for everything that isn't written directly into a view.
func tr(_ text: String.LocalizationValue) -> String {
    let language = AppLanguage.current
    return String(localized: text, bundle: language.bundle, locale: language.locale)
}

extension FormatStyle where Self == Date.FormatStyle {
    /// Dates in the language of the app.
    static var inApp: Date.FormatStyle { Date.FormatStyle().locale(AppLanguage.current.locale) }
}
