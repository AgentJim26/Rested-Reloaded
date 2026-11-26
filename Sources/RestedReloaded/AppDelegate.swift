import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    private var mainWindowController: MainWindowController?
    private var preferencesWindowController: PreferencesWindowController?

    // MARK: - Lifecycle

    func applicationWillFinishLaunching(_ notification: Notification) {
        buildMainMenu()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        ThemeManager.shared.apply()
        NotificationCenter.default.post(name: .themeDidChange, object: ThemeManager.shared)

        let controller = ensureMainWindow()
        controller.showWindow(nil)
        controller.window?.makeKeyAndOrderFront(nil)
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let controller = mainWindowController else {
            return .terminateNow
        }
        return controller.confirmTermination() ? .terminateNow : .terminateCancel
    }

    func applicationShouldHandleReopen(_ sender: NSApplication,
                                       hasVisibleWindows flag: Bool) -> Bool {
        let controller = ensureMainWindow()
        controller.showWindow(nil)
        controller.window?.makeKeyAndOrderFront(nil)
        return true
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard let url = urls.first else { return }
        let controller = ensureMainWindow()
        controller.showWindow(nil)
        controller.window?.makeKeyAndOrderFront(nil)
        controller.openDocument(at: url)
    }

    @discardableResult
    private func ensureMainWindow() -> MainWindowController {
        if let existing = mainWindowController {
            return existing
        }
        let controller = MainWindowController(model: RequestModel())
        mainWindowController = controller
        return controller
    }

    // MARK: - Menu

    private func buildMainMenu() {
        let mainMenu = NSMenu()
        NSApplication.shared.mainMenu = mainMenu

        // Application menu
        let appMenuItem = NSMenuItem()
        appMenuItem.title = "Rested Reloaded"
        mainMenu.addItem(appMenuItem)
        let appMenu = NSMenu(title: "Rested Reloaded")
        appMenuItem.submenu = appMenu

        let aboutItem = appMenu.addItem(withTitle: "About Rested Reloaded",
                                        action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)),
                                        keyEquivalent: "")
        aboutItem.target = nil
        appMenu.addItem(.separator())

        let preferencesItem = appMenu.addItem(withTitle: "Preferences…",
                                              action: #selector(showPreferences(_:)),
                                              keyEquivalent: ",")
        preferencesItem.target = self

        appMenu.addItem(.separator())

        let servicesItem = NSMenuItem(title: "Services", action: nil, keyEquivalent: "")
        let servicesMenu = NSMenu(title: "Services")
        servicesItem.submenu = servicesMenu
        appMenu.addItem(servicesItem)
        NSApplication.shared.servicesMenu = servicesMenu

        appMenu.addItem(.separator())

        let hideItem = appMenu.addItem(withTitle: "Hide Rested Reloaded",
                                       action: #selector(NSApplication.hide(_:)),
                                       keyEquivalent: "h")
        hideItem.target = nil
        let hideOthersItem = appMenu.addItem(withTitle: "Hide Others",
                                             action: #selector(NSApplication.hideOtherApplications(_:)),
                                             keyEquivalent: "h")
        hideOthersItem.keyEquivalentModifierMask = [.command, .option]
        hideOthersItem.target = nil
        let showAllItem = appMenu.addItem(withTitle: "Show All",
                                          action: #selector(NSApplication.unhideAllApplications(_:)),
                                          keyEquivalent: "")
        showAllItem.target = nil

        appMenu.addItem(.separator())

        let quitItem = appMenu.addItem(withTitle: "Quit Rested Reloaded",
                                       action: #selector(NSApplication.terminate(_:)),
                                       keyEquivalent: "q")
        quitItem.target = nil

        // File menu
        let fileMenuItem = NSMenuItem()
        fileMenuItem.title = "File"
        mainMenu.addItem(fileMenuItem)
        let fileMenu = NSMenu(title: "File")
        fileMenuItem.submenu = fileMenu

        addMenuItem(fileMenu, title: "New", action: #selector(newDocument(_:)), key: "n")
        addMenuItem(fileMenu, title: "Open…", action: #selector(openDocument(_:)), key: "o")
        fileMenu.addItem(.separator())
        addMenuItem(fileMenu, title: "Save", action: #selector(saveDocument(_:)), key: "s")
        addMenuItem(fileMenu, title: "Save As…",
                    action: #selector(saveDocumentAs(_:)),
                    key: "s",
                    modifiers: [.command, .shift])
        fileMenu.addItem(.separator())

        let closeItem = fileMenu.addItem(withTitle: "Close",
                                         action: #selector(NSWindow.performClose(_:)),
                                         keyEquivalent: "w")
        closeItem.target = nil

        // Edit menu
        let editMenuItem = NSMenuItem()
        editMenuItem.title = "Edit"
        mainMenu.addItem(editMenuItem)
        let editMenu = NSMenu(title: "Edit")
        editMenuItem.submenu = editMenu

        addStandardMenuItem(editMenu, title: "Undo",
                            action: Selector(("undo:")),
                            key: "z")
        addStandardMenuItem(editMenu, title: "Redo",
                            action: Selector(("redo:")),
                            key: "z",
                            modifiers: [.command, .shift])
        editMenu.addItem(.separator())
        addStandardMenuItem(editMenu, title: "Cut", action: #selector(NSText.cut(_:)), key: "x")
        addStandardMenuItem(editMenu, title: "Copy", action: #selector(NSText.copy(_:)), key: "c")
        addStandardMenuItem(editMenu, title: "Paste", action: #selector(NSText.paste(_:)), key: "v")
        addStandardMenuItem(editMenu, title: "Delete", action: #selector(NSText.delete(_:)), key: "")
        addStandardMenuItem(editMenu, title: "Select All",
                            action: #selector(NSText.selectAll(_:)),
                            key: "a")

        // Request menu
        let requestMenuItem = NSMenuItem()
        requestMenuItem.title = "Request"
        mainMenu.addItem(requestMenuItem)
        let requestMenu = NSMenu(title: "Request")
        requestMenuItem.submenu = requestMenu

        let sendItem = requestMenu.addItem(withTitle: "Send Request",
                                           action: #selector(sendRequest(_:)),
                                           keyEquivalent: "\r")
        sendItem.target = self
        sendItem.keyEquivalentModifierMask = [.command]

        // View menu
        let viewMenuItem = NSMenuItem()
        viewMenuItem.title = "View"
        mainMenu.addItem(viewMenuItem)
        let viewMenu = NSMenu(title: "View")
        viewMenuItem.submenu = viewMenu

        let appearanceMenuItem = NSMenuItem(title: "Appearance", action: nil, keyEquivalent: "")
        let appearanceMenu = NSMenu(title: "Appearance")
        for mode in ThemeManager.AppearanceMode.allCases {
            let item = appearanceMenu.addItem(withTitle: mode.displayName,
                                              action: #selector(setAppearance(_:)),
                                              keyEquivalent: "")
            item.target = self
            item.representedObject = mode.rawValue
            item.state = mode == ThemeManager.shared.mode ? .on : .off
        }
        appearanceMenuItem.submenu = appearanceMenu
        viewMenu.addItem(appearanceMenuItem)

        let togglePaneItem = viewMenu.addItem(withTitle: "Toggle Response Pane",
                                              action: #selector(toggleResponsePane(_:)),
                                              keyEquivalent: "r")
        togglePaneItem.target = self
        togglePaneItem.keyEquivalentModifierMask = [.command, .shift]
        togglePaneItem.state = .on

        // Window menu
        let windowMenuItem = NSMenuItem()
        windowMenuItem.title = "Window"
        mainMenu.addItem(windowMenuItem)
        let windowMenu = NSMenu(title: "Window")
        windowMenuItem.submenu = windowMenu

        let minimizeItem = windowMenu.addItem(withTitle: "Minimize",
                                              action: #selector(NSWindow.performMiniaturize(_:)),
                                              keyEquivalent: "m")
        minimizeItem.target = nil
        let zoomItem = windowMenu.addItem(withTitle: "Zoom",
                                          action: #selector(NSWindow.performZoom(_:)),
                                          keyEquivalent: "")
        zoomItem.target = nil
        windowMenu.addItem(.separator())
        let frontItem = windowMenu.addItem(withTitle: "Bring All to Front",
                                           action: #selector(NSApplication.arrangeInFront(_:)),
                                           keyEquivalent: "")
        frontItem.target = nil
        NSApplication.shared.windowsMenu = windowMenu

        // Help menu
        let helpMenuItem = NSMenuItem()
        helpMenuItem.title = "Help"
        mainMenu.addItem(helpMenuItem)
        let helpMenu = NSMenu(title: "Help")
        helpMenuItem.submenu = helpMenu
        let helpItem = helpMenu.addItem(withTitle: "Rested Reloaded Help",
                                        action: #selector(showHelp(_:)),
                                        keyEquivalent: "?")
        helpItem.target = self
        helpItem.keyEquivalentModifierMask = [.command]
        NSApplication.shared.helpMenu = helpMenu
    }

    private func addMenuItem(_ menu: NSMenu,
                             title: String,
                             action: Selector,
                             key: String,
                             modifiers: NSEvent.ModifierFlags = [.command]) {
        let item = menu.addItem(withTitle: title, action: action, keyEquivalent: key)
        item.target = self
        item.keyEquivalentModifierMask = modifiers
    }

    private func addStandardMenuItem(_ menu: NSMenu,
                                     title: String,
                                     action: Selector,
                                     key: String,
                                     modifiers: NSEvent.ModifierFlags = [.command]) {
        let item = menu.addItem(withTitle: title, action: action, keyEquivalent: key)
        item.target = nil
        item.keyEquivalentModifierMask = modifiers
    }

    // MARK: - Menu validation

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(setAppearance(_:)) {
            let raw = menuItem.representedObject as? String
            menuItem.state = raw == ThemeManager.shared.mode.rawValue ? .on : .off
        } else if menuItem.action == #selector(toggleResponsePane(_:)) {
            menuItem.state = (mainWindowController?.isResponsePaneVisible ?? true) ? .on : .off
        }
        return true
    }

    // MARK: - Actions

    @objc private func showPreferences(_ sender: Any?) {
        if preferencesWindowController == nil {
            preferencesWindowController = PreferencesWindowController()
        }
        preferencesWindowController?.present()
    }

    @objc private func setAppearance(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let mode = ThemeManager.AppearanceMode(rawValue: raw) else { return }
        ThemeManager.shared.setMode(mode)
    }

    @objc private func newDocument(_ sender: Any?) {
        let controller = ensureMainWindow()
        controller.showWindow(nil)
        controller.newDocument(sender)
    }

    @objc private func openDocument(_ sender: Any?) {
        let controller = ensureMainWindow()
        controller.showWindow(nil)
        controller.openDocument(sender)
    }

    @objc private func saveDocument(_ sender: Any?) {
        mainWindowController?.saveDocument(sender)
    }

    @objc private func saveDocumentAs(_ sender: Any?) {
        mainWindowController?.saveDocumentAs(sender)
    }

    @objc private func sendRequest(_ sender: Any?) {
        mainWindowController?.sendRequest(sender)
    }

    @objc private func toggleResponsePane(_ sender: Any?) {
        mainWindowController?.toggleResponsePane(sender)
    }

    @objc private func showHelp(_ sender: Any?) {
        let alert = NSAlert()
        alert.messageText = "Rested Reloaded"
        alert.informativeText = """
        Compose a request on the left, then press Command-Return to send it.

        File > New, Open, Save and Save As work with .request documents. Basic and Bearer credentials are stored in your login Keychain when you choose “Remember in Keychain”.
        """
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }
}
