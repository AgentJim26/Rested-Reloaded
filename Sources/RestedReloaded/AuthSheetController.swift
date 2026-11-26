import AppKit

struct AuthConfiguration {
    var method: String
    var username: String
    var password: String
    var token: String
    var remember: Bool
}

/// Modal sheet for None / Basic / Bearer authorization.
final class AuthSheetController: NSWindowController {
    var completion: ((AuthConfiguration?) -> Void)?

    private let methodPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let usernameField = NSTextField(frame: .zero)
    private let passwordField = NSSecureTextField(frame: .zero)
    private let tokenField = NSSecureTextField(frame: .zero)
    private let basicContainer = NSStackView(frame: .zero)
    private let bearerContainer = NSStackView(frame: .zero)
    private let rememberCheckbox = NSButton(checkboxWithTitle: "Remember in Keychain",
                                            target: nil,
                                            action: nil)
    private let hintLabel = NSTextField(wrappingLabelWithString:
        "Credentials are stored in your login Keychain, never in the .request document.")
    private let errorLabel = NSTextField(wrappingLabelWithString: "")

    init(configuration: AuthConfiguration) {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 460, height: 380),
                              styleMask: [.titled],
                              backing: .buffered,
                              defer: false)
        window.title = "Authorization"
        window.isReleasedWhenClosed = false

        super.init(window: window)
        buildInterface()
        apply(configuration)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    func present(in parent: NSWindow) {
        guard let sheet = window else { return }
        parent.beginSheet(sheet, completionHandler: nil)
    }

    // MARK: - Interface

    private func buildInterface() {
        guard let content = window?.contentView else { return }

        let stack = NSStackView(frame: .zero)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        content.addSubview(stack)
        stack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 20),
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20)
        ])

        methodPopup.translatesAutoresizingMaskIntoConstraints = false
        methodPopup.addItems(withTitles: ["None", "Basic", "Bearer"])
        methodPopup.target = self
        methodPopup.action = #selector(methodChanged(_:))
        methodPopup.widthAnchor.constraint(equalToConstant: 180).isActive = true

        let methodLabel = UI.label("Method")
        methodLabel.widthAnchor.constraint(equalToConstant: 84).isActive = true
        let methodRow = UI.horizontalStack([methodLabel, methodPopup, UI.flexibleSpacer()])

        configureField(usernameField, placeholder: "Username")
        configureField(passwordField, placeholder: "Password")
        configureField(tokenField, placeholder: "Bearer token")

        basicContainer.translatesAutoresizingMaskIntoConstraints = false
        basicContainer.orientation = .vertical
        basicContainer.alignment = .leading
        basicContainer.spacing = 10
        basicContainer.addArrangedSubview(labeledRow("Username", usernameField))
        basicContainer.addArrangedSubview(labeledRow("Password", passwordField))

        bearerContainer.translatesAutoresizingMaskIntoConstraints = false
        bearerContainer.orientation = .vertical
        bearerContainer.alignment = .leading
        bearerContainer.spacing = 10
        bearerContainer.addArrangedSubview(labeledRow("Token", tokenField))

        rememberCheckbox.translatesAutoresizingMaskIntoConstraints = false
        rememberCheckbox.target = self
        rememberCheckbox.action = #selector(rememberChanged(_:))

        hintLabel.translatesAutoresizingMaskIntoConstraints = false
        hintLabel.font = NSFont.systemFont(ofSize: 11)
        hintLabel.textColor = .secondaryLabelColor
        hintLabel.preferredMaxLayoutWidth = 400

        errorLabel.translatesAutoresizingMaskIntoConstraints = false
        errorLabel.font = NSFont.systemFont(ofSize: 11)
        errorLabel.textColor = .systemRed
        errorLabel.isHidden = true

        let cancelButton = UI.button("Cancel", target: self, action: #selector(cancelPressed(_:)))
        cancelButton.keyEquivalent = "\u{1b}"
        let saveButton = UI.button("Save", target: self, action: #selector(savePressed(_:)))
        saveButton.keyEquivalent = "\r"
        let buttonRow = UI.horizontalStack([UI.flexibleSpacer(), cancelButton, saveButton])

        stack.addArrangedSubview(methodRow)
        stack.addArrangedSubview(basicContainer)
        stack.addArrangedSubview(bearerContainer)
        stack.addArrangedSubview(rememberCheckbox)
        stack.addArrangedSubview(hintLabel)
        stack.addArrangedSubview(errorLabel)
        stack.addArrangedSubview(buttonRow)

        for view in stack.arrangedSubviews {
            view.translatesAutoresizingMaskIntoConstraints = false
            view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
    }

    private func configureField(_ field: NSTextField, placeholder: String) {
        field.translatesAutoresizingMaskIntoConstraints = false
        field.placeholderString = placeholder
        field.isBordered = true
        field.bezelStyle = .roundedBezel
        field.controlSize = .regular
        field.font = NSFont.systemFont(ofSize: 13)
        field.widthAnchor.constraint(equalToConstant: 300).isActive = true
    }

    private func labeledRow(_ title: String, _ field: NSView) -> NSStackView {
        let label = UI.label(title)
        label.widthAnchor.constraint(equalToConstant: 84).isActive = true
        return UI.horizontalStack([label, field])
    }

    private func apply(_ configuration: AuthConfiguration) {
        switch configuration.method {
        case "basic":
            methodPopup.selectItem(at: 1)
        case "bearer":
            methodPopup.selectItem(at: 2)
        default:
            methodPopup.selectItem(at: 0)
        }
        usernameField.stringValue = configuration.username
        passwordField.stringValue = configuration.password
        tokenField.stringValue = configuration.token
        rememberCheckbox.state = configuration.remember ? .on : .off
        updateVisibility()
    }

    private func updateVisibility() {
        let index = methodPopup.indexOfSelectedItem
        basicContainer.isHidden = index != 1
        bearerContainer.isHidden = index != 2
        rememberCheckbox.isHidden = index == 0
        hintLabel.isHidden = index == 0
        errorLabel.isHidden = true
    }

    private func showError(_ message: String) {
        errorLabel.stringValue = message
        errorLabel.isHidden = false
    }

    private func finish(with result: AuthConfiguration?) {
        if let sheet = window, let parent = sheet.sheetParent {
            parent.endSheet(sheet)
        } else {
            window?.orderOut(nil)
        }
        completion?(result)
    }

    // MARK: - Actions

    @objc private func methodChanged(_ sender: Any?) {
        updateVisibility()
    }

    @objc private func rememberChanged(_ sender: Any?) {
        // The state is read when the sheet is saved.
    }

    @objc private func cancelPressed(_ sender: Any?) {
        finish(with: nil)
    }

    @objc private func savePressed(_ sender: Any?) {
        let method: String
        switch methodPopup.indexOfSelectedItem {
        case 1:
            method = "basic"
        case 2:
            method = "bearer"
        default:
            method = "none"
        }

        if method == "bearer" &&
            tokenField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            showError("Enter a bearer token, or choose None.")
            return
        }
        if method == "basic" &&
            usernameField.stringValue.isEmpty &&
            passwordField.stringValue.isEmpty {
            showError("Enter a username and password, or choose None.")
            return
        }

        let result = AuthConfiguration(method: method,
                                       username: usernameField.stringValue,
                                       password: passwordField.stringValue,
                                       token: tokenField.stringValue,
                                       remember: rememberCheckbox.state == .on)
        finish(with: result)
    }
}
