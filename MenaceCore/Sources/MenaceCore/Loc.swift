import Foundation

/// Translation hook for user-facing text produced by the core. Keys are the English text itself,
/// so with the default identity lookup (tests, Linux) every string comes out in English, unchanged.
public enum Loc {
    /// Set by the app at launch to look up translations; identity in tests.
    nonisolated(unsafe) public static var lookup: (String) -> String = { $0 }

    /// A plain string.
    public static func t(_ key: String) -> String { lookup(key) }

    /// An interpolated string: printf specifiers in the key (`%@` for strings, `%lld` for Int).
    public static func f(_ key: String, _ args: CVarArg...) -> String {
        String(format: lookup(key), arguments: args)
    }
}
