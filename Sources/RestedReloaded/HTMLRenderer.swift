import Foundation

enum ResponseDisplayMode: Int, CaseIterable {
    case defaultMode = 0
    case plainText = 1
    case xmlHTML = 2
    case json = 3
    case hex = 4
    case renderedHTML = 5

    var title: String {
        switch self {
        case .defaultMode: return "Default"
        case .plainText: return "Plain-text"
        case .xmlHTML: return "XML/HTML"
        case .json: return "JSON"
        case .hex: return "Hex"
        case .renderedHTML: return "Rendered HTML"
        }
    }
}

/// Generates the response viewer document. Everything that comes from the
/// request or the server is escaped before it is inserted into the page.
enum HTMLRenderer {
    private static let maximumBodyCharacters = 2_000_000
    private static let maximumHexBytes = 262_144

    // MARK: - Public pages

    static func page(for result: RequestResult,
                     mode: ResponseDisplayMode,
                     isDark: Bool,
                     prettyPrint: Bool) -> String {
        let responseContentType = resolvedContentType(for: result)
        let responseDisplay = bodyDisplay(data: result.responseBody,
                                          mode: mode,
                                          contentType: responseContentType,
                                          prettyPrint: prettyPrint)
        let requestContentType = headerValue("Content-Type", in: result.requestHeaders)
        let requestDisplay = bodyDisplay(data: result.requestBody ?? Data(),
                                         mode: .plainText,
                                         contentType: requestContentType,
                                         prettyPrint: false)

        let method = escape(result.method.isEmpty ? "GET" : result.method)
        let url = escape(result.urlString.isEmpty ? "(no URL)" : result.urlString)
        let status = escape(result.statusDescription)
        let statusClass = self.statusClass(for: result)
        let timing = result.elapsed > 0
            ? String(format: "%.0f ms", result.elapsed * 1000)
            : "—"

        var finalURLLine = ""
        if let responseURL = result.responseURL?.absoluteString,
           !responseURL.isEmpty,
           responseURL != result.urlString {
            finalURLLine = "<div class=\"final-url\">Final URL: \(escape(responseURL))</div>"
        }

        let errorCard: String
        if let message = result.errorMessage, !message.isEmpty {
            errorCard = "<div class=\"card errorcard\"><h2>Error</h2>"
                + "<p class=\"errortext\">\(escape(message))</p></div>"
        } else {
            errorCard = ""
        }

        let requestHeadersCard = card(title: "Request Headers",
                                      content: headersTable(result.requestHeaders))
        let requestBodyCard = card(title: "Request Body",
                                   content: bodyContent(requestDisplay.text,
                                                        truncated: requestDisplay.truncated,
                                                        emptyText: "No request body"))
        let responseHeadersCard = card(title: "Response Headers",
                                       content: headersTable(result.responseHeaders))
        let responseBodyCard = card(title: "Response Body",
                                    content: bodyContent(responseDisplay.text,
                                                         truncated: responseDisplay.truncated,
                                                         emptyText: "Empty response body"))

        let bodyClass = isDark ? "dark" : "light"

        return """
        <!DOCTYPE html>
        <html lang="en">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <style>
        \(styleSheet)
        </style>
        </head>
        <body class="\(bodyClass)">
        <main class="page">
        <header class="topcard">
        <div class="request-line">
        <span class="method">\(method)</span>
        <span class="url">\(url)</span>
        </div>
        \(finalURLLine)
        <div class="meta">
        <span class="status \(statusClass)">\(status)</span>
        <span class="timing">\(escape(timing))</span>
        </div>
        </header>
        \(errorCard)
        \(requestHeadersCard)
        \(requestBodyCard)
        \(responseHeadersCard)
        \(responseBodyCard)
        </main>
        </body>
        </html>
        """
    }

    static func placeholderPage(isDark: Bool) -> String {
        let bodyClass = isDark ? "dark" : "light"
        return """
        <!DOCTYPE html>
        <html lang="en">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <style>
        \(styleSheet)
        </style>
        </head>
        <body class="\(bodyClass)">
        <main class="page">
        <div class="empty-state">
        <div class="empty-glyph">&#8644;</div>
        <h1>Rested Reloaded</h1>
        <p>Send a request with &#8984;&#8617; to see the response details here.</p>
        </div>
        </main>
        </body>
        </html>
        """
    }

    // MARK: - Display formatting

    static func escape(_ value: String) -> String {
        var escaped = value
        escaped = escaped.replacingOccurrences(of: "&", with: "&amp;")
        escaped = escaped.replacingOccurrences(of: "<", with: "&lt;")
        escaped = escaped.replacingOccurrences(of: ">", with: "&gt;")
        escaped = escaped.replacingOccurrences(of: "\"", with: "&quot;")
        escaped = escaped.replacingOccurrences(of: "'", with: "&#39;")
        return escaped
    }

