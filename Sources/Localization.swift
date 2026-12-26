import Foundation

// MARK: - Lingue
//
// Il testo italiano nel codice è anche la chiave. Le altre lingue stanno in
// Resources/<lingua>.lproj/Localizable.strings; scripts/check-strings.py controlla che siano complete.

enum Localization {
    /// L'inglese è il primo: si usa quando la lingua del Mac non è tra queste.
    static let languages: [(code: String, name: String)] = [
        ("en", "English"), ("it", "Italiano"), ("es", "Español"), ("fr", "Français"), ("de", "Deutsch"),
        ("pt-BR", "Português (Brasil)"), ("ru", "Русский"), ("ja", "日本語"), ("zh-Hans", "简体中文")
    ]
    private static let key = "language"

    /// Lingua scelta nell'app; nil per seguire il Mac.
    static var choice: String? {
        get { UserDefaults.standard.string(forKey: key).flatMap { code in languages.contains { $0.code == code } ? code : nil } }
        set {
            UserDefaults.standard.set(newValue, forKey: key)
            // Menu e finestre di macOS cambiano lingua alla riapertura dell'app.
            if let newValue { UserDefaults.standard.set([newValue], forKey: "AppleLanguages") }
            else { UserDefaults.standard.removeObject(forKey: "AppleLanguages") }
            bundle = load()
        }
    }

    static var current: String { choice ?? match(Locale.preferredLanguages) }
    static var locale: Locale { Locale(identifier: current) }

    static func match(_ preferred: [String]) -> String {
        for language in preferred {
            let wanted = Locale.Language(identifier: language)
            if let found = languages.first(where: {
                let own = Locale.Language(identifier: $0.code)
                return own.languageCode == wanted.languageCode && own.script == wanted.script
            }) { return found.code }
        }
        return "en"
    }

    private static var bundle: Bundle? = load()
    private static func load() -> Bundle? {
        Bundle.main.path(forResource: current, ofType: "lproj").flatMap(Bundle.init(path:))
    }

    static func text(_ key: String, _ arguments: [String]) -> String {
        let format = bundle?.localizedString(forKey: key, value: key, table: nil) ?? key
        return arguments.isEmpty ? format : String(format: format, arguments: arguments)
    }
}

/// Testo nella lingua dell'app. I valori si inseriscono al posto di %@.
func L(_ key: String, _ arguments: String...) -> String { Localization.text(key, arguments) }
