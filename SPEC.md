# Rested Reloaded — implementation spec

Build a native macOS AppKit application in Swift (SwiftPM executable target `RestedReloaded`, macOS 12+). This is a clean-room rebuild of the Rested 2.7.1 HTTP client. Do not attempt to compile or run Swift on this Linux host; write source files only. The GitHub Actions macOS runner will build it.

## Files to create (all under Sources/RestedReloaded)

- `main.swift` — NSApplication bootstrap.
- `AppDelegate.swift` — app lifecycle, menu, window creation, appearance menu.
- `RequestModel.swift` — request document model + plist encoding/decoding.
- `CredentialStore.swift` — Keychain-backed basic/bearer secrets.
- `RequestSender.swift` — URLSession request execution, redirect control, timing, errors.
- `HTMLRenderer.swift` — response HTML page generation, pretty printing, escaping, theme CSS.
- `MainWindowController.swift` — window, split layout, request editor, response pane, actions.
- `AuthSheetController.swift` — sheet for Basic/Bearer auth.
- `PreferencesWindowController.swift` — appearance, timeout, cookies, self-signed certs.
- `ThemeManager.swift` — System/Light/Dark appearance and persistence.
- `Support.swift` — small helpers (NSView pinning, colors, errors).

## Request model

`RequestModel` class with:
- `baseURLString: String`
- `httpMethod: String` (GET default)
- `headers: [HeaderItem]` where `HeaderItem` has `key`, `value`, `inUse`
- `parameters: [ParameterItem]` where `ParameterItem` has `name`, `value`, `inUse`
- `parametersType: Int` (0 form-encoded, 1 JSON-encoded)
- `usingHTTPBody: Bool`
- `bodyString: String`
- `stringEncoding: UInt` (default String.Encoding.utf8.rawValue)
- `authMethod: String` ("none", "basic", "bearer")
- `username: String`
- `rememberCredential: Bool`
- `followRedirect: Bool` (default true)
- `presentBeforeChallenge: Bool` (default false)
- `handleJSONPCallbacks: Bool` (default false; not executed, kept for compatibility)
- `jsonpScript: String` (kept for compatibility, never evaluated)
- `documentID: String` (UUID, used for Keychain lookup)
- `paramBodyUIChoice: Int`

Persistence:
- Read/write binary property lists compatible with the original `.request` format.
- Write keys: `baseURL`, `headers`, `parameters`, `httpMethod`, `stringEncoding`, optional `username`, optional `shouldStorePassword` (always false), `usingHTTPBody`, `followRedirect`, `handleJSONPCallbacks`, `jsonpScript`, `presentBeforeChallenge`, `parametersType`, `paramBodyUIChoice`, `authMethod`, `documentID`.
- Read old files: accept header dictionaries with `key` or `header`, parameter dictionaries with `name` or `parameter`; accept missing keys with defaults.
- Never write passwords or bearer tokens into the document.

## UI

Programmatic AppKit, no nibs. Single window ~1100x700, minimum 800x500.

Left pane (request editor), in an NSScrollView with a vertical NSStackView:
- URL NSTextField (placeholder `http://localhost:3000/`) and method NSPopUpButton (GET, POST, PUT, DELETE, HEAD, OPTIONS, TRACE, PATCH) in a row.
- Buttons `Authorization` and `Advanced` plus `Follow Redirects` checkbox.
- `Headers` label and 2-column NSTableView (Header Field, Header Value) with +/− buttons.
- `Parameters` label and 2-column NSTableView (Parameter Name, Parameter Value) with +/− buttons.
- Parameter type NSPopUpButton: Form-encoded, JSON-encoded.
- Body NSTextView (placeholder `Rested Is Awesome!`) with `Use Custom HTTP Body` checkbox and encoding NSPopUpButton (UTF8, ASCII, ISO Latin-1).
- Bottom NSSegmentedControl with `Parameters` / `HTTP Body`, toggling the parameter table vs body editor.
- `Send Request` button (also Cmd+Return).