    static func prettyJSON(_ data: Data) -> String? {
        guard !data.isEmpty else { return nil }
        guard let object = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else {
            return nil
        }
        guard let pretty = try? JSONSerialization.data(withJSONObject: object,
                                                       options: [.prettyPrinted, .fragmentsAllowed]) else {
            return nil
        }
        return String(data: pretty, encoding: .utf8)
    }

    static func prettyXML(_ data: Data) -> String? {
        guard !data.isEmpty else { return nil }
        guard let document = try? XMLDocument(data: data, options: [.nodeLoadExternalEntitiesNever]) else {
            return nil
        }
        let output = document.xmlData(options: [.nodePrettyPrint])
        return String(data: output, encoding: .utf8)
    }

    static func hexDump(_ data: Data) -> String {
        guard !data.isEmpty else { return "" }
        var lines: [String] = []
        var offset = 0
        let bytes = [UInt8](data)
        while offset < bytes.count {
            let end = min(offset + 16, bytes.count)
            var hex = ""
            var ascii = ""
            for index in 0..<16 {
                if offset + index < end {
                    let byte = bytes[offset + index]
                    hex += String(format: "%02x ", byte)
                    if byte >= 32 && byte < 127 {
                        ascii += String(UnicodeScalar(byte))
                    } else {
                        ascii += "."
                    }
                } else {
                    hex += "   "
                }
                if index == 7 {
                    hex += " "
                }
            }
            let prefix = String(format: "%08x  ", UInt32(truncatingIfNeeded: offset))
            lines.append(prefix + hex + " |" + ascii + "|")
            offset = end
        }
        return lines.joined(separator: "\n")
    }

    static func decodedText(from data: Data, contentType: String?) -> String {
        if let charsetName = charsetName(from: contentType),
           let encoding = stringEncoding(for: charsetName),
           let text = String(data: data, encoding: encoding) {
            return text
        }
        if let text = String(data: data, encoding: .utf8) {
            return text
        }
        if let text = String(data: data, encoding: .isoLatin1) {
            return text
        }
        return String(decoding: data, as: UTF8.self)
    }

    // MARK: - Private helpers

    private static func bodyDisplay(data: Data,
                                    mode: ResponseDisplayMode,
                                    contentType: String?,
                                    prettyPrint: Bool) -> (text: String, truncated: Bool) {
        guard !data.isEmpty else { return ("", false) }

        switch mode {
        case .hex:
            return hexText(from: data)
        case .json:
            if let pretty = prettyJSON(data) {
                return truncate(pretty)
            }
            return truncate(displayText(from: data, contentType: contentType))
        case .xmlHTML:
            if let pretty = prettyXML(data) {
                return truncate(pretty)
            }
            return truncate(displayText(from: data, contentType: contentType))
        case .plainText:
            return truncate(displayText(from: data, contentType: contentType))
        case .renderedHTML:
            return truncate(displayText(from: data, contentType: contentType))
        case .defaultMode:
            if prettyPrint {
                return defaultFormatted(data: data, contentType: contentType)
            }
            return truncate(displayText(from: data, contentType: contentType))
        }
    }

    private static func defaultFormatted(data: Data, contentType: String?) -> (text: String, truncated: Bool) {
        if isProbablyBinary(data) {
            return hexText(from: data)
        }

        let lowerType = (contentType ?? "").lowercased()
        if lowerType.contains("json"), let pretty = prettyJSON(data) {
            return truncate(pretty)
        }
        if (lowerType.contains("xml") || lowerType.contains("html")),
           let pretty = prettyXML(data) {
            return truncate(pretty)
        }

        let raw = decodedText(from: data, contentType: contentType)
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("{") || trimmed.hasPrefix("["),
           let pretty = prettyJSON(data) {
            return truncate(pretty)
        }
        if trimmed.hasPrefix("<"), let pretty = prettyXML(data) {
            return truncate(pretty)
        }
        return truncate(raw)
    }

    private static func displayText(from data: Data, contentType: String?) -> String {
        if isProbablyBinary(data) {
            return hexDump(data)
        }
        return decodedText(from: data, contentType: contentType)
    }

    private static func hexText(from data: Data) -> (text: String, truncated: Bool) {
        if data.count > maximumHexBytes {
            let limited = Data(data.prefix(maximumHexBytes))
            return (hexDump(limited), true)
        }
        return (hexDump(data), false)
    }

    private static func truncate(_ text: String) -> (text: String, truncated: Bool) {
        if text.count <= maximumBodyCharacters {
            return (text, false)
        }
        return (String(text.prefix(maximumBodyCharacters)), true)
    }

