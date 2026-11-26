import Foundation

struct HeaderField {
    var name: String
    var value: String
}

struct SendOptions {
    var timeout: TimeInterval = 10
    var useCookies: Bool = true
    var allowSelfSignedCertificates: Bool = false
}

struct RequestResult {
    var method: String = ""
    var urlString: String = ""
    var requestHeaders: [HeaderField] = []
    var requestBody: Data?
    var statusCode: Int?
    var statusText: String = ""
    var responseHeaders: [HeaderField] = []
    var responseBody: Data = Data()
    var responseMIMEType: String?
    var responseTextEncodingName: String?
    var responseURL: URL?
    var elapsed: TimeInterval = 0
    var errorMessage: String?

    var statusDescription: String {
        if let code = statusCode {
            let reason = statusText.isEmpty ? HTTPStatusText.reason(for: code) : statusText
            return reason.isEmpty ? "\(code)" : "\(code) \(reason)"
        }
        return errorMessage == nil ? "No response" : "Request failed"
    }

    var isHTTPError: Bool {
        if let code = statusCode { return code >= 400 }
        return errorMessage != nil
    }
}

enum RequestBuildError: LocalizedError {
    case emptyURL
    case invalidURL(String)
    case encodingFailed

    var errorDescription: String? {
        switch self {
        case .emptyURL:
            return "Enter a URL before sending the request."
        case .invalidURL(let value):
            return "The URL is not valid: \(value)"
        case .encodingFailed:
            return "The request body cannot be encoded with the selected text encoding."
        }
    }
}

private final class SessionDelegate: NSObject, URLSessionTaskDelegate {
    let followRedirects: Bool
    let allowSelfSignedCertificates: Bool
    var actualRequest: URLRequest?

    init(followRedirects: Bool, allowSelfSignedCertificates: Bool) {
        self.followRedirects = followRedirects
        self.allowSelfSignedCertificates = allowSelfSignedCertificates
    }

    func urlSession(_ session: URLSession,
                    task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        if followRedirects {
            actualRequest = request
            completionHandler(request)
        } else {
            completionHandler(nil)
        }
    }

    func urlSession(_ session: URLSession,
                    didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        handle(challenge: challenge, completionHandler: completionHandler)
    }

    func urlSession(_ session: URLSession,
                    task: URLSessionTask,
                    didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        handle(challenge: challenge, completionHandler: completionHandler)
    }

    private func handle(challenge: URLAuthenticationChallenge,
                        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        guard allowSelfSignedCertificates,
              challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              let trust = challenge.protectionSpace.serverTrust else {
            completionHandler(.performDefaultHandling, nil)
            return
        }
        completionHandler(.useCredential, URLCredential(trust: trust))
    }
}

/// Builds and executes one HTTP request at a time.
final class RequestSender {
    static let shared = RequestSender()

    private var activeTask: URLSessionDataTask?
    private var activeSession: URLSession?
    private var activeDelegate: SessionDelegate?

    private init() {}

    /// Cancels any in-flight request.
    func cancel() {
        activeTask?.cancel()
        activeTask = nil
        activeSession?.invalidateAndCancel()
        activeSession = nil
        activeDelegate = nil
    }

    func send(_ model: RequestModel,
              options: SendOptions,
              completion: @escaping (RequestResult) -> Void) {
        cancel()

        let start = DispatchTime.now().uptimeNanoseconds

        let prepared: PreparedRequest
        do {
            prepared = try RequestSender.prepare(model: model, options: options)
        } catch {
            var result = RequestResult()
            result.method = model.httpMethod
            result.urlString = model.baseURLString
            result.errorMessage = error.localizedDescription
            DispatchQueue.main.async {
                completion(result)
            }
            return
        }

        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = max(1, options.timeout)
        configuration.timeoutIntervalForResource = max(1, options.timeout)
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCache = nil

        if options.useCookies {
            configuration.httpCookieStorage = HTTPCookieStorage.shared
            configuration.httpShouldSetCookies = true
            configuration.httpCookieAcceptPolicy = .always
        } else {
            configuration.httpCookieStorage = nil
            configuration.httpShouldSetCookies = false
            configuration.httpCookieAcceptPolicy = .never
        }

        let delegate = SessionDelegate(followRedirects: model.followRedirect,
                                       allowSelfSignedCertificates: options.allowSelfSignedCertificates)
        let session = URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)

