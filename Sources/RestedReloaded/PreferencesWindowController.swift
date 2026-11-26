import AppKit

/// UserDefaults-backed preferences shared by the whole application.
final class AppPreferences {
    static let shared = AppPreferences()

    private let defaults: UserDefaults

    private enum Keys {
        static let timeout = "timeoutSeconds"
        static let useCookies = "useCookies"
        static let allowSelfSigned = "allowSelfSignedCertificates"
        static let prettyPrint = "prettyPrintResponses"
    }

    private init() {
        defaults = UserDefaults.standard
        defaults.register(defaults: [
            Keys.timeout: 10.0,
            Keys.useCookies: true,
            Keys.allowSelfSigned: false,
            Keys.prettyPrint: true
        ])
    }

    var timeout: TimeInterval {
        get {
            let value = defaults.double(forKey: Keys.timeout)
            return value > 0 ? value : 10
        }
        set {
            defaults.set(min(max(newValue, 1), 600), forKey: Keys.timeout)
        }
    }

    var useCookies: Bool {
        get { return defaults.bool(forKey: Keys.useCookies) }
        set { defaults.set(newValue, forKey: Keys.useCookies) }
    }

    var allowSelfSignedCertificates: Bool {
        get { return defaults.bool(forKey: Keys.allowSelfSigned) }
        set { defaults.set(newValue, forKey: Keys.allowSelfSigned) }
    }

    var prettyPrint: Bool {
        get { return defaults.bool(forKey: Keys.prettyPrint) }
        set { defaults.set(newValue, forKey: Keys.prettyPrint) }
    }

    var sendOptions: SendOptions {
        return SendOptions(timeout: timeout,
                           useCookies: useCookies,
                           allowSelfSignedCertificates: allowSelfSignedCertificates)
    }

    func notifyChange() {
        NotificationCenter.default.post(name: .preferencesDidChange, object: self)
    }
}

final class PreferencesWindowController: NSWindowController, NSTextFieldDelegate {
    private let appearancePopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let timeoutField = NSTextField(frame: .zero)
    private let stepper = NSStepper(frame: .zero)

    private lazy var cookiesCheckbox = UI.checkbox("Use cookies",
                                                   target: self,
                                                   action: #selector(cookiesChanged(_:)))
    private lazy var selfSignedCheckbox = UI.checkbox("Allow self-signed certificates",
                                                      target: self,
                                                      action: #selector(selfSignedChanged(_:)))
    private lazy var prettyPrintCheckbox = UI.checkbox("Pretty-print responses",
                                                       target: self,
                                                       action: #selector(prettyPrintChanged(_:)))

    init() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 460, height: 330),
                              styleMask: [.titled, .closable],
                              backing: .buffered,
                              defer: false)
        window.title = "Preferences"
        window.isReleasedWhenClosed = false

        super.init(window: window)
        buildInterface()
        syncControls()

        NotificationCenter.default.addObserver(self,
                                               selector: #selector(themeChanged(_:)),
                                               name: .themeDidChange,
                                               object: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    func present() {
        syncControls()
        window?.center()
        window?.makeKeyAndOrderFront(nil)
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    // MARK: - Interface

    private func buildInterface() {
        guard let content = window?.contentView else { return }

        let stack = NSStackView(frame: .zero)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 14
        content.addSubview(stack)
        stack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 20),
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20)
        ])

        appearancePopup.translatesAutoresizingMaskIntoConstraints = false
        appearancePopup.addItems(withTitles: ThemeManager.AppearanceMode.allCases.map { $0.displayName })
        appearancePopup.target = self
        appearancePopup.action = #selector(appearanceChanged(_:))
        appearancePopup.widthAnchor.constraint(equalToConstant: 180).isActive = true

        let appearanceLabel = UI.label("Appearance")
        appearanceLabel.widthAnchor.constraint(equalToConstant: 150).isActive = true
        let appearanceRow = UI.horizontalStack([appearanceLabel,
                                                appearancePopup,
                                                UI.flexibleSpacer()])

        timeoutField.translatesAutoresizingMaskIntoConstraints = false
        timeoutField.alignment = .right
        timeoutField.font = NSFont.systemFont(ofSize: 13)
        timeoutField.isBordered = true
        timeoutField.bezelStyle = .roundedBezel
        timeoutField.widthAnchor.constraint(equalToConstant: 70).isActive = true
        timeoutField.target = self
        timeoutField.action = #selector(timeoutChanged(_:))
        timeoutField.delegate = self

        let formatter = NumberFormatter()
        formatter.numberStyle = .none
        formatter.minimum = NSNumber(value: 1)
        formatter.maximum = NSNumber(value: 600)
        formatter.allowsFloats = false
        formatter.usesGroupingSeparator = false
        timeoutField.formatter = formatter