    private static func isProbablyBinary(_ data: Data) -> Bool {
        let limit = min(data.count, 4096)
        guard limit > 0 else { return false }
        for index in 0..<limit {
            if data[index] == 0 {
                return true
            }
        }
        return false
    }

    private static func headerValue(_ name: String, in headers: [HeaderField]) -> String? {
        for header in headers where header.name.caseInsensitiveCompare(name) == .orderedSame {
            return header.value
        }
        return nil
    }

    private static func resolvedContentType(for result: RequestResult) -> String? {
        var mimeType = result.responseMIMEType
            ?? headerValue("Content-Type", in: result.responseHeaders)
        if let charset = result.responseTextEncodingName,
           let base = mimeType,
           !base.lowercased().contains("charset=") {
            mimeType = base + "; charset=" + charset
        }
        return mimeType
    }

    private static func charsetName(from contentType: String?) -> String? {
        guard let contentType = contentType else { return nil }
        let pieces = contentType.split(separator: ";")
        guard pieces.count > 1 else { return nil }
        for piece in pieces.dropFirst() {
            let trimmed = piece.trimmingCharacters(in: .whitespacesAndNewlines)
            let lower = trimmed.lowercased()
            guard lower.hasPrefix("charset=") else { continue }
            var value = String(trimmed.dropFirst("charset=".count))
            value = value.trimmingCharacters(in: CharacterSet(charactersIn: "\"' "))
            return value.isEmpty ? nil : value
        }
        return nil
    }

    private static func stringEncoding(for name: String) -> String.Encoding? {
        switch name.lowercased() {
        case "utf-8", "utf8":
            return .utf8
        case "us-ascii", "ascii":
            return .ascii
        case "iso-8859-1", "iso8859-1", "latin1", "iso-latin-1":
            return .isoLatin1
        case "utf-16", "utf16":
            return .utf16
        case "utf-16be":
            return .utf16BigEndian
        case "utf-16le":
            return .utf16LittleEndian
        case "windows-1252", "cp1252":
            return .windowsCP1252
        default:
            return nil
        }
    }

    private static func statusClass(for result: RequestResult) -> String {
        if result.errorMessage != nil {
            return "error"
        }
        guard let code = result.statusCode else {
            return "neutral"
        }
        if code >= 500 {
            return "error"
        }
        if code >= 400 {
            return "warning"
        }
        if code >= 300 {
            return "warning"
        }
        return "success"
    }

    private static func headersTable(_ headers: [HeaderField]) -> String {
        guard !headers.isEmpty else {
            return "<div class=\"empty\">No headers</div>"
        }
        var rows = ""
        for header in headers {
            rows += "<tr><th>\(escape(header.name))</th><td>\(escape(header.value))</td></tr>"
        }
        return "<table class=\"headers\"><tbody>\(rows)</tbody></table>"
    }

    private static func card(title: String, content: String) -> String {
        return "<section class=\"card\"><h2>\(escape(title))</h2>\(content)</section>"
    }

    private static func bodyContent(_ text: String, truncated: Bool, emptyText: String) -> String {
        var content = ""
        if truncated {
            content += "<div class=\"notice\">Display truncated to keep the viewer responsive.</div>"
        }
        if text.isEmpty {
            content += "<div class=\"empty\">\(escape(emptyText))</div>"
        } else {
            content += "<pre class=\"body\">\(escape(text))</pre>"
        }
        return content
    }

