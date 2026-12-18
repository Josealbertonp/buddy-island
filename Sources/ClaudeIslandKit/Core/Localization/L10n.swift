import Foundation
import SwiftUI

/// UI language chosen in Settings.
public enum AppLanguage: String, Codable, CaseIterable, Sendable {
    case system, english, portuguese

    /// Shown in its own language so anyone can find it.
    public var displayName: String {
        switch self {
        case .system: L("System")
        case .english: "English"
        case .portuguese: "Português"
        }
    }
}

/// Lightweight runtime localization.
///
/// Source strings are English and are also the lookup keys. Portuguese (pt-BR) translations live in
/// `L10n+*.swift` tables. Format arguments use `%@` (pass values as `String`, e.g. `"\(n)"`).
/// The language can change at runtime: root views use `.id(language)` to re-render.
public enum L10n {
    /// Set from the main thread when settings load/change.
    nonisolated(unsafe) public static var language: AppLanguage = .system

    public static var isPortuguese: Bool {
        switch language {
        case .portuguese: true
        case .english: false
        // The language macOS picked *for this app* (honours per-app language in System Settings).
        // Bundles without pt localizations (e.g. the test runner) resolve to English.
        case .system: Bundle.main.preferredLocalizations.first?.lowercased().hasPrefix("pt") ?? false
        }
    }

    /// All pt-BR tables merged (later tables win on duplicate keys).
    static let portuguese: [String: String] = [ptUI, ptCore].reduce(into: [:]) { $0.merge($1) { _, new in new } }

    static func translate(_ key: String, portuguese pt: Bool? = nil) -> String {
        (pt ?? isPortuguese) ? (portuguese[key] ?? key) : key
    }
}

/// Localizes an English source string; `%@` placeholders are filled with `args` in order.
public func L(_ key: String, _ args: String...) -> String {
    let template = L10n.translate(key)
    guard !args.isEmpty else { return template }
    // Single pass over the template: values that themselves contain "%@" are never re-scanned.
    let parts = template.components(separatedBy: "%@")
    var out = parts[0]
    for (i, part) in parts.dropFirst().enumerated() {
        out += (i < args.count ? args[i] : "%@") + part
    }
    return out
}


/// Re-renders its content when the interface language changes (L() isn't observable by itself).
struct LanguageRoot<Content: View>: View {
    var model: AppModel
    @ViewBuilder var content: () -> Content

    var body: some View {
        content().id(model.settings.language)
    }
}
