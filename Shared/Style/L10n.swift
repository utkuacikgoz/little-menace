import Foundation
import MenaceCore

// Translations for text built in code. SwiftUI literals (`Text("Done")`, `Button("Skip")`, `Label("Share", …)`)
// are looked up by SwiftUI itself; anything passed around as a `String` (toasts, VoiceOver text, titles built
// from data, notification bodies, widget text) goes through `L` or `LF` instead. Keys are the English text,
// so a missing translation shows English. All keys live in Shared/Localizable.xcstrings (app and widget).

/// A plain string, translated.
func L(_ key: String) -> String {
    Bundle.main.localizedString(forKey: key, value: nil, table: "Localizable")
}

/// An interpolated string, translated: printf specifiers in the key (`%@` String, `%lld` Int, `%lf` Double).
func LF(_ key: String, _ args: CVarArg...) -> String {
    String(format: L(key), locale: Locale.current, arguments: args)
}

enum L10n {
    /// Points the core's text (`Loc`) at the catalog. Call before any core text is shown, in each process.
    static func install() {
        Loc.lookup = { L($0) }
    }
}
