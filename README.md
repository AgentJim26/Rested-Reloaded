# Rested Reloaded

A clean-room, modern rebuild of **Rested 2.7.1** — the macOS REST/HTTP client by Hello, Resolven.

This is not the original source. It is an independent AppKit implementation built from the public behavior and the reverse-engineering report in `AgentJim26/Rested-RE`. It keeps the request/response workflow and `.request` document format while replacing the abandoned 2015 stack with modern macOS APIs.

## Features

- Compose HTTP requests: method, URL, headers, query/form/JSON parameters, raw body.
- Response viewer with Default, Plain-text, XML/HTML, JSON, Hex and Rendered HTML modes.
- Basic and Bearer authentication; credentials optionally stored in the macOS Keychain, never in the document.
- Redirect control, configurable timeout, optional self-signed certificates, cookie toggle.
- **Appearance switcher: System / Light / Dark**, applied to native chrome and the response viewer.
- Universal macOS 12+ build (Apple Silicon + Intel).
- No JSONP script evaluation and no remote JavaScript in the response viewer.

## Download

The latest build is on the [Releases](https://github.com/AgentJim26/Rested-Reloaded/releases) page. The app is ad-hoc signed and not notarized; on first launch, right-click it and choose **Open**, or run:

```bash
xattr -cr "/Applications/Rested Reloaded.app"
```

## What changed

See `docs/FIXES.md` for the concrete fixes over the abandoned 2015 build.

## Status

The universal macOS build succeeds on GitHub Actions (`macos-15`). The UI has not been run on a physical Mac in this workspace, so visual/runtime verification is still pending; the app is packaged from a clean compile.

## Build

The app is built on a macOS runner via GitHub Actions. Locally:

```bash
swift build -c release
./scripts/build-app.sh
```

The packaged app lands in `dist/Rested Reloaded.app` with a zip and DMG.
