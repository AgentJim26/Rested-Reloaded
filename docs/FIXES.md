# Fixes in Rested Reloaded

Rested 2.7.1 shipped in 2015. This rebuild keeps the workflow and document format while replacing the abandoned pieces.

- **Credentials:** the original could write the HTTP password in plaintext into a saved `.request` file when “store password” was enabled. The rebuild never writes passwords or tokens to the document; it stores them in the login Keychain only when “Remember in Keychain” is enabled.
- **Transport:** AFNetworking 1.x over `NSURLConnection` is replaced by `URLSession`, with per-request timeout, redirect control, cookie toggle and optional self-signed certificate acceptance.
- **Response pane:** the deprecated WebKit `WebView` is replaced by `WKWebView` with JavaScript disabled. The original JSONP path called `evaluateWebScript:` with a user-provided script; the rebuild keeps the document keys for compatibility but never evaluates them.
- **Credentials UI:** Basic and Bearer auth are first-class; the original was OAuth 1.0a/Google-centric and its endpoints are long dead.
- **Dark mode:** added a System / Light / Dark switcher in the View menu and Preferences. Native chrome follows `NSAppearance`; the response page uses a matching CSS palette.
- **Architecture:** universal Apple Silicon + Intel binary, macOS 12+, built from a SwiftPM project with GitHub Actions. The original was x86_64-only and targeted macOS 10.7.
- **Header data:** the original `Headers.plist` contained a malformed `"Cache-Control\t"` key; the rebuild's autocomplete data is normalized.
- **Document safety:** response HTML is escaped before insertion into the viewer; rendered HTML is loaded only in a JavaScript-disabled web view.