        activeDelegate = delegate
        activeSession = session

        let task = session.dataTask(with: prepared.request) { [weak self] data, response, error in
            let end = DispatchTime.now().uptimeNanoseconds
            let elapsed = end >= start ? Double(end - start) / 1_000_000_000 : 0

            var result = RequestResult()
            let finalRequest = delegate.actualRequest ?? prepared.request
            result.method = finalRequest.httpMethod ?? prepared.method
            result.urlString = finalRequest.url?.absoluteString
                ?? prepared.request.url?.absoluteString
                ?? model.baseURLString
            let finalHeaders: [String: String] = finalRequest.allHTTPHeaderFields ?? [:]
            result.requestHeaders = RequestSender.sortedHeaders(finalHeaders)
            result.requestBody = prepared.body
            result.elapsed = elapsed

            if let httpResponse = response as? HTTPURLResponse {
                result.statusCode = httpResponse.statusCode
                result.statusText = HTTPStatusText.reason(for: httpResponse.statusCode)
                result.responseHeaders = RequestSender.sortedHeaders(httpResponse.allHeaderFields)
                result.responseMIMEType = httpResponse.mimeType
                result.responseTextEncodingName = httpResponse.textEncodingName
                result.responseURL = httpResponse.url
            }

            result.responseBody = data ?? Data()
            if let error = error {
                result.errorMessage = RequestSender.describe(error)
            } else if response == nil {
                result.errorMessage = "The server did not return a response."
            }

            session.finishTasksAndInvalidate()

            DispatchQueue.main.async {
                if let sender = self,
                   let active = sender.activeSession,
                   active === session {
                    sender.activeSession = nil
                    sender.activeDelegate = nil
                    sender.activeTask = nil
                }
                completion(result)
            }
        }

