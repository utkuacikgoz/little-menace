import Foundation
import XCTest
@testable import MenaceCore

/// Checks every translation in Shared/Localizable.xcstrings (read from the repo, so it runs on Linux too):
/// placeholders match the English key, and speech-bubble lines still fit the bubble. Passes trivially
/// while the catalog has no translations.
final class LocalizationTests: XCTestCase {
    private static var catalogURL: URL {
        // MenaceCore/Tests/MenaceCoreTests/LocalizationTests.swift -> repo root
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Shared/Localizable.xcstrings")
    }

    /// (English key, language, translation) for every translated string unit.
    private func translations() throws -> [(key: String, lang: String, value: String)] {
        let data = try Data(contentsOf: Self.catalogURL)
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let strings = try XCTUnwrap(root["strings"] as? [String: Any])
        var out: [(key: String, lang: String, value: String)] = []
        for (key, raw) in strings {
            guard let entry = raw as? [String: Any], let locs = entry["localizations"] as? [String: Any] else { continue }
            for (lang, l) in locs where lang != "en" {
                guard let unit = (l as? [String: Any])?["stringUnit"] as? [String: Any],
                      let value = unit["value"] as? String else { continue }
                out.append((key, lang, value))
            }
        }
        return out
    }

    /// Placeholders in order, normalised to "@", "lld" or "lf", with their explicit position if numbered.
    /// Returns nil for a stray "%" (not a placeholder and not "%%").
    static func placeholders(_ s: String) -> [(position: Int?, kind: String)]? {
        var out: [(position: Int?, kind: String)] = []
        let chars = Array(s)
        var i = 0
        while i < chars.count {
            guard chars[i] == "%" else { i += 1; continue }
            if i + 1 < chars.count, chars[i + 1] == "%" { i += 2; continue }
            var j = i + 1
            var digits = ""
            while j < chars.count, chars[j].isASCII, chars[j].isNumber { digits.append(chars[j]); j += 1 }
            var position: Int?
            if !digits.isEmpty {
                guard j < chars.count, chars[j] == "$" else { return nil }
                position = Int(digits)
                j += 1
            }
            let rest = String(chars[j..<min(chars.count, j + 3)])
            let kind: String
            let length: Int
            if rest.hasPrefix("@") { kind = "@"; length = 1 }
            else if rest.hasPrefix("lld") { kind = "lld"; length = 3 }
            else if rest.hasPrefix("ld") { kind = "lld"; length = 2 }
            else if rest.hasPrefix("lf") { kind = "lf"; length = 2 }
            else if rest.hasPrefix("d") { kind = "lld"; length = 1 }
            else if rest.hasPrefix("f") { kind = "lf"; length = 1 }
            else { return nil }
            out.append((position, kind))
            i = j + length
        }
        return out
    }

    /// Same placeholders as the key: in order when plain, or all numbered 1…n with matching kinds.
    static func placeholdersMatch(key: String, value: String) -> Bool {
        guard let want = placeholders(key), let got = placeholders(value) else { return false }
        let numbered = got.compactMap(\.position)
        if numbered.isEmpty { return got.map(\.kind) == want.map(\.kind) }
        guard numbered.count == got.count, numbered.sorted() == Array(1...max(1, want.count)), want.count == got.count else {
            return false
        }
        return got.allSatisfy { want[$0.position! - 1].kind == $0.kind }
    }

    func testPlaceholderCheckItself() {
        XCTAssertTrue(Self.placeholdersMatch(key: "%@ wearing %@", value: "%2$@ trägt %1$@"))
        XCTAssertTrue(Self.placeholdersMatch(key: "Hungry %lld%%", value: "Faim %lld %%"))
        XCTAssertFalse(Self.placeholdersMatch(key: "Hungry %lld%%", value: "Faim %lld %"))
        XCTAssertFalse(Self.placeholdersMatch(key: "%lld of %@", value: "%@ / %lld"))
        XCTAssertFalse(Self.placeholdersMatch(key: "Level %lld", value: "Niveau"))
    }

    func testCatalogIsReadable() throws {
        XCTAssertTrue(FileManager.default.fileExists(atPath: Self.catalogURL.path), Self.catalogURL.path)
        _ = try translations()
    }

    func testTranslationsKeepThePlaceholders() throws {
        for t in try translations() {
            XCTAssertTrue(Self.placeholdersMatch(key: t.key, value: t.value), "\(t.lang): \(t.key) -> \(t.value)")
            XCTAssertFalse(t.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "\(t.lang): \(t.key) is empty")
        }
    }

    func testSpeechBubbleLinesFitInEveryLanguage() throws {
        let bubbles = Set(Lines.allLines)
        for t in try translations() where bubbles.contains(t.key) {
            XCTAssertLessThanOrEqual(t.value.count, 32, "\(t.lang): \(t.key) -> \(t.value)")
        }
    }

    func testEveryDialogueLineIsInTheCatalog() throws {
        let data = try Data(contentsOf: Self.catalogURL)
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let keys = Set((root["strings"] as? [String: Any] ?? [:]).keys)
        let missing = Set(Lines.allLines).subtracting(keys)
        XCTAssertTrue(missing.isEmpty, "rerun scripts/l10n/extract.py; missing: \(missing.sorted().prefix(5))")
    }

    func testLookupIsIdentityByDefault() {
        XCTAssertEqual(Loc.t("hm."), "hm.")
        XCTAssertEqual(Loc.f("%@ is up to something. Come see.", "Mo"), "Mo is up to something. Come see.")
        XCTAssertEqual(Loc.f("won %lld of %lld games", 2, 3), "won 2 of 3 games")
    }
}