    private static let styleSheet = """
    html, body {
        margin: 0;
        padding: 0;
    }
    body {
        background: var(--bg);
        color: var(--text);
        font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", "Helvetica Neue", sans-serif;
        font-size: 13px;
        line-height: 1.45;
        -webkit-font-smoothing: antialiased;
    }
    body.light {
        --bg: #f2f2f7;
        --card: #ffffff;
        --text: #1c1c1e;
        --secondary: #6e6e73;
        --border: #d8d8dc;
        --code-bg: #f7f7f9;
        --accent: #0a84ff;
        --pill-bg: #e8f0fe;
        --pill-text: #0b57d0;
        --success-bg: #e6f4ea;
        --success-text: #1e6b3a;
        --warning-bg: #fff4d6;
        --warning-text: #8a5a00;
        --error-bg: #fdecea;
        --error-text: #a12b20;
        --shadow: 0 1px 2px rgba(0, 0, 0, 0.06);
    }
    body.dark {
        --bg: #1e1e1e;
        --card: #252526;
        --text: #f2f2f7;
        --secondary: #a1a1a6;
        --border: #3a3a3c;
        --code-bg: #2d2d30;
        --accent: #64b5ff;
        --pill-bg: #1d3a5f;
        --pill-text: #9cccff;
        --success-bg: #173b26;
        --success-text: #8ee0a6;
        --warning-bg: #3e3113;
        --warning-text: #f2c66d;
        --error-bg: #431f1b;
        --error-text: #ff9d91;
        --shadow: 0 1px 2px rgba(0, 0, 0, 0.35);
    }
    .page {
        padding: 18px;
        max-width: 1200px;
        margin: 0 auto;
    }
    .topcard {
        background: var(--card);
        border: 1px solid var(--border);
        border-radius: 12px;
        padding: 16px;
        box-shadow: var(--shadow);
    }
    .request-line {
        display: flex;
        align-items: center;
        gap: 10px;
        flex-wrap: wrap;
    }
    .method {
        display: inline-block;
        background: var(--pill-bg);
        color: var(--pill-text);
        border-radius: 6px;
        padding: 2px 8px;
        font-family: ui-monospace, "SF Mono", Menlo, monospace;
        font-size: 12px;
        font-weight: 700;
        letter-spacing: 0.03em;
    }
    .url {
        font-family: ui-monospace, "SF Mono", Menlo, monospace;
        font-size: 12.5px;
        color: var(--text);
        overflow-wrap: anywhere;
        word-break: break-all;
    }
    .final-url {
        margin-top: 8px;
        color: var(--secondary);
        font-family: ui-monospace, "SF Mono", Menlo, monospace;
        font-size: 11.5px;
        overflow-wrap: anywhere;
        word-break: break-all;
    }
    .meta {
        display: flex;
        align-items: center;
        gap: 12px;
        margin-top: 12px;
        flex-wrap: wrap;
    }
    .status {
        display: inline-block;
        border-radius: 999px;
        padding: 3px 10px;
        font-size: 12px;
        font-weight: 600;
    }
    .status.success {
        background: var(--success-bg);
        color: var(--success-text);
    }
    .status.warning {
        background: var(--warning-bg);
        color: var(--warning-text);
    }
    .status.error {
        background: var(--error-bg);
        color: var(--error-text);
    }
    .status.neutral {
        background: var(--code-bg);
        color: var(--secondary);
    }
    .timing {
        color: var(--secondary);
        font-size: 12px;
        font-variant-numeric: tabular-nums;
    }
    .card {
        background: var(--card);
        border: 1px solid var(--border);
        border-radius: 12px;
        padding: 14px 16px;
        margin-top: 14px;
        box-shadow: var(--shadow);
    }
    .card h2 {
        font-size: 11.5px;
        letter-spacing: 0.05em;
        text-transform: uppercase;
        color: var(--secondary);
        margin: 0 0 10px 0;
        font-weight: 600;
    }
    .errorcard {
        border-color: var(--error-text);
    }
    .errortext {
        color: var(--error-text);
        margin: 0;
        font-family: ui-monospace, "SF Mono", Menlo, monospace;
        font-size: 12px;
        white-space: pre-wrap;
        overflow-wrap: anywhere;
    }
    table.headers {
        border-collapse: collapse;
        width: 100%;
        table-layout: fixed;
    }
    table.headers th {
        text-align: left;
        vertical-align: top;
        width: 30%;
        padding: 5px 10px 5px 0;
        color: var(--secondary);
        font-family: ui-monospace, "SF Mono", Menlo, monospace;
        font-size: 11.5px;
        font-weight: 600;
        overflow-wrap: anywhere;
    }
    table.headers td {
        text-align: left;
        vertical-align: top;
        padding: 5px 0;
        font-family: ui-monospace, "SF Mono", Menlo, monospace;
        font-size: 11.5px;
        overflow-wrap: anywhere;
        word-break: break-all;
    }
    table.headers tr + tr th,
    table.headers tr + tr td {
        border-top: 1px solid var(--border);
    }
    pre.body {
        background: var(--code-bg);
        border: 1px solid var(--border);
        border-radius: 8px;
        padding: 12px;
        margin: 0;
        overflow-x: auto;
        white-space: pre-wrap;
        overflow-wrap: anywhere;
        font-family: ui-monospace, "SF Mono", Menlo, monospace;
        font-size: 12px;
        line-height: 1.5;
        color: var(--text);
    }
    .empty {
        color: var(--secondary);
        font-style: italic;
    }
    .notice {
        color: var(--warning-text);
        background: var(--warning-bg);
        border-radius: 8px;
        padding: 7px 10px;
        margin-bottom: 10px;
        font-size: 12px;
    }
    .empty-state {
        min-height: 70vh;
        display: flex;
        flex-direction: column;
        align-items: center;
        justify-content: center;
        text-align: center;
        color: var(--secondary);
    }
    .empty-glyph {
        font-size: 42px;
        color: var(--accent);
        margin-bottom: 10px;
    }
    .empty-state h1 {
        font-size: 22px;
        color: var(--text);
        margin: 0 0 6px 0;
        font-weight: 600;
    }
    .empty-state p {
        margin: 0;
        font-size: 13px;
    }
    """
}
