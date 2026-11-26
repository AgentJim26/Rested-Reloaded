import AppKit
import WebKit

final class MainWindowController: NSWindowController,
                                  NSWindowDelegate,
                                  NSSplitViewDelegate,
                                  NSTableViewDataSource,
                                  NSTableViewDelegate,
                                  NSTextFieldDelegate,
                                  NSTextViewDelegate {

    private(set) var model: RequestModel
    private var documentURL: URL?
    private var isDirty = false
    private var isSending = false
    private var isLoadingUI = false
    private var currentSendToken: UUID?
    private var lastResult: RequestResult?
    private var authSheet: AuthSheetController?
    private(set) var isResponsePaneVisible = true

    private let splitView = NSSplitView(frame: .zero)
    private let leftContainer = NSView(frame: .zero)
    private let rightContainer = NSView(frame: .zero)

    private let editorScrollView = NSScrollView(frame: .zero)
    private let editorDocument = FlippedView(frame: .zero)
    private let editorStack = NSStackView(frame: .zero)

    private let urlField = NSTextField(frame: .zero)
    private let methodPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let followRedirectsCheckbox: NSButton
    private let headersTable = NSTableView(frame: .zero)
    private let parametersTable = NSTableView(frame: .zero)
    private let parametersContainer = NSStackView(frame: .zero)
    private let parameterTypePopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let bodyContainer = NSStackView(frame: .zero)
    private let bodyScrollView = NSScrollView(frame: .zero)
    private let bodyTextView = NSTextView(frame: .zero)
    private let bodyPlaceholder = PassthroughTextField(frame: .zero)
    private let useCustomBodyCheckbox: NSButton
    private let encodingPopup = NSPopUpButton(frame: .zero, pullsDown: false)

    private let displayPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let statusLabel = NSTextField(labelWithString: "No response")
    private let timingLabel = NSTextField(labelWithString: "")
    private let webView: WKWebView

    private lazy var authButton: NSButton = UI.button("Authorization",
                                                      target: self,
                                                      action: #selector(showAuthorization(_:)))
    private lazy var advancedButton: NSButton = UI.button("Advanced",
                                                          target: self,
                                                          action: #selector(showAdvanced(_:)))
    private lazy var sendButton: NSButton = UI.button("Send Request",
                                                      target: self,
                                                      action: #selector(sendRequest(_:)))
    private lazy var addHeaderButton: NSButton = UI.button("+",
                                                           target: self,
                                                           action: #selector(addHeader(_:)))
    private lazy var removeHeaderButton: NSButton = UI.button("−",
                                                              target: self,
                                                              action: #selector(removeHeader(_:)))
    private lazy var addParameterButton: NSButton = UI.button("+",
                                                              target: self,
                                                              action: #selector(addParameter(_:)))
    private lazy var removeParameterButton: NSButton = UI.button("−",
                                                                 target: self,
                                                                 action: #selector(removeParameter(_:)))

    private enum UnsavedDecision {
        case save
        case discard
        case cancel
    }

    init(model: RequestModel) {
        self.model = model

        let configuration = WKWebViewConfiguration()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        webView = WKWebView(frame: .zero, configuration: configuration)

        followRedirectsCheckbox = UI.checkbox("Follow Redirects",
                                              target: nil,
                                              action: nil)
        useCustomBodyCheckbox = UI.checkbox("Use Custom HTTP Body",
                                            target: nil,
                                            action: nil)

        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1100, height: 700),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered,
                              defer: false)
        window.minSize = NSSize(width: 800, height: 500)
        window.title = "Rested Reloaded"
        window.isReleasedWhenClosed = false
        window.center()
        _ = window.setFrameAutosaveName("RestedReloadedMainWindow")

        super.init(window: window)
        window.delegate = self

        buildInterface()
        loadStoredCredentials()
        loadModelIntoUI()
        renderResponse()

        NotificationCenter.default.addObserver(self,
                                               selector: #selector(themeDidChange(_:)),
                                               name: .themeDidChange,
                                               object: nil)
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(preferencesDidChange(_:)),
                                               name: .preferencesDidChange,
                                               object: nil)

        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.splitView.adjustSubviews()
            let target = min(440, max(340, self.splitView.bounds.width * 0.4))
            self.splitView.setPosition(target, ofDividerAt: 0)
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    var hasUnsavedChanges: Bool {
        return isDirty
    }

    // MARK: - Interface construction

    private func buildInterface() {
        guard let content = window?.contentView else { return }

        splitView.frame = content.bounds
        splitView.autoresizingMask = [.width, .height]
        splitView.isVertical = true
        splitView.dividerStyle = .thin
        splitView.delegate = self
        content.addSubview(splitView)

        let bounds = content.bounds
        leftContainer.frame = NSRect(x: 0, y: 0, width: 440, height: bounds.height)
        rightContainer.frame = NSRect(x: 441, y: 0,
                                      width: max(0, bounds.width - 441),
                                      height: bounds.height)
        leftContainer.autoresizingMask = [.height]
        rightContainer.autoresizingMask = [.width, .height]
        splitView.addSubview(leftContainer)
        splitView.addSubview(rightContainer)
        splitView.setHoldingPriority(NSLayoutConstraint.Priority(rawValue: 251), forSubviewAt: 0)
        splitView.setHoldingPriority(.defaultLow, forSubviewAt: 1)

        buildEditor()
        buildResponsePane()
    }

    private func buildEditor() {
        editorScrollView.translatesAutoresizingMaskIntoConstraints = false
        editorScrollView.hasVerticalScroller = true
        editorScrollView.hasHorizontalScroller = false
        editorScrollView.autohidesScrollers = true
        editorScrollView.drawsBackground = false
        leftContainer.addSubview(editorScrollView)
        editorScrollView.pinEdges(to: leftContainer,
                                  insets: NSEdgeInsets(top: 0, left: 0, bottom: 0, right: 0))

        editorStack.orientation = .vertical
        editorStack.alignment = .leading
        editorStack.spacing = 12
        editorStack.translatesAutoresizingMaskIntoConstraints = false

        editorDocument.translatesAutoresizingMaskIntoConstraints = false
        editorDocument.addSubview(editorStack)
        editorStack.pinEdges(to: editorDocument,
                             insets: NSEdgeInsets(top: 16, left: 16, bottom: 16, right: 16))
        editorScrollView.documentView = editorDocument

        editorDocument.widthAnchor.constraint(equalTo: editorScrollView.contentView.widthAnchor).isActive = true

        // URL + method
        urlField.translatesAutoresizingMaskIntoConstraints = false
        urlField.placeholderString = "http://localhost:3000/"
        urlField.font = NSFont.systemFont(ofSize: 13)
        urlField.isBordered = true
        urlField.bezelStyle = .roundedBezel
        urlField.delegate = self
        urlField.target = self
        urlField.action = #selector(urlFieldAction(_:))
        urlField.setContentHuggingPriority(.defaultLow, for: .horizontal)
        urlField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        methodPopup.translatesAutoresizingMaskIntoConstraints = false
        methodPopup.addItems(withTitles: ["GET", "POST", "PUT", "DELETE", "HEAD", "OPTIONS", "TRACE", "PATCH"])
        methodPopup.target = self
        methodPopup.action = #selector(methodChanged(_:))
        methodPopup.widthAnchor.constraint(equalToConstant: 110).isActive = true

        let urlRow = UI.horizontalStack([urlField, methodPopup])
        addEditorRow(urlRow)

        // Authorization / advanced / redirects
        authButton.translatesAutoresizingMaskIntoConstraints = false
        advancedButton.translatesAutoresizingMaskIntoConstraints = false
        followRedirectsCheckbox.translatesAutoresizingMaskIntoConstraints = false
        followRedirectsCheckbox.target = self
        followRedirectsCheckbox.action = #selector(followRedirectsChanged(_:))
        let actionRow = UI.horizontalStack([authButton,
                                            advancedButton,
                                            followRedirectsCheckbox,
                                            UI.flexibleSpacer()])
        addEditorRow(actionRow)

        // Headers
        let headersScroll = makeTableScroll(table: headersTable,
                                            columns: [("headerKey", "Header Field", 180.0),
                                                      ("headerValue", "Header Value", 240.0)],
                                            height: 140,
                                            contextAction: #selector(toggleHeaderUsage(_:)))
        addEditorRow(headersScroll)

        for button in [addHeaderButton, removeHeaderButton] {
            button.widthAnchor.constraint(equalToConstant: 28).isActive = true
        }
        addEditorRow(UI.horizontalStack([UI.flexibleSpacer(),
                                         addHeaderButton,
                                         removeHeaderButton],
                                        spacing: 6))

        // Parameters
        parametersContainer.orientation = .vertical
        parametersContainer.alignment = .leading
        parametersContainer.spacing = 8
        parametersContainer.translatesAutoresizingMaskIntoConstraints = false

        let parametersScroll = makeTableScroll(table: parametersTable,
                                               columns: [("parameterName", "Parameter Name", 180.0),
                                                         ("parameterValue", "Parameter Value", 240.0)],
                                               height: 140,
                                               contextAction: #selector(toggleParameterUsage(_:)))

        parameterTypePopup.translatesAutoresizingMaskIntoConstraints = false
        parameterTypePopup.addItems(withTitles: ["Form-encoded", "JSON-encoded"])
        parameterTypePopup.target = self
        parameterTypePopup.action = #selector(parameterTypeChanged(_:))
        parameterTypePopup.widthAnchor.constraint(equalToConstant: 160).isActive = true

        for button in [addParameterButton, removeParameterButton] {
            button.widthAnchor.constraint(equalToConstant: 28).isActive = true
        }
        let parameterControls = UI.horizontalStack([parameterTypePopup,
                                                    UI.flexibleSpacer(),
                                                    addParameterButton,
                                                    removeParameterButton],
                                                   spacing: 6)

        parametersContainer.addArrangedSubview(parametersScroll)
        parametersContainer.addArrangedSubview(parameterControls)
        for view in parametersContainer.arrangedSubviews {
            view.translatesAutoresizingMaskIntoConstraints = false
            view.widthAnchor.constraint(equalTo: parametersContainer.widthAnchor).isActive = true
        }
        addEditorRow(parametersContainer)

        // Body
        buildBodyEditor()
        addEditorRow(bodyContainer)

        // Send
        let separator = NSBox(frame: .zero)
        separator.boxType = .separator
        addEditorRow(separator)

        sendButton.translatesAutoresizingMaskIntoConstraints = false
        sendButton.keyEquivalent = "\r"
        let sendRow = UI.horizontalStack([UI.flexibleSpacer(), sendButton])
        addEditorRow(sendRow)
    }

    private func buildBodyEditor() {
        bodyContainer.orientation = .vertical
        bodyContainer.alignment = .leading
        bodyContainer.spacing = 8
        bodyContainer.translatesAutoresizingMaskIntoConstraints = false

        bodyScrollView.translatesAutoresizingMaskIntoConstraints = false
        bodyScrollView.hasVerticalScroller = true
        bodyScrollView.hasHorizontalScroller = false
        bodyScrollView.autohidesScrollers = true
        bodyScrollView.borderType = .bezelBorder
        bodyScrollView.drawsBackground = true

        bodyTextView.frame = NSRect(x: 0, y: 0, width: 400, height: 160)
        bodyTextView.minSize = NSSize(width: 0, height: 0)
        bodyTextView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude,
                                      height: CGFloat.greatestFiniteMagnitude)
        bodyTextView.isVerticallyResizable = true
        bodyTextView.isHorizontallyResizable = false
        bodyTextView.autoresizingMask = [.width]
        bodyTextView.isRichText = false
        bodyTextView.allowsUndo = true
        bodyTextView.drawsBackground = true
        bodyTextView.backgroundColor = .textBackgroundColor
        bodyTextView.textColor = .textColor
        bodyTextView.font = NSFont.systemFont(ofSize: 12)
        bodyTextView.textContainerInset = NSSize(width: 6, height: 6)
        bodyTextView.isAutomaticQuoteSubstitutionEnabled = false
        bodyTextView.isAutomaticDashSubstitutionEnabled = false
        bodyTextView.isAutomaticSpellingCorrectionEnabled = false
        bodyTextView.isAutomaticTextReplacementEnabled = false
        bodyTextView.delegate = self
        bodyTextView.textContainer?.containerSize = NSSize(width: 0,
                                                           height: CGFloat.greatestFiniteMagnitude)
        bodyTextView.textContainer?.widthTracksTextView = true
        bodyScrollView.documentView = bodyTextView

        let bodyWrapper = NSView(frame: .zero)
        bodyWrapper.translatesAutoresizingMaskIntoConstraints = false
        bodyWrapper.addSubview(bodyScrollView)
        bodyScrollView.pinEdges(to: bodyWrapper)
        bodyWrapper.heightAnchor.constraint(equalToConstant: 170).isActive = true

        bodyPlaceholder.translatesAutoresizingMaskIntoConstraints = false
        bodyPlaceholder.isEditable = false
        bodyPlaceholder.isSelectable = false
        bodyPlaceholder.isBordered = false
        bodyPlaceholder.drawsBackground = false
        bodyPlaceholder.font = NSFont.systemFont(ofSize: 12)
        bodyPlaceholder.textColor = .placeholderTextColor
        bodyPlaceholder.stringValue = "Rested Is Awesome!"
        bodyWrapper.addSubview(bodyPlaceholder)
        NSLayoutConstraint.activate([
            bodyPlaceholder.leadingAnchor.constraint(equalTo: bodyWrapper.leadingAnchor, constant: 10),
            bodyPlaceholder.topAnchor.constraint(equalTo: bodyWrapper.topAnchor, constant: 6),
            bodyPlaceholder.trailingAnchor.constraint(lessThanOrEqualTo: bodyWrapper.trailingAnchor,
                                                      constant: -10)
        ])
        bodyContainer.addArrangedSubview(bodyWrapper)

        useCustomBodyCheckbox.translatesAutoresizingMaskIntoConstraints = false
        useCustomBodyCheckbox.target = self
        useCustomBodyCheckbox.action = #selector(useCustomBodyChanged(_:))

        encodingPopup.translatesAutoresizingMaskIntoConstraints = false
        encodingPopup.addItems(withTitles: ["UTF8", "ASCII", "ISO Latin-1"])
        encodingPopup.item(at: 0)?.representedObject = NSNumber(value: String.Encoding.utf8.rawValue)
        encodingPopup.item(at: 1)?.representedObject = NSNumber(value: String.Encoding.ascii.rawValue)
        encodingPopup.item(at: 2)?.representedObject = NSNumber(value: String.Encoding.isoLatin1.rawValue)
        encodingPopup.target = self
        encodingPopup.action = #selector(encodingChanged(_:))
        encodingPopup.widthAnchor.constraint(equalToConstant: 130).isActive = true

        let bodyControls = UI.horizontalStack([useCustomBodyCheckbox,
                                               UI.flexibleSpacer(),
                                               encodingPopup],
                                              spacing: 8)
        bodyContainer.addArrangedSubview(bodyControls)

        for view in bodyContainer.arrangedSubviews {
            view.translatesAutoresizingMaskIntoConstraints = false
            view.widthAnchor.constraint(equalTo: bodyContainer.widthAnchor).isActive = true
        }
    }

    private func buildResponsePane() {
        let header = NSView(frame: .zero)
        header.translatesAutoresizingMaskIntoConstraints = false
        rightContainer.addSubview(header)

        webView.translatesAutoresizingMaskIntoConstraints = false
        rightContainer.addSubview(webView)

        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: rightContainer.topAnchor),
            header.leadingAnchor.constraint(equalTo: rightContainer.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: rightContainer.trailingAnchor),
            header.heightAnchor.constraint(equalToConstant: 44),
            webView.topAnchor.constraint(equalTo: header.bottomAnchor),
            webView.leadingAnchor.constraint(equalTo: rightContainer.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: rightContainer.trailingAnchor),
            webView.bottomAnchor.constraint(equalTo: rightContainer.bottomAnchor)
        ])

        let displayLabel = UI.label("Display Options:")
        displayLabel.textColor = .secondaryLabelColor

        displayPopup.translatesAutoresizingMaskIntoConstraints = false
        displayPopup.addItems(withTitles: ResponseDisplayMode.allCases.map { $0.title })
        displayPopup.target = self
        displayPopup.action = #selector(displayModeChanged(_:))
        displayPopup.widthAnchor.constraint(equalToConstant: 150).isActive = true

        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        statusLabel.font = NSFont.systemFont(ofSize: 12, weight: .medium)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.lineBreakMode = .byTruncatingTail
        statusLabel.setContentHuggingPriority(.defaultHigh, for: .horizontal)

        timingLabel.translatesAutoresizingMaskIntoConstraints = false
        timingLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        timingLabel.textColor = .secondaryLabelColor
        timingLabel.alignment = .right
        timingLabel.setContentHuggingPriority(.required, for: .horizontal)

        let headerStack = UI.horizontalStack([displayLabel,
                                              displayPopup,
                                              statusLabel,
                                              UI.flexibleSpacer(),
                                              timingLabel],
                                             spacing: 10)
        header.addSubview(headerStack)
        headerStack.pinEdges(to: header,
                             insets: NSEdgeInsets(top: 8, left: 12, bottom: 8, right: 12))

        webView.allowsMagnification = true
        webView.allowsBackForwardNavigationGestures = false
    }

    private func addEditorRow(_ view: NSView) {
        view.translatesAutoresizingMaskIntoConstraints = false
        editorStack.addArrangedSubview(view)
        view.widthAnchor.constraint(equalTo: editorStack.widthAnchor).isActive = true
    }

    private func sectionHeaderRow(title: String,
                                  addAction: Selector,
                                  removeAction: Selector) -> NSStackView {
        let label = UI.sectionLabel(title)
        let addButton = UI.button("+", target: self, action: addAction)
        let removeButton = UI.button("−", target: self, action: removeAction)
        addButton.widthAnchor.constraint(equalToConstant: 32).isActive = true
        removeButton.widthAnchor.constraint(equalToConstant: 32).isActive = true
        return UI.horizontalStack([label, UI.flexibleSpacer(), addButton, removeButton], spacing: 6)
    }

    private func makeTableScroll(table: NSTableView,
                                 columns: [(String, String, CGFloat)],
                                 height: CGFloat,
                                 contextAction: Selector) -> NSScrollView {
        table.frame = NSRect(x: 0, y: 0, width: 420, height: height)
        table.dataSource = self
        table.delegate = self
        table.usesAlternatingRowBackgroundColors = false
        table.backgroundColor = .textBackgroundColor
        table.gridStyleMask = [.solidVerticalGridLineMask]
        table.intercellSpacing = NSSize(width: 0, height: 2)
        table.allowsMultipleSelection = false
        table.allowsEmptySelection = true
        table.rowHeight = 22
        table.autoresizingMask = [.width]
        table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle

        for (identifier, title, width) in columns {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(identifier))
            column.headerCell.stringValue = title
            column.headerCell.alignment = .center
            column.width = width
            column.minWidth = 60
            column.isEditable = true
            if table === headersTable {
                let combo = NSComboBoxCell()
                combo.isEditable = true
                combo.isSelectable = true
                combo.completes = true
                combo.usesDataSource = false
                combo.numberOfVisibleItems = 12
                combo.drawsBackground = false
                combo.addItems(withObjectValues: HeaderSuggestions.names)
                column.dataCell = combo
            } else {
                let cell = NSTextFieldCell(textCell: "")
                cell.isEditable = true
                cell.isSelectable = true
                cell.drawsBackground = false
                column.dataCell = cell
            }
            table.addTableColumn(column)
        }

        let menu = NSMenu()
        let toggleItem = NSMenuItem(title: "Toggle Enabled", action: contextAction, keyEquivalent: "")
        toggleItem.target = self
        menu.addItem(toggleItem)
        table.menu = menu

        let scroll = NSScrollView(frame: .zero)
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = false
        scroll.autohidesScrollers = true
        scroll.borderType = .bezelBorder
        scroll.documentView = table
        scroll.heightAnchor.constraint(equalToConstant: height).isActive = true
        return scroll
    }

    // MARK: - Model <-> UI

    private func loadModelIntoUI() {
        isLoadingUI = true
        defer { isLoadingUI = false }

        urlField.stringValue = model.baseURLString
        let methodTitle = model.httpMethod.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "GET"
            : model.httpMethod.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        model.httpMethod = methodTitle
        if methodPopup.item(withTitle: methodTitle) == nil {
            methodPopup.addItem(withTitle: methodTitle)
        }
        methodPopup.selectItem(withTitle: methodTitle)

        followRedirectsCheckbox.state = model.followRedirect ? .on : .off
        parameterTypePopup.selectItem(at: model.parametersType == 1 ? 1 : 0)
        useCustomBodyCheckbox.state = model.usingHTTPBody ? .on : .off
        bodyTextView.string = model.bodyString
        bodyTextView.undoManager?.removeAllActions()
        updateBodyPlaceholder()
        selectEncoding(model.stringEncoding)

        displayPopup.selectItem(at: 0)

        headersTable.reloadData()
        parametersTable.reloadData()
        updateSectionVisibility()
        updateWindowTitle()
    }

    private func selectEncoding(_ encoding: UInt) {
        for item in encodingPopup.itemArray {
            if let number = item.representedObject as? NSNumber, number.uintValue == encoding {
                encodingPopup.select(item)
                return
            }
        }
        encodingPopup.selectItem(at: 0)
    }

    private func updateBodyPlaceholder() {
        bodyPlaceholder.isHidden = !bodyTextView.string.isEmpty
    }

    private func updateSectionVisibility() {
        let usingBody = useCustomBodyCheckbox.state == .on

        parametersTable.isEnabled = !usingBody
        parameterTypePopup.isEnabled = !usingBody
        addParameterButton.isEnabled = !usingBody
        removeParameterButton.isEnabled = !usingBody

        bodyTextView.isEditable = usingBody
        bodyTextView.isSelectable = usingBody
        bodyTextView.textColor = usingBody ? .textColor : .disabledControlTextColor
        bodyPlaceholder.textColor = usingBody ? .placeholderTextColor : .disabledControlTextColor
        bodyScrollView.alphaValue = usingBody ? 1.0 : 0.55

        parametersTable.reloadData()
        headersTable.reloadData()
    }

    private func syncModelFromFields() {
        guard !isLoadingUI else { return }
        if let window = window, !(window.firstResponder is NSWindow) {
            _ = window.makeFirstResponder(nil)
        }
        model.baseURLString = urlField.stringValue
        if let title = methodPopup.titleOfSelectedItem, !title.isEmpty {
            model.httpMethod = title
        }
        model.parametersType = parameterTypePopup.indexOfSelectedItem == 1 ? 1 : 0
        model.usingHTTPBody = useCustomBodyCheckbox.state == .on
        model.bodyString = bodyTextView.string
        if let number = encodingPopup.selectedItem?.representedObject as? NSNumber {
            model.stringEncoding = number.uintValue
        }
        model.followRedirect = followRedirectsCheckbox.state == .on
        model.paramBodyUIChoice = model.usingHTTPBody ? 1 : 0
    }

    private func markDirty() {
        guard !isLoadingUI else { return }
        isDirty = true
        window?.isDocumentEdited = true
    }

    private func updateWindowTitle() {
        let name: String
        if let url = documentURL {
            name = url.deletingPathExtension().lastPathComponent
        } else {
            name = "Untitled"
        }
        window?.title = name
        window?.representedURL = documentURL
        window?.isDocumentEdited = isDirty
    }

    // MARK: - Sending

    @objc func sendRequest(_ sender: Any?) {
        guard !isSending else { return }
        syncModelFromFields()

        let token = UUID()
        currentSendToken = token
        isSending = true
        sendButton.isEnabled = false
        statusLabel.stringValue = "Sending…"
        statusLabel.textColor = .secondaryLabelColor
        timingLabel.stringValue = ""

        let options = AppPreferences.shared.sendOptions
        RequestSender.shared.send(model, options: options) { [weak self] result in
            guard let self = self, self.currentSendToken == token else { return }
            self.currentSendToken = nil
            self.isSending = false
            self.sendButton.isEnabled = true
            self.lastResult = result
            self.renderResponse()
        }
    }

    private func resetTransientRequestState() {
        currentSendToken = nil
        isSending = false
        sendButton.isEnabled = true
        RequestSender.shared.cancel()
    }

    private func renderResponse() {
        let isDark = ThemeManager.shared.isDark

        guard let result = lastResult else {
            statusLabel.stringValue = "No response"
            statusLabel.textColor = .secondaryLabelColor
            timingLabel.stringValue = ""
            webView.loadHTMLString(HTMLRenderer.placeholderPage(isDark: isDark), baseURL: nil)
            return
        }

        statusLabel.stringValue = result.statusDescription
        if result.isHTTPError {
            statusLabel.textColor = .systemRed
        } else if let code = result.statusCode {
            statusLabel.textColor = code >= 300 ? .systemOrange : .systemGreen
        } else {
            statusLabel.textColor = .secondaryLabelColor
        }
        timingLabel.stringValue = result.elapsed > 0
            ? String(format: "Response time: %.0f ms", result.elapsed * 1000)
            : "Response time: —"

        let mode = ResponseDisplayMode(rawValue: displayPopup.indexOfSelectedItem) ?? .defaultMode

        if mode == .renderedHTML && !result.responseBody.isEmpty {
            let mimeType = result.responseMIMEType ?? "text/html"
            let normalizedMIME = mimeType.lowercased().contains("html") ? mimeType : "text/html"
            let charset = result.responseTextEncodingName.flatMap { $0.isEmpty ? nil : $0 } ?? "utf-8"
            let baseURL = result.responseURL ?? URL(fileURLWithPath: "/")
            _ = webView.load(result.responseBody,
                             mimeType: normalizedMIME,
                             characterEncodingName: charset,
                             baseURL: baseURL)
            return
        }

        let html = HTMLRenderer.page(for: result,
                                     mode: mode,
                                     isDark: isDark,
                                     prettyPrint: AppPreferences.shared.prettyPrint)
        webView.loadHTMLString(html, baseURL: nil)
    }

    // MARK: - Authorization

    @objc private func showAuthorization(_ sender: Any?) {
        syncModelFromFields()
        guard let window = window else { return }

        let configuration = AuthConfiguration(method: model.authMethod,
                                              username: model.username,
                                              password: model.password,
                                              token: model.bearerToken,
                                              remember: model.rememberCredential)
        let controller = AuthSheetController(configuration: configuration)
        authSheet = controller
        controller.completion = { [weak self] result in
            guard let self = self else { return }
            self.authSheet = nil
            guard let result = result else { return }
            self.applyAuthorization(result)
        }
        controller.present(in: window)
    }

    private func applyAuthorization(_ configuration: AuthConfiguration) {
        model.authMethod = configuration.method
        switch configuration.method {
        case "basic":
            model.username = configuration.username
            model.password = configuration.password
            model.bearerToken = ""
            model.rememberCredential = configuration.remember
        case "bearer":
            model.username = ""
            model.password = ""
            model.bearerToken = configuration.token
            model.rememberCredential = configuration.remember
        default:
            model.username = ""
            model.password = ""
            model.bearerToken = ""
            model.rememberCredential = false
        }

        let store = CredentialStore.shared
        do {
            switch configuration.method {
            case "basic":
                if configuration.remember {
                    try store.saveBasic(documentID: model.documentID,
                                        username: configuration.username,
                                        password: configuration.password)
                } else {
                    store.deleteAll(documentID: model.documentID)
                }
            case "bearer":
                if configuration.remember {
                    try store.saveBearer(documentID: model.documentID,
                                         token: configuration.token)
                } else {
                    store.deleteAll(documentID: model.documentID)
                }
            default:
                store.deleteAll(documentID: model.documentID)
            }
        } catch {
            showError(error)
        }

        markDirty()
    }

    @objc private func showAdvanced(_ sender: Any?) {
        let alert = NSAlert()
        alert.messageText = "Advanced Options"
        alert.informativeText = "These settings are kept for compatibility with Rested .request documents."

        let accessory = NSView(frame: NSRect(x: 0, y: 0, width: 360, height: 64))
        let checkbox = NSButton(checkboxWithTitle: "Present credentials before challenge",
                                target: nil,
                                action: nil)
        checkbox.frame = NSRect(x: 0, y: 40, width: 360, height: 20)
        checkbox.state = model.presentBeforeChallenge ? .on : .off

        let note = NSTextField(labelWithString:
            "JSONP callbacks are retained in the document format but are never evaluated.")
        note.frame = NSRect(x: 0, y: 0, width: 360, height: 32)
        note.font = NSFont.systemFont(ofSize: 11)
        note.textColor = .secondaryLabelColor
        note.lineBreakMode = .byWordWrapping
        note.maximumNumberOfLines = 2

        accessory.addSubview(checkbox)
        accessory.addSubview(note)
        alert.accessoryView = accessory
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Cancel")

        if alert.runModal() == .alertFirstButtonReturn {
            model.presentBeforeChallenge = checkbox.state == .on
            markDirty()
        }
    }

    private func loadStoredCredentials() {
        switch model.authMethod {
        case "basic":
            if let stored = CredentialStore.shared.loadBasic(documentID: model.documentID) {
                model.username = stored.username
                model.password = stored.password
                model.rememberCredential = true
            }
        case "bearer":
            if let token = CredentialStore.shared.loadBearer(documentID: model.documentID) {
                model.bearerToken = token
                model.rememberCredential = true
            }
        default:
            break
        }
    }

    // MARK: - Document lifecycle

    @objc func newDocument(_ sender: Any?) {
        guard confirmDiscardIfNeeded() else { return }

        resetTransientRequestState()
        model = RequestModel()
        documentURL = nil
        isDirty = false
        lastResult = nil
        loadModelIntoUI()
        renderResponse()
        window?.makeKeyAndOrderFront(nil)
        _ = window?.makeFirstResponder(urlField)
    }

    @objc func openDocument(_ sender: Any?) {
        guard confirmDiscardIfNeeded() else { return }

        let panel = NSOpenPanel()
        panel.allowedFileTypes = ["request"]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.canCreateDirectories = false

        guard panel.runModal() == .OK, let url = panel.url else { return }
        loadDocument(at: url)
    }

    func openDocument(at url: URL) {
        guard confirmDiscardIfNeeded() else { return }
        loadDocument(at: url)
    }

    private func loadDocument(at url: URL) {
        do {
            let data = try Data(contentsOf: url)
            let loadedModel = try RequestModel.load(from: data)
            resetTransientRequestState()
            model = loadedModel
            documentURL = url
            isDirty = false
            lastResult = nil
            loadStoredCredentials()
            loadModelIntoUI()
            renderResponse()
            window?.makeKeyAndOrderFront(nil)
        } catch {
            showError(error)
        }
    }

    @objc func saveDocument(_ sender: Any?) {
        _ = saveCurrentDocument()
    }

    @objc func saveDocumentAs(_ sender: Any?) {
        _ = presentSavePanel()
    }

    private func saveCurrentDocument() -> Bool {
        if let url = documentURL {
            return writeModel(to: url)
        }
        return presentSavePanel()
    }

    private func presentSavePanel() -> Bool {
        let panel = NSSavePanel()
        panel.allowedFileTypes = ["request"]
        panel.nameFieldStringValue = suggestedFilename()
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false

        guard panel.runModal() == .OK, var url = panel.url else { return false }
        if url.pathExtension.lowercased() != "request" {
            url = url.appendingPathExtension("request")
        }
        return writeModel(to: url)
    }

    private func suggestedFilename() -> String {
        if let url = documentURL {
            let name = url.lastPathComponent
            return name.isEmpty ? "Untitled.request" : name
        }
        return "Untitled.request"
    }

    private func writeModel(to url: URL) -> Bool {
        syncModelFromFields()
        persistCredentials()
        do {
            let data = try model.plistData()
            try data.write(to: url, options: .atomic)
            documentURL = url
            isDirty = false
            updateWindowTitle()
            return true
        } catch {
            showError(error)
            return false
        }
    }

    private func persistCredentials() {
        let store = CredentialStore.shared
        do {
            switch model.authMethod {
            case "basic":
                if model.rememberCredential {
                    if model.username.isEmpty && model.password.isEmpty {
                        store.deleteAll(documentID: model.documentID)
                    } else {
                        var password = model.password
                        if password.isEmpty,
                           let existing = store.loadBasic(documentID: model.documentID) {
                            password = existing.password
                        }
                        if !password.isEmpty {
                            try store.saveBasic(documentID: model.documentID,
                                                username: model.username,
                                                password: password)
                        }
                    }
                } else {
                    store.deleteAll(documentID: model.documentID)
                }
            case "bearer":
                if model.rememberCredential && !model.bearerToken.isEmpty {
                    try store.saveBearer(documentID: model.documentID,
                                         token: model.bearerToken)
                } else {
                    store.deleteAll(documentID: model.documentID)
                }
            default:
                store.deleteAll(documentID: model.documentID)
            }
        } catch {
            showError(error)
        }
    }

    private func confirmDiscardIfNeeded() -> Bool {
        guard isDirty else { return true }
        switch promptForUnsavedChanges() {
        case .save:
            return saveCurrentDocument()
        case .discard:
            return true
        case .cancel:
            return false
        }
    }

    func confirmTermination() -> Bool {
        guard isDirty else { return true }
        switch promptForUnsavedChanges() {
        case .save:
            return saveCurrentDocument()
        case .discard:
            isDirty = false
            window?.isDocumentEdited = false
            return true
        case .cancel:
            return false
        }
    }

    private func promptForUnsavedChanges() -> UnsavedDecision {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Do you want to save the changes made to this request?"
        alert.informativeText = "Your changes will be lost if you don't save them."
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Don't Save")

        switch alert.runModal() {
        case .alertFirstButtonReturn:
            return .save
        case .alertThirdButtonReturn:
            return .discard
        default:
            return .cancel
        }
    }

    private func showError(_ error: Error) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Rested Reloaded"
        alert.informativeText = error.localizedDescription
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }

    // MARK: - Window delegate

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard isDirty else { return true }
        switch promptForUnsavedChanges() {
        case .save:
            return saveCurrentDocument()
        case .discard:
            isDirty = false
            return true
        case .cancel:
            return false
        }
    }

    // MARK: - Split view delegate

    func splitView(_ splitView: NSSplitView,
                   constrainMinCoordinate proposedMinimumPosition: CGFloat,
                   ofSubviewAt dividerIndex: Int) -> CGFloat {
        if !isResponsePaneVisible {
            return 0
        }
        return max(340, proposedMinimumPosition)
    }

    func splitView(_ splitView: NSSplitView,
                   constrainMaxCoordinate proposedMaximumPosition: CGFloat,
                   ofSubviewAt dividerIndex: Int) -> CGFloat {
        if !isResponsePaneVisible {
            return splitView.bounds.width
        }
        return max(340, splitView.bounds.width - 300)
    }

    @objc func toggleResponsePane(_ sender: Any?) {
        isResponsePaneVisible.toggle()
        rightContainer.isHidden = !isResponsePaneVisible
        splitView.adjustSubviews()

        if isResponsePaneVisible {
            let target = min(440, max(340, splitView.bounds.width - 360))
            splitView.setPosition(target, ofDividerAt: 0)
        } else {
            splitView.setPosition(splitView.bounds.width, ofDividerAt: 0)
        }
    }

    // MARK: - Table data source

    func numberOfRows(in tableView: NSTableView) -> Int {
        if tableView === headersTable {
            return model.headers.count
        }
        if tableView === parametersTable {
            return model.parameters.count
        }
        return 0
    }

    func tableView(_ tableView: NSTableView,
                   objectValueFor tableColumn: NSTableColumn?,
                   row: Int) -> Any? {
        guard let identifier = tableColumn?.identifier.rawValue else { return nil }
        if tableView === headersTable {
            guard row >= 0 && row < model.headers.count else { return nil }
            let item = model.headers[row]
            return identifier == "headerKey" ? item.key : item.value
        }
        if tableView === parametersTable {
            guard row >= 0 && row < model.parameters.count else { return nil }
            let item = model.parameters[row]
            return identifier == "parameterName" ? item.name : item.value
        }
        return nil
    }

    func tableView(_ tableView: NSTableView,
                   setObjectValue object: Any?,
                   for tableColumn: NSTableColumn?,
                   row: Int) {
        guard let identifier = tableColumn?.identifier.rawValue else { return }
        let text = (object as? String) ?? ""

        if tableView === headersTable {
            guard row >= 0 && row < model.headers.count else { return }
            let item = model.headers[row]
            if identifier == "headerKey" {
                item.key = text
            } else {
                item.value = text
            }
            item.inUse = true
        } else if tableView === parametersTable {
            guard row >= 0 && row < model.parameters.count else { return }
            let item = model.parameters[row]
            if identifier == "parameterName" {
                item.name = text
            } else {
                item.value = text
            }
            item.inUse = true
        } else {
            return
        }
        markDirty()
    }

    func tableView(_ tableView: NSTableView,
                   willDisplayCell cell: Any,
                   for tableColumn: NSTableColumn?,
                   row: Int) {
        guard let textCell = cell as? NSTextFieldCell else { return }
        var enabled = true
        if tableView === headersTable, row >= 0, row < model.headers.count {
            enabled = model.headers[row].inUse
        } else if tableView === parametersTable, row >= 0, row < model.parameters.count {
            enabled = model.parameters[row].inUse
        }
        textCell.textColor = enabled ? .labelColor : .tertiaryLabelColor
        if !tableView.isEnabled {
            textCell.textColor = .disabledControlTextColor
        }

        if tableView === headersTable,
           let combo = cell as? NSComboBoxCell,
           let identifier = tableColumn?.identifier.rawValue {
            combo.removeAllItems()
            if identifier == "headerKey" {
                combo.addItems(withObjectValues: HeaderSuggestions.names)
            } else {
                let key = (row >= 0 && row < model.headers.count) ? model.headers[row].key : ""
                combo.addItems(withObjectValues: HeaderSuggestions.values(for: key))
            }
            combo.completes = true
        }
    }

    func tableView(_ tableView: NSTableView,
                   shouldEdit tableColumn: NSTableColumn?,
                   row: Int) -> Bool {
        return true
    }

    // MARK: - Header and parameter actions

    @objc private func addHeader(_ sender: Any?) {
        model.headers.append(HeaderItem(key: "", value: "", inUse: true))
        headersTable.reloadData()
        let row = model.headers.count - 1
        headersTable.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        headersTable.scrollRowToVisible(row)
        headersTable.editColumn(0, row: row, with: nil, select: true)
        markDirty()
    }

    @objc private func removeHeader(_ sender: Any?) {
        let row = headersTable.selectedRow
        guard row >= 0 && row < model.headers.count else {
            NSSound.beep()
            return
        }
        model.headers.remove(at: row)
        headersTable.reloadData()
        markDirty()
    }

    @objc private func toggleHeaderUsage(_ sender: Any?) {
        let row = headersTable.clickedRow >= 0 ? headersTable.clickedRow : headersTable.selectedRow
        guard row >= 0 && row < model.headers.count else { return }
        model.headers[row].inUse.toggle()
        headersTable.reloadData()
        markDirty()
    }

    @objc private func addParameter(_ sender: Any?) {
        model.parameters.append(ParameterItem(name: "", value: "", inUse: true))
        parametersTable.reloadData()
        let row = model.parameters.count - 1
        parametersTable.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        parametersTable.scrollRowToVisible(row)
        parametersTable.editColumn(0, row: row, with: nil, select: true)
        markDirty()
    }

    @objc private func removeParameter(_ sender: Any?) {
        let row = parametersTable.selectedRow
        guard row >= 0 && row < model.parameters.count else {
            NSSound.beep()
            return
        }
        model.parameters.remove(at: row)
        parametersTable.reloadData()
        markDirty()
    }

    @objc private func toggleParameterUsage(_ sender: Any?) {
        let row = parametersTable.clickedRow >= 0
            ? parametersTable.clickedRow
            : parametersTable.selectedRow
        guard row >= 0 && row < model.parameters.count else { return }
        model.parameters[row].inUse.toggle()
        parametersTable.reloadData()
        markDirty()
    }

    // MARK: - Control actions

    @objc private func urlFieldAction(_ sender: Any?) {
        sendRequest(sender)
    }

    @objc private func methodChanged(_ sender: Any?) {
        if let title = methodPopup.titleOfSelectedItem, !title.isEmpty {
            model.httpMethod = title
        }
        markDirty()
    }

    @objc private func followRedirectsChanged(_ sender: Any?) {
        model.followRedirect = followRedirectsCheckbox.state == .on
        markDirty()
    }

    @objc private func parameterTypeChanged(_ sender: Any?) {
        model.parametersType = parameterTypePopup.indexOfSelectedItem == 1 ? 1 : 0
        markDirty()
    }

    @objc private func useCustomBodyChanged(_ sender: Any?) {
        model.usingHTTPBody = useCustomBodyCheckbox.state == .on
        model.paramBodyUIChoice = model.usingHTTPBody ? 1 : 0
        updateSectionVisibility()
        if model.usingHTTPBody {
            window?.makeFirstResponder(bodyTextView)
        } else {
            window?.makeFirstResponder(parametersTable)
        }
        markDirty()
    }

    @objc private func encodingChanged(_ sender: Any?) {
        if let number = encodingPopup.selectedItem?.representedObject as? NSNumber {
            model.stringEncoding = number.uintValue
        }
        markDirty()
    }

    @objc private func displayModeChanged(_ sender: Any?) {
        renderResponse()
    }

    @objc private func themeDidChange(_ notification: Notification) {
        renderResponse()
    }

    @objc private func preferencesDidChange(_ notification: Notification) {
        renderResponse()
    }

    // MARK: - Text field / text view delegates

    func controlTextDidChange(_ obj: Notification) {
        guard !isLoadingUI else { return }
        guard let field = obj.object as? NSTextField, field === urlField else { return }
        model.baseURLString = field.stringValue
        markDirty()
    }

    func textDidChange(_ notification: Notification) {
        guard !isLoadingUI else { return }
        guard let textView = notification.object as? NSTextView,
              textView === bodyTextView else { return }
        model.bodyString = textView.string
        updateBodyPlaceholder()
        markDirty()
    }
}
