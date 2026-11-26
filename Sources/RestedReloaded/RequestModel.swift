import Foundation

final class HeaderItem {
    var key: String
    var value: String
    var inUse: Bool

    init(key: String = "", value: String = "", inUse: Bool = true) {
        self.key = key
        self.value = value
        self.inUse = inUse
    }
}

final class ParameterItem {
    var name: String
    var value: String
    var inUse: Bool

    init(name: String = "", value: String = "", inUse: Bool = true) {
        self.name = name
        self.value = value
        self.inUse = inUse
    }
}

enum RequestModelError: LocalizedError {
    case invalidPropertyList

    var errorDescription: String? {
        switch self {
        case .invalidPropertyList:
            return "The .request file does not contain a valid property-list dictionary."
        }
    }
}

/// The request document model. It is deliberately a plain class rather than an
/// NSDocument so that a single window controller can manage the whole document
/// lifecycle without nib files.
final class RequestModel {
    var baseURLString: String = ""
    var httpMethod: String = "GET"
    var headers: [HeaderItem] = []
    var parameters: [ParameterItem] = []
    var parametersType: Int = 0          // 0 = form-encoded, 1 = JSON-encoded
    var usingHTTPBody: Bool = false
    var bodyString: String = ""
    var stringEncoding: UInt = String.Encoding.utf8.rawValue
    var authMethod: String = "none"      // "none", "basic", "bearer"
    var username: String = ""
    var rememberCredential: Bool = false
    var followRedirect: Bool = true
    var presentBeforeChallenge: Bool = false
    var handleJSONPCallbacks: Bool = false
    var jsonpScript: String = ""
    var documentID: String = UUID().uuidString
    var paramBodyUIChoice: Int = 0       // 0 = parameters, 1 = HTTP body

    // Transient values. They are intentionally never written to the document.
    var password: String = ""
    var bearerToken: String = ""

    init() {}

    init(dictionary: [String: Any]) {
        baseURLString = RequestModel.stringValue(dictionary["baseURL"]) ?? ""

        let method = RequestModel.stringValue(dictionary["httpMethod"]) ?? "GET"
        httpMethod = method.isEmpty ? "GET" : method.uppercased()

        let rawHeaders = dictionary["headers"] as? [Any] ?? []
        headers = rawHeaders.compactMap { entry in
            guard let item = entry as? [String: Any] else { return nil }
            let key = RequestModel.stringValue(item["key"])
                ?? RequestModel.stringValue(item["header"])
                ?? ""
            let value = RequestModel.stringValue(item["value"]) ?? ""
            guard !key.isEmpty || !value.isEmpty else { return nil }
            let inUse = RequestModel.boolValue(item["inUse"]) ?? true
            return HeaderItem(key: key, value: value, inUse: inUse)
        }

        let rawParameters = dictionary["parameters"] as? [Any] ?? []
        parameters = rawParameters.compactMap { entry in
            guard let item = entry as? [String: Any] else { return nil }
            let name = RequestModel.stringValue(item["name"])
                ?? RequestModel.stringValue(item["parameter"])
                ?? ""
            let value = RequestModel.stringValue(item["value"]) ?? ""
            guard !name.isEmpty || !value.isEmpty else { return nil }
            let inUse = RequestModel.boolValue(item["inUse"]) ?? true
            return ParameterItem(name: name, value: value, inUse: inUse)
        }

        let paramType = RequestModel.intValue(dictionary["parametersType"]) ?? 0
        parametersType = paramType == 1 ? 1 : 0

        usingHTTPBody = RequestModel.boolValue(dictionary["usingHTTPBody"]) ?? false
        bodyString = RequestModel.stringValue(dictionary["bodyString"]) ?? ""

        let rawEncoding = RequestModel.intValue(dictionary["stringEncoding"])
            ?? Int(String.Encoding.utf8.rawValue)
        stringEncoding = rawEncoding > 0 ? UInt(rawEncoding) : String.Encoding.utf8.rawValue

        username = RequestModel.stringValue(dictionary["username"]) ?? ""

        var storedAuth = (RequestModel.stringValue(dictionary["authMethod"]) ?? "").lowercased()
        if storedAuth != "none" && storedAuth != "basic" && storedAuth != "bearer" {
            // Files written by Rested 2.x have no authMethod key. A non-empty
            // username in those files meant HTTP Basic authentication.
            storedAuth = username.isEmpty ? "none" : "basic"
        }
        authMethod = storedAuth

        followRedirect = RequestModel.boolValue(dictionary["followRedirect"]) ?? true
        presentBeforeChallenge = RequestModel.boolValue(dictionary["presentBeforeChallenge"]) ?? false
        handleJSONPCallbacks = RequestModel.boolValue(dictionary["handleJSONPCallbacks"]) ?? false
        jsonpScript = RequestModel.stringValue(dictionary["jsonpScript"]) ?? ""

        let uiChoice = RequestModel.intValue(dictionary["paramBodyUIChoice"]) ?? 0
        paramBodyUIChoice = uiChoice == 1 ? 1 : 0

        if let storedID = RequestModel.stringValue(dictionary["documentID"]), !storedID.isEmpty {
            documentID = storedID
        }
    }