        activeTask = task
        task.resume()
    }

    // MARK: - Request preparation

    private struct PreparedRequest {
        let request: URLRequest
        let method: String
        let body: Data?
    }

    private struct NameValuePair {
        let name: String
        let value: String
    }

    private static func prepare(model: RequestModel, options: SendOptions) throws -> PreparedRequest {
        let strippedMethod = model.httpMethod.trimmingCharacters(in: .whitespacesAndNewlines)
        let candidateMethod = strippedMethod.isEmpty ? "GET" : strippedMethod.uppercased()
        let methodCharacters = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_")
        let method = candidateMethod.unicodeScalars.allSatisfy { methodCharacters.contains($0) }
            ? candidateMethod
            : "GET"
        let pairs = model.enabledParameters.map {
            NameValuePair(name: $0.name, value: $0.value)
        }

        let methodUsesBody = method == "POST" || method == "PUT" || method == "PATCH"
        let sendsParametersInBody = methodUsesBody && !model.usingHTTPBody && !pairs.isEmpty

        let url = try buildURL(from: model.baseURLString,
                               parameters: pairs,
                               appendParameters: !sendsParametersInBody)

        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = max(1, options.timeout)

        for header in model.headers where header.inUse {
            let name = header.key
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: "\r", with: " ")
                .replacingOccurrences(of: "\n", with: " ")
            guard !name.isEmpty else { continue }
            let value = header.value
                .replacingOccurrences(of: "\r", with: " ")
                .replacingOccurrences(of: "\n", with: " ")
            request.setValue(value, forHTTPHeaderField: name)
        }

        var body: Data?
        if model.usingHTTPBody {
            let encoding = String.Encoding(rawValue: model.stringEncoding)
            guard let data = model.bodyString.data(using: encoding) else {
                throw RequestBuildError.encodingFailed
            }
            body = data
            request.httpBody = data
        } else if sendsParametersInBody {
            if model.parametersType == 1 {
                let json = jsonString(from: pairs)
                let data = Data(json.utf8)
                body = data
                request.httpBody = data
                if request.value(forHTTPHeaderField: "Content-Type") == nil {
                    request.setValue("application/json; charset=utf-8",
                                     forHTTPHeaderField: "Content-Type")
                }
            } else {
                let form = pairs
                    .map { "\(formEncode($0.name))=\(formEncode($0.value))" }
                    .joined(separator: "&")
                let data = Data(form.utf8)
                body = data
                request.httpBody = data
                if request.value(forHTTPHeaderField: "Content-Type") == nil {
                    request.setValue("application/x-www-form-urlencoded; charset=utf-8",
                                     forHTTPHeaderField: "Content-Type")
                }
            }
        }

        if request.value(forHTTPHeaderField: "Authorization") == nil,
           let authorization = authorizationHeader(for: model) {
            request.setValue(authorization, forHTTPHeaderField: "Authorization")
        }

        return PreparedRequest(request: request, method: method, body: body)
    }

    private static func buildURL(from baseURLString: String,
                                 parameters: [NameValuePair],
                                 appendParameters: Bool) throws -> URL {
        var raw = baseURLString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { throw RequestBuildError.emptyURL }
        if !raw.contains("://") {
            raw = "http://" + raw
        }
        guard var components = URLComponents(string: raw) else {
            throw RequestBuildError.invalidURL(baseURLString)
        }
        if components.scheme == nil {
            components.scheme = "http"
        }
        if appendParameters && !parameters.isEmpty {
            var items = components.queryItems ?? []
            for parameter in parameters {
                items.append(URLQueryItem(name: parameter.name, value: parameter.value))
            }
            components.queryItems = items
        }
        guard let url = components.url else {
            throw RequestBuildError.invalidURL(baseURLString)
        }
        return url
    }

    private static func authorizationHeader(for model: RequestModel) -> String? {
        switch model.authMethod {
        case "basic":
            var user = model.username
            var password = model.password
            if (user.isEmpty || password.isEmpty) && model.rememberCredential,
               let stored = CredentialStore.shared.loadBasic(documentID: model.documentID) {
                if user.isEmpty { user = stored.username }
                if password.isEmpty { password = stored.password }
            }
            guard let data = "\(user):\(password)".data(using: .utf8) else { return nil }
            return "Basic \(data.base64EncodedString())"
        case "bearer":
            var token = model.bearerToken
            if token.isEmpty && model.rememberCredential,
               let stored = CredentialStore.shared.loadBearer(documentID: model.documentID) {
                token = stored
            }
            let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : "Bearer \(trimmed)"
        default:
            return nil
        }
    }

    private static func formEncode(_ value: String) -> String {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&+=?#")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }

    private static func jsonString(from pairs: [NameValuePair]) -> String {
        let members = pairs.map { pair in
            "\"\(jsonEscape(pair.name))\":\"\(jsonEscape(pair.value))\""
        }
        return "{" + members.joined(separator: ",") + "}"
    }

    private static func jsonEscape(_ value: String) -> String {
        var output = ""
        for scalar in value.unicodeScalars {
            switch scalar.value {
            case 0x22:
                output += "\\\""
            case 0x5C:
                output += "\\\\"
            case 0x0A:
                output += "\\n"
            case 0x0D:
                output += "\\r"
            case 0x09:
                output += "\\t"
            case 0x08:
                output += "\\b"
            case 0x0C:
                output += "\\f"
            default:
                if scalar.value < 0x20 {
                    output += String(format: "\\u%04x", scalar.value)
                } else {
                    output.unicodeScalars.append(scalar)
                }
            }
        }
        return output
    }

    private static func sortedHeaders(_ headers: [String: String]) -> [HeaderField] {
        return headers
            .map { HeaderField(name: $0.key, value: $0.value) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private static func sortedHeaders(_ headers: [AnyHashable: Any]) -> [HeaderField] {
        return headers
            .map { HeaderField(name: String(describing: $0.key), value: String(describing: $0.value)) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private static func describe(_ error: Error) -> String {
        if let urlError = error as? URLError {
            if urlError.code == .cancelled {
                return "Request cancelled."
            }
            if let failingURL = urlError.failingURL {
                return "\(urlError.localizedDescription) (\(failingURL.absoluteString))"
            }
            return urlError.localizedDescription
        }
        return error.localizedDescription
    }
}
