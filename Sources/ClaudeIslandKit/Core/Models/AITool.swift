import Foundation

/// AI coding tools Claude Island can monitor. Each has its own mascot.
public enum AITool: String, Codable, CaseIterable, Sendable {
    case claude, codex, gemini, cursor

    public var displayName: String {
        switch self {
        case .claude: "Claude Code"
        case .codex: "Codex"
        case .gemini: "Gemini CLI"
        case .cursor: "Cursor"
        }
    }

    /// Short badge text for compact lists.
    public var shortName: String {
        switch self {
        case .claude: "Claude"
        case .codex: "Codex"
        case .gemini: "Gemini"
        case .cursor: "Cursor"
        }
    }

    /// The mascot's name (original characters — no brand logos).
    public var mascotName: String {
        switch self {
        case .claude: "Clawd"
        case .codex: "Codi"
        case .gemini: "Gemi"
        case .cursor: "Cursy"
        }
    }

    /// Accent colour (RGB 0…1) used for badges and the mascot body.
    public var accentRGB: (Double, Double, Double) {
        switch self {
        case .claude: (0.851, 0.467, 0.341)
        case .codex: (0.25, 0.95, 0.65)
        case .gemini: (0.40, 0.55, 0.98)
        case .cursor: (0.85, 0.86, 0.90)
        }
    }
}

/// Which mascot lives in the island.
public enum MascotCharacter: String, Codable, CaseIterable, Sendable {
    /// Follows the AI you're using right now (most recently active agent).
    case automatic, claude, codex, gemini, cursor

    public var fixedTool: AITool? { AITool(rawValue: rawValue) }
}
