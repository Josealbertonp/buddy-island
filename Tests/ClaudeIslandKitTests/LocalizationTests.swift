import Foundation
import Testing
@testable import ClaudeIslandKit

@Suite("Localization")
struct LocalizationTests {
    @Test func tablesLoadAndPlaceholdersMatch() {
        // Touching the merged table would crash on duplicate keys inside a literal.
        let pt = L10n.portuguese
        #expect(pt.count > 250)
        for (key, value) in pt {
            #expect(key.components(separatedBy: "%@").count == value.components(separatedBy: "%@").count,
                    "placeholder mismatch: \(key)")
        }
    }

    @Test func everyLocalizedLiteralHasPortuguese() throws {
        let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../Sources/ClaudeIslandKit").standardizedFileURL
        let files = FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil)!
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
        let regex = try NSRegularExpression(pattern: #"\bL\("((?:[^"\\]|\\.)*)""#)
        var missing: [String] = []
        for f in files where !f.path.contains("/Localization/") {
            let text = try String(contentsOf: f, encoding: .utf8)
            for m in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                let raw = String(text[Range(m.range(at: 1), in: text)!])
                if raw.contains("\\(") { missing.append("interpolated key in \(f.lastPathComponent): \(raw)"); continue }
                let key = raw.replacingOccurrences(of: "\\\"", with: "\"").replacingOccurrences(of: "\\n", with: "\n")
                if L10n.portuguese[key] == nil { missing.append("\(f.lastPathComponent): \(key)") }
            }
        }
        #expect(missing.isEmpty, "missing pt-BR: \(missing.prefix(20))")
        #expect(files.count > 30)
    }

    @Test func translateAndFill() {
        #expect(L10n.translate("Settings", portuguese: true) == "Ajustes")
        #expect(L10n.translate("Settings", portuguese: false) == "Settings")
        #expect(L10n.translate("not-a-key-xyz", portuguese: true) == "not-a-key-xyz")
        #expect(L("Resets in %@", "2h") == "Resets in 2h")
        // Single pass: a value containing "%@" is not re-filled.
        #expect(L("%@ and %@", "a%@", "b") == "a%@ and b")
    }

    @Test func clawdSpeaksPortugueseToo() {
        #expect(PhraseBook.lines(.usage90, style: .animado, portuguese: true).contains("ÚLTIMA CHANCE, CHEFE!"))
        #expect(PhraseBook.lines(.usage90, style: .animado, portuguese: false).contains("LAST CHANCE, BOSS!"))
        for c in SpeechCategory.allCases {
            #expect(!PhraseBook.lines(c, style: .animado, portuguese: true).isEmpty, "no pt lines: \(c)")
        }
    }
}
