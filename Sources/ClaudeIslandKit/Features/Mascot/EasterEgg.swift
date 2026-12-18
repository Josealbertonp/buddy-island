import Foundation

/// 🥚 A thank-you to Lucas Tomaz, the dev who helped shape Claude Island (multi-account `.token`
/// workflow and rate-limit headers). The first time the app runs on Lucas's Mac, Clawd celebrates.
enum EasterEgg {
    static let line = "É o vibe codas, pai! 🎉"
    static let repetitions = 3
    static let interval: TimeInterval = 40

    /// True when any of the names has "Lucas" as a whole word (diacritics/case-insensitive).
    static func isLucas(_ names: [String?]) -> Bool {
        names.compactMap { $0 }.contains { name in
            let folded = name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            return folded.split(whereSeparator: { !$0.isLetter }).contains { $0 == "lucas" }
        }
    }

    static var forced: Bool { CommandLine.arguments.contains("--easter-egg") }
}