Right pane (response):
- A header bar: `Display Options` NSPopUpButton with Default, Plain-text, XML/HTML, JSON, Hex, Rendered HTML; a status label; a `Response time` label.
- A WKWebView filling the rest. JavaScript disabled via `WKWebpagePreferences.allowsContentJavaScript = false`.
- Show request method/URL, request headers/body, response headers/body, timing, in a clean card layout.

Auth sheet:
- Method popup None/Basic/Bearer.
- Username/password fields for Basic; token field for Bearer.
- `Remember in Keychain` checkbox.
- Save/Cancel. On save, persist secret via CredentialStore when checked.

Preferences:
- Appearance popup: System / Light / Dark.
- Timeout seconds (default 10).
- Use cookies checkbox.
- Allow self-signed certificates checkbox.
- Pretty-print responses checkbox.

Menu:
- File: New (Cmd+N), Open (Cmd+O), Save (Cmd+S), Save As (Shift+Cmd+S), Close.
- Edit: standard.
- Request: Send Request (Cmd+Return).
- View: Appearance submenu (System/Light/Dark) with checkmarks; Toggle Response Pane.
- Window/Help standard.

## Networking

Use URLSession with a delegate:
- Build URL from `baseURLString`, appending query parameters for GET/HEAD/DELETE/OPTIONS/TRACE or when not using a body.
- For POST/PUT/PATCH with parameters and no custom body: form-urlencoded or JSON body based on `parametersType`.
- Add enabled headers. Add Basic Authorization from CredentialStore (or in-memory auth fields) or Bearer token.
- `followRedirect == false`: return nil from `urlSession(_:task:willPerformHTTPRedirection:newRequest:completionHandler:)`.
- Self-signed allowed: handle `URLAuthenticationChallenge` with `.serverTrust` and use `.useCredential` with a server-trust credential when enabled.
- Timeout from preferences.
- Measure elapsed time; capture response headers and body; report errors as a readable string.
- Cookies: use shared cookie storage when enabled, otherwise an ephemeral session.

## Response rendering

`HTMLRenderer` returns a full HTML document with CSS variables for light/dark. Escape all user/response text. Sections:
- method + URL pill, response time
- Request Headers & Body
- Response Headers
- Response Body (pre)
Use a dark palette when `ThemeManager.isDark` is true.

Display modes:
- Default: choose JSON → pretty JSON, XML/HTML → pretty XML, else plain.
- Plain-text: escaped raw text.
- XML/HTML: pretty-printed XML if parseable, else escaped text.
- JSON: pretty JSON if parseable, else escaped text.
- Hex: offset + hex + ASCII dump.
- Rendered HTML: load the raw response body directly in the WKWebView (JS disabled).

## Theme

`ThemeManager` singleton:
- `enum AppearanceMode: String { system, light, dark }`
- persisted in UserDefaults key `appearanceMode`.
- `apply()` sets `NSApp.appearance` to nil / `.aqua` / `.darkAqua`.
- posts `.themeDidChange` notification.
- `isDark` computed from `NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua`.
- Main window re-renders the response HTML on change.
- Appearance menu items update checkmarks.

## Compatibility / safety

- Never evaluate JavaScript from responses or user scripts. `handleJSONPCallbacks` and `jsonpScript` are read/written only for file compatibility.
- `WKWebView` configuration: `defaultWebpagePreferences.allowsContentJavaScript = false`, `preferences.javaScriptCanOpenWindowsAutomatically = false`.
- Do not store credentials in the plist. Use Security framework generic passwords with service `com.agentjim.RestedReloaded`, account `documentID` + `:basic` or `:bearer`.
- Use `NSApp.sendAction` targets carefully; all UI actions must be `@objc`.

## Acceptance criteria

- `swift build -c release` succeeds on macOS 15 with Swift 6 toolchain.
- App launches, shows the main window, and can send `GET http://localhost:3000/` (if a server is running) and show response details.
- New/Open/Save/Save As work with `.request` files.
- Appearance menu switches System/Light/Dark immediately; response HTML follows.
- No password is written to the saved plist.
- Build script packages `dist/Rested Reloaded.app`, zip, and DMG.

Write complete, compilable Swift. Do not leave TODO placeholders. Do not run builds.
