import AppKit
import Foundation

extension Notification.Name {
    static let themeDidChange = Notification.Name("RestedReloaded.themeDidChange")
}

/// Central appearance controller. Persists the System/Light/Dark choice and
/// applies it to the whole application.
final class ThemeManager {
    enum AppearanceMode: String, CaseIterable {
        case system
        case light
        case dark

        var displayName: String {
            switch self {
            case .system: return "System"
            case .light: return "Light"
            case .dark: return "Dark"
            }
        }
    }

    static let shared = ThemeManager()

    private let defaultsKey = "appearanceMode"
    private(set) var mode: AppearanceMode

    private init() {
        let stored = UserDefaults.standard.string(forKey: defaultsKey) ?? AppearanceMode.system.rawValue
        mode = AppearanceMode(rawValue: stored) ?? .system
    }

    /// Applies the current mode to NSApp. Call once at launch and on every change.
    func apply() {
        switch mode {
        case .system:
            NSApplication.shared.appearance = nil
        case .light:
            NSApplication.shared.appearance = NSAppearance(named: .aqua)
        case .dark:
            NSApplication.shared.appearance = NSAppearance(named: .darkAqua)
        }
    }

    /// Changes the appearance and notifies observers so the response HTML and
    /// menu checkmarks can be refreshed.
    func setMode(_ newMode: AppearanceMode) {
        mode = newMode
        UserDefaults.standard.set(newMode.rawValue, forKey: defaultsKey)
        apply()
        NotificationCenter.default.post(name: .themeDidChange, object: self)
    }

    var isDark: Bool {
        let appearance = NSApplication.shared.effectiveAppearance
        return appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }
}