        stepper.translatesAutoresizingMaskIntoConstraints = false
        stepper.minValue = 1
        stepper.maxValue = 600
        stepper.increment = 1
        stepper.valueWraps = false
        stepper.target = self
        stepper.action = #selector(stepperChanged(_:))

        let timeoutLabel = UI.label("Timeout (seconds)")
        timeoutLabel.widthAnchor.constraint(equalToConstant: 150).isActive = true
        let timeoutRow = UI.horizontalStack([timeoutLabel,
                                             timeoutField,
                                             stepper,
                                             UI.flexibleSpacer()])

        cookiesCheckbox.translatesAutoresizingMaskIntoConstraints = false
        selfSignedCheckbox.translatesAutoresizingMaskIntoConstraints = false
        prettyPrintCheckbox.translatesAutoresizingMaskIntoConstraints = false

        let restoreButton = UI.button("Restore Defaults",
                                      target: self,
                                      action: #selector(restoreDefaults(_:)))
        let buttonRow = UI.horizontalStack([UI.flexibleSpacer(), restoreButton])

        let note = NSTextField(wrappingLabelWithString:
            "The timeout applies to each request. Self-signed certificates are only accepted when this option is enabled.")
        note.translatesAutoresizingMaskIntoConstraints = false
        note.font = NSFont.systemFont(ofSize: 11)
        note.textColor = .secondaryLabelColor
        note.preferredMaxLayoutWidth = 400

        stack.addArrangedSubview(appearanceRow)
        stack.addArrangedSubview(timeoutRow)
        stack.addArrangedSubview(cookiesCheckbox)
        stack.addArrangedSubview(selfSignedCheckbox)
        stack.addArrangedSubview(prettyPrintCheckbox)
        stack.addArrangedSubview(note)
        stack.addArrangedSubview(buttonRow)

        for view in stack.arrangedSubviews {
            view.translatesAutoresizingMaskIntoConstraints = false
            view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
    }

    private func syncControls() {
        let mode = ThemeManager.shared.mode
        if let index = ThemeManager.AppearanceMode.allCases.firstIndex(of: mode) {
            appearancePopup.selectItem(at: index)
        }
        let preferences = AppPreferences.shared
        timeoutField.doubleValue = preferences.timeout
        stepper.doubleValue = preferences.timeout
        cookiesCheckbox.state = preferences.useCookies ? .on : .off
        selfSignedCheckbox.state = preferences.allowSelfSignedCertificates ? .on : .off
        prettyPrintCheckbox.state = preferences.prettyPrint ? .on : .off
    }

    private func commitTimeout() {
        let value = min(max(timeoutField.doubleValue, 1), 600)
        let rounded = value.rounded()
        timeoutField.doubleValue = rounded
        stepper.doubleValue = rounded
        AppPreferences.shared.timeout = rounded
        AppPreferences.shared.notifyChange()
    }

    // MARK: - Actions

    @objc private func appearanceChanged(_ sender: Any?) {
        let index = appearancePopup.indexOfSelectedItem
        guard index >= 0 && index < ThemeManager.AppearanceMode.allCases.count else { return }
        ThemeManager.shared.setMode(ThemeManager.AppearanceMode.allCases[index])
    }

    @objc private func timeoutChanged(_ sender: Any?) {
        commitTimeout()
    }

    @objc private func stepperChanged(_ sender: Any?) {
        timeoutField.doubleValue = stepper.doubleValue
        commitTimeout()
    }

    @objc private func cookiesChanged(_ sender: Any?) {
        AppPreferences.shared.useCookies = cookiesCheckbox.state == .on
        AppPreferences.shared.notifyChange()
    }

    @objc private func selfSignedChanged(_ sender: Any?) {
        AppPreferences.shared.allowSelfSignedCertificates = selfSignedCheckbox.state == .on
        AppPreferences.shared.notifyChange()
    }

    @objc private func prettyPrintChanged(_ sender: Any?) {
        AppPreferences.shared.prettyPrint = prettyPrintCheckbox.state == .on
        AppPreferences.shared.notifyChange()
    }

    @objc private func restoreDefaults(_ sender: Any?) {
        let preferences = AppPreferences.shared
        preferences.timeout = 10
        preferences.useCookies = true
        preferences.allowSelfSignedCertificates = false
        preferences.prettyPrint = true
        preferences.notifyChange()
        ThemeManager.shared.setMode(.system)
        syncControls()
    }

    @objc private func themeChanged(_ sender: Any?) {
        let mode = ThemeManager.shared.mode
        if let index = ThemeManager.AppearanceMode.allCases.firstIndex(of: mode) {
            appearancePopup.selectItem(at: index)
        }
    }

    // MARK: - NSTextFieldDelegate

    func controlTextDidEndEditing(_ obj: Notification) {
        guard let field = obj.object as? NSTextField, field === timeoutField else { return }
        commitTimeout()
    }
}