    // MARK: - Persistence

    static func load(from data: Data) throws -> RequestModel {
        let object = try PropertyListSerialization.propertyList(from: data, options: [], format: nil)
        guard let dictionary = object as? [String: Any] else {
            throw RequestModelError.invalidPropertyList
        }
        return RequestModel(dictionary: dictionary)
    }

    func dictionaryRepresentation() -> [String: Any] {
        let headerDictionaries: [[String: Any]] = headers.map { item in
            ["key": item.key, "value": item.value, "inUse": item.inUse]
        }
        let parameterDictionaries: [[String: Any]] = parameters.map { item in
            ["name": item.name, "value": item.value, "inUse": item.inUse]
        }

        var dictionary: [String: Any] = [
            "baseURL": baseURLString,
            "headers": headerDictionaries,
            "parameters": parameterDictionaries,
            "httpMethod": httpMethod,
            "stringEncoding": Int(stringEncoding),
            "shouldStorePassword": false,
            "usingHTTPBody": usingHTTPBody,
            "bodyString": bodyString,
            "followRedirect": followRedirect,
            "handleJSONPCallbacks": handleJSONPCallbacks,
            "jsonpScript": jsonpScript,
            "presentBeforeChallenge": presentBeforeChallenge,
            "parametersType": parametersType,
            "paramBodyUIChoice": paramBodyUIChoice,
            "authMethod": authMethod,
            "documentID": documentID
        ]

        if !username.isEmpty {
            dictionary["username"] = username
        }
        return dictionary
    }

    func plistData() throws -> Data {
        return try PropertyListSerialization.data(fromPropertyList: dictionaryRepresentation(),
                                                 format: .binary,
                                                 options: 0)
    }

    // MARK: - Convenience

    var enabledHeaders: [HeaderItem] {
        return headers.filter {
            $0.inUse && !$0.key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    var enabledParameters: [ParameterItem] {
        return parameters.filter {
            $0.inUse && !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    // MARK: - Plist value coercion

    private static func stringValue(_ value: Any?) -> String? {
        if let string = value as? String { return string }
        if let number = value as? NSNumber { return number.stringValue }
        return nil
    }

    private static func boolValue(_ value: Any?) -> Bool? {
        if let boolean = value as? Bool { return boolean }
        if let number = value as? NSNumber { return number.boolValue }
        return nil
    }

    private static func intValue(_ value: Any?) -> Int? {
        if let integer = value as? Int { return integer }
        if let number = value as? NSNumber { return number.intValue }
        if let string = value as? String { return Int(string) }
        return nil
    }
}
