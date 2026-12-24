import Foundation

enum UsageSettings {
    private static let claudeKey = "claude.showUsage"
    private static let codexKey = "codex.showUsage"
    private static let copilotKey = "copilot.showUsage"

    static var showClaude: Bool {
        get { UserDefaults.standard.object(forKey: claudeKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: claudeKey) }
    }

    static var showCodex: Bool {
        get { UserDefaults.standard.object(forKey: codexKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: codexKey) }
    }

    static var showCopilot: Bool {
        get { UserDefaults.standard.object(forKey: copilotKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: copilotKey) }
    }
}
