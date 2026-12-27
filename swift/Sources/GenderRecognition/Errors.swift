import Foundation

/// What the API sent with an HTTP error status.
public struct APIErrorResponse: Sendable {
    /// HTTP status code.
    public let status: Int
    /// The API's error message, or a general one when it sent none.
    public let message: String
    /// Machine-readable code when the API sends one, for example `RATE_LIMIT_EXCEEDED`.
    public let code: String?
    /// Extra explanation when the API sends one, for example the required and available credits.
    public let detailedMessage: String?
    /// Structured details when the API sends them, for example `limit`, `used` and `reset_date`.
    public let details: [String: JSONValue]?
    /// What the API suggests doing next, when it says.
    public let suggestedAction: String?
    /// The response body: parsed JSON, or the raw text as a `.string` when it is not JSON.
    public let body: JSONValue?
    /// The response headers, with lower-case names.
    public let headers: [String: String]

    public init(
        status: Int,
        message: String,
        code: String? = nil,
        detailedMessage: String? = nil,
        details: [String: JSONValue]? = nil,
        suggestedAction: String? = nil,
        body: JSONValue? = nil,
        headers: [String: String] = [:]
    ) {
        self.status = status
        self.message = message
        self.code = code
        self.detailedMessage = detailedMessage
        self.details = details
        self.suggestedAction = suggestedAction
        self.body = body
        self.headers = headers
    }
}

/// Every error this package throws itself. A file that can't be read throws Foundation's own
/// error, and a cancelled task throws `CancellationError`.
public enum GenderRecognitionError: Error, Sendable {
    /// No API key was given and `GENDERRECOGNITION_API_KEY` is not set.
    case missingAPIKey(message: String)
    /// A wrong argument, such as an empty first name. Thrown before any request is sent.
    case invalidArgument(message: String)
    /// HTTP 400 and other 4xx: the request was not valid (missing name, unsupported file type…).
    case badRequest(APIErrorResponse)
    /// HTTP 401: no API key or an invalid key. An older 404 "Invalid API key" answer is treated the same.
    case authentication(APIErrorResponse)
    /// Not enough credits left on the key (HTTP 402, or 400 with `RATE_LIMIT_EXCEEDED`).
    case quotaExceeded(APIErrorResponse)
    /// HTTP 404: usually a wrong `baseURL`.
    case notFound(APIErrorResponse)
    /// HTTP 429: too many requests in a short time.
    case rateLimit(APIErrorResponse)
    /// HTTP 5xx: the API could not process the request.
    case server(APIErrorResponse)
    /// Any other answer that is not a result: a redirect, or a success response that could not be read.
    case api(APIErrorResponse)
    /// The API could not be reached (DNS, refused or reset connection).
    case connection(message: String, underlying: (any Error)?)
    /// No complete answer within the timeout.
    case timeout(message: String)

    /// The API's answer, for the errors that come from an HTTP response.
    public var response: APIErrorResponse? {
        switch self {
        case .badRequest(let response), .authentication(let response), .quotaExceeded(let response),
             .notFound(let response), .rateLimit(let response), .server(let response), .api(let response):
            return response
        case .missingAPIKey, .invalidArgument, .connection, .timeout:
            return nil
        }
    }

    /// HTTP status code, when the error comes from an HTTP response.
    public var status: Int? { response?.status }

    /// The API's machine-readable error code, when it sent one.
    public var code: String? { response?.code }

    /// A description of what went wrong.
    public var message: String {
        switch self {
        case .missingAPIKey(let message), .invalidArgument(let message), .timeout(let message):
            return message
        case .connection(let message, _):
            return message
        case .badRequest(let response), .authentication(let response), .quotaExceeded(let response),
             .notFound(let response), .rateLimit(let response), .server(let response), .api(let response):
            return response.message
        }
    }

    /// `true` for `.connection` and `.timeout`: no answer came back from the API.
    public var isConnectionError: Bool {
        switch self {
        case .connection, .timeout: return true
        default: return false
        }
    }
}

extension GenderRecognitionError: LocalizedError, CustomStringConvertible {
    public var errorDescription: String? { message }
    public var description: String { message }
}

/// Picks the error case and message for an HTTP error response.
func errorFromResponse(status: Int, body: JSONValue, headers: [String: String]) -> GenderRecognitionError {
    var message = "Request failed with HTTP \(status)"
    var code: String?
    var detailedMessage: String?
    var details: [String: JSONValue]?
    var suggestedAction: String?

    // The API sends either { "error": "text", "code": "..." } (the code is not
    // always there) or
    // { "error": { code, message, detailedMessage, details, suggested_action } }.
    switch body {
    case .object(let object):
        if let text = object["error"]?.stringValue, !text.trimmed.isEmpty {
            message = text
        } else if let detail = object["error"]?.objectValue {
            if let text = detail["message"]?.stringValue, !text.isEmpty {
                message = text
            } else if let text = detail["code"]?.stringValue, !text.isEmpty {
                message = text
            }
            code = detail["code"]?.stringValue
            detailedMessage = detail["detailedMessage"]?.stringValue
            details = detail["details"]?.objectValue
            suggestedAction = detail["suggested_action"]?.stringValue
        } else if let text = object["message"]?.stringValue, !text.trimmed.isEmpty {
            message = text
        }
        code = code ?? object["code"]?.stringValue
    case .string(let raw):
        let text = raw.trimmed
        if !text.isEmpty, text.count <= 300, !text.hasPrefix("<") { message = "\(message): \(text)" }
    default:
        break
    }

    let response = APIErrorResponse(
        status: status, message: message, code: code, detailedMessage: detailedMessage,
        details: details, suggestedAction: suggestedAction, body: body, headers: headers
    )
    let lower = message.lowercased()
    if status == 401 || (status == 404 && lower.contains("invalid api key")) { return .authentication(response) }
    if status == 402 || code == "RATE_LIMIT_EXCEEDED" || lower.contains("insufficient remaining requests") {
        return .quotaExceeded(response)
    }
    if status == 429 { return .rateLimit(response) }
    if status == 404 { return .notFound(response) }
    if status >= 500 { return .server(response) }
    if status >= 400 { return .badRequest(response) }
    return .api(response)
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
