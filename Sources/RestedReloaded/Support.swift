import AppKit
import Foundation

extension Notification.Name {
    static let preferencesDidChange = Notification.Name("RestedReloaded.preferencesDidChange")
}

/// A view whose origin is the top-left corner. Used as the document view of
/// vertical scroll views so content stays pinned to the top when it is short.
final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

/// A label that never intercepts mouse events (used for text-view placeholders).
final class PassthroughTextField: NSTextField {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

extension NSView {
    /// Pins the receiver to all four edges of another view.
    func pinEdges(to other: NSView,
                  insets: NSEdgeInsets = NSEdgeInsets(top: 0, left: 0, bottom: 0, right: 0)) {
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            leadingAnchor.constraint(equalTo: other.leadingAnchor, constant: insets.left),
            trailingAnchor.constraint(equalTo: other.trailingAnchor, constant: -insets.right),
            topAnchor.constraint(equalTo: other.topAnchor, constant: insets.top),
            bottomAnchor.constraint(equalTo: other.bottomAnchor, constant: -insets.bottom)
        ])
    }
}

enum UI {
    static func label(_ text: String,
                      font: NSFont = NSFont.systemFont(ofSize: 12),
                      color: NSColor = .labelColor) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.font = font
        field.textColor = color
        field.lineBreakMode = .byTruncatingTail
        field.translatesAutoresizingMaskIntoConstraints = false
        return field
    }

    static func sectionLabel(_ text: String) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.font = NSFont.boldSystemFont(ofSize: 13)
        field.textColor = .labelColor
        field.translatesAutoresizingMaskIntoConstraints = false
        return field
    }

    static func button(_ title: String,
                       target: AnyObject?,
                       action: Selector) -> NSButton {
        let button = NSButton(title: title, target: target, action: action)
        button.bezelStyle = .rounded
        button.translatesAutoresizingMaskIntoConstraints = false
        return button
    }

    static func checkbox(_ title: String,
                         target: AnyObject?,
                         action: Selector?,
                         state: Bool = false) -> NSButton {
        let button = NSButton(checkboxWithTitle: title, target: target, action: action)
        button.state = state ? .on : .off
        button.translatesAutoresizingMaskIntoConstraints = false
        return button
    }

    static func horizontalStack(_ views: [NSView], spacing: CGFloat = 8) -> NSStackView {
        let stack = NSStackView(views: views)
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = spacing
        stack.translatesAutoresizingMaskIntoConstraints = false
        return stack
    }

    static func verticalStack(_ views: [NSView], spacing: CGFloat = 10) -> NSStackView {
        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = spacing
        stack.translatesAutoresizingMaskIntoConstraints = false
        return stack
    }

    static func flexibleSpacer() -> NSView {
        let view = NSView()
        view.translatesAutoresizingMaskIntoConstraints = false
        view.setContentHuggingPriority(.defaultLow, for: .horizontal)
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return view
    }
}

enum HTTPStatusText {
    static func reason(for code: Int) -> String {
        switch code {
        case 100: return "Continue"
        case 101: return "Switching Protocols"
        case 200: return "OK"
        case 201: return "Created"
        case 202: return "Accepted"
        case 203: return "Non-Authoritative Information"
        case 204: return "No Content"
        case 205: return "Reset Content"
        case 206: return "Partial Content"
        case 300: return "Multiple Choices"
        case 301: return "Moved Permanently"
        case 302: return "Found"
        case 303: return "See Other"
        case 304: return "Not Modified"
        case 305: return "Use Proxy"
        case 307: return "Temporary Redirect"
        case 308: return "Permanent Redirect"
        case 400: return "Bad Request"
        case 401: return "Unauthorized"
        case 402: return "Payment Required"
        case 403: return "Forbidden"
        case 404: return "Not Found"
        case 405: return "Method Not Allowed"
        case 406: return "Not Acceptable"
        case 407: return "Proxy Authentication Required"
        case 408: return "Request Timeout"
        case 409: return "Conflict"
        case 410: return "Gone"
        case 411: return "Length Required"
        case 412: return "Precondition Failed"
        case 413: return "Payload Too Large"
        case 414: return "URI Too Long"
        case 415: return "Unsupported Media Type"
        case 416: return "Range Not Satisfiable"
        case 417: return "Expectation Failed"
        case 418: return "I'm a Teapot"
        case 422: return "Unprocessable Entity"
        case 425: return "Too Early"
        case 426: return "Upgrade Required"
        case 428: return "Precondition Required"
        case 429: return "Too Many Requests"
        case 431: return "Request Header Fields Too Large"
        case 451: return "Unavailable For Legal Reasons"
        case 500: return "Internal Server Error"
        case 501: return "Not Implemented"
        case 502: return "Bad Gateway"
        case 503: return "Service Unavailable"
        case 504: return "Gateway Timeout"
        case 505: return "HTTP Version Not Supported"
        default:
            let localized = HTTPURLResponse.localizedString(forStatusCode: code)
            return localized.isEmpty ? "HTTP \(code)" : localized
        }
    }
}

enum HeaderSuggestions {
    static let names: [String] = [
        "Accept",
        "Accept-Charset",
        "Accept-Encoding",
        "Accept-Language",
        "Authorization",
        "Cache-Control",
        "Connection",
        "Content-Encoding",
        "Content-Length",
        "Content-MD5",
        "Content-Type",
        "Cookie",
        "Date",
        "Expect",
        "From",
        "Host",
        "If-Match",
        "If-Modified-Since",
        "If-None-Match",
        "If-Range",
        "If-Unmodified-Since",
        "Max-Forwards",
        "Origin",
        "Pragma",
        "Proxy-Authorization",
        "Range",
        "Referer",
        "TE",
        "Upgrade",
        "User-Agent",
        "Via",
        "Warning",
        "X-Requested-With"
    ]

    static func values(for headerName: String) -> [String] {
        switch headerName.lowercased() {
        case "accept":
            return ["*/*", "application/json", "application/xml", "text/html", "text/plain", "application/xhtml+xml"]
        case "accept-charset":
            return ["utf-8", "iso-8859-1"]
        case "accept-encoding":
            return ["gzip, deflate, br", "gzip", "deflate", "identity"]
        case "accept-language":
            return ["en-US,en;q=0.9", "en-GB", "de", "es", "fr"]
        case "authorization", "proxy-authorization":
            return ["Bearer <token>", "Basic <credentials>"]
        case "cache-control":
            return ["no-cache", "no-store", "max-age=0"]
        case "connection":
            return ["keep-alive", "close"]
        case "content-encoding":
            return ["gzip", "deflate", "br"]
        case "content-type":
            return ["application/json", "application/x-www-form-urlencoded", "text/plain", "text/html", "application/xml"]
        case "pragma":
            return ["no-cache"]
        case "user-agent":
            return ["Rested Reloaded/1.0", "Mozilla/5.0"]
        case "x-requested-with":
            return ["XMLHttpRequest"]
        default:
            return []
        }
    }
}
