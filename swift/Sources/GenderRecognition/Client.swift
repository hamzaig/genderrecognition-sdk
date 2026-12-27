import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Client for the GenderRecognition.com API.
///
/// ```swift
/// let gvr = try GenderRecognitionClient() // reads GENDERRECOGNITION_API_KEY
/// let result = try await gvr.genderByName(firstName: "Alex", lastName: "Morgan")
/// ```
///
/// Results are model estimates, not facts about a person. Every call uses your key's credits:
/// 1 for a name call and 5 for a voice or image call, unless the method says otherwise.
///
/// Keep the API key on your own server. Don't ship it inside an app.
public final class GenderRecognitionClient: Sendable {
    public static let defaultBaseURL = "https://api.genderrecognition.com"
    /// Environment variable read when no `apiKey` is given.
    public static let apiKeyEnvironmentVariable = "GENDERRECOGNITION_API_KEY"

    private let core: Core

    /// - Parameters:
    ///   - apiKey: Your API key. Defaults to the `GENDERRECOGNITION_API_KEY` environment variable.
    ///   - baseURL: Defaults to `https://api.genderrecognition.com`.
    ///   - timeout: Seconds to wait for each attempt. Default 300 (5 minutes).
    ///   - maxRetries: Retries after a connection error or HTTP 408, 429, 500, 502, 503, 504. Default 2.
    ///     `processCsv` does not retry unless asked per call.
    ///   - headers: Extra headers sent with every request.
    ///   - configuration: The `URLSessionConfiguration` for the client's own session, for example for a proxy.
    public init(
        apiKey: String? = nil,
        baseURL: String? = nil,
        timeout: TimeInterval = 300,
        maxRetries: Int = 2,
        headers: [String: String] = [:],
        configuration: URLSessionConfiguration = .ephemeral
    ) throws {
        let name = Self.apiKeyEnvironmentVariable
        let key = (apiKey ?? ProcessInfo.processInfo.environment[name] ?? "").trimmed
        if key.isEmpty {
            throw GenderRecognitionError.missingAPIKey(
                message: "Missing API key. Pass apiKey or set the \(name) environment variable. "
                    + "Get a free key at https://www.genderrecognition.com/key"
            )
        }
        var base = (baseURL ?? "").trimmed
        if base.isEmpty { base = Self.defaultBaseURL }
        while base.hasSuffix("/") { base.removeLast() }
        guard base.range(of: "^https?://[^/\\s]+", options: [.regularExpression, .caseInsensitive]) != nil,
              URL(string: base) != nil else {
            throw GenderRecognitionError.invalidArgument(message: "baseURL must be an http or https URL.")
        }
        core = Core(
            apiKey: key,
            baseURL: base,
            timeout: try checkTimeout(timeout),
            maxRetries: try checkRetries(maxRetries),
            headers: headers,
            session: URLSession(configuration: configuration, delegate: NoRedirects(), delegateQueue: nil)
        )
    }

    deinit {
        core.session.finishTasksAndInvalidate()
    }

    // MARK: Account

    /// Checks your API key and returns the credits left. Uses no credits.
    public func account(options: RequestOptions = .init()) async throws -> AccountResult {
        try decode(try await core.send(path: "/v1/account", body: .empty, options: options))
    }

    // MARK: Names

    /// Gender most often associated with a name. `lastName` is optional here (the other name
    /// calls need it). A name cannot tell a person's gender identity. 1 credit.
    public func genderByName(firstName: String, lastName: String? = nil, options: RequestOptions = .init()) async throws -> GenderByNameResult {
        try await json("/v1/voice-gender-recognition/api/name", try nameBody(firstName, lastName, needsLastName: false), options)
    }

    /// Typical age associated with a first and last name: a rough statistical estimate, not a person's age. 1 credit.
    public func ageByName(firstName: String, lastName: String, options: RequestOptions = .init()) async throws -> AgeByNameResult {
        try await json("/v1/voice-gender-recognition/api/age", try nameBody(firstName, lastName), options)
    }

    /// Ethnic-origin association of a name. Statistical only: never use it to classify or treat a person. 1 credit.
    public func ethnicityByName(firstName: String, lastName: String, options: RequestOptions = .init()) async throws -> EthnicityByNameResult {
        try await json("/v1/voice-gender-recognition/api/ethnicity", try nameBody(firstName, lastName), options)
    }

    /// Language most associated with a first and last name. 1 credit.
    public func languageByName(firstName: String, lastName: String, options: RequestOptions = .init()) async throws -> LanguageByNameResult {
        try await json("/v1/voice-gender-recognition/api/language", try nameBody(firstName, lastName), options)
    }

    // MARK: Voice

    /// Voice gender (female or male; v2 and v3 answer unknown when there is no clear speech)
    /// from a recording. `model`: `.v1` (default), `.v2` whole-clip analysis, or `.v3`
    /// speaker-aware analysis for calls. 5 credits; `.v3` uses 10.
    public func genderByVoice(_ file: FileInput, model: VoiceModel = .v1, options: RequestOptions = .init()) async throws -> GenderByVoiceResult {
        let path = model == .v1 ? "/v1/voice-gender-recognition/api" : "/v1/voice-gender-recognition/api/\(model.rawValue)"
        return try await single(path, file, .audio, options)
    }

    /// Voice gender (v1 model) from a public http(s) audio URL. The API downloads the file
    /// itself: up to 10 MB, 3 redirects and 20 seconds. The result has `gender` but no
    /// `confidence`. 5 credits.
    public func genderByVoiceUrl(_ url: String, options: RequestOptions = .init()) async throws -> GenderByVoiceResult {
        let href = url.trimmed
        guard href.range(of: "^https?://\\S+$", options: [.regularExpression, .caseInsensitive]) != nil else {
            throw GenderRecognitionError.invalidArgument(message: "url must be an http or https URL.")
        }
        return try await json("/v1/voice-gender-recognition/api/url", ["url": href], options)
    }

    /// Voice gender (v1 model) from a public http(s) audio URL. See `genderByVoiceUrl(_:options:)`.
    public func genderByVoiceUrl(_ url: URL, options: RequestOptions = .init()) async throws -> GenderByVoiceResult {
        try await genderByVoiceUrl(url.absoluteString, options: options)
    }

    /// Speaker's age in years from a recording, with female, male and child profile probabilities.
    /// Not an age verification. 5 credits.
    public func voiceAge(_ file: FileInput, options: RequestOptions = .init()) async throws -> VoiceAgeResult {
        try await single("/v1/voice-age/api", file, .audio, options)
    }

    /// Whether a recording is likely real or AI-generated or cloned, with probabilities.
    /// A signal, not proof. 5 credits.
    public func deepfakeVoiceDetection(_ file: FileInput, options: RequestOptions = .init()) async throws -> DeepfakeVoiceResult {
        try await single("/v1/deep-voice-fake/api", file, .audio, options)
    }

    /// Emotion expressed in a speech recording, with a score per emotion. 5 credits.
    public func speechEmotion(_ file: FileInput, options: RequestOptions = .init()) async throws -> SpeechEmotionResult {
        try await single("/v1/speech-emotion/api", file, .audio, options)
    }

    /// Technical quality of a recording: speech, noise, loudness, clipping and an overall score. 5 credits.
    public func audioQuality(_ file: FileInput, options: RequestOptions = .init()) async throws -> AudioQualityResult {
        try await single("/v1/audio/quality/api", file, .audio, options)
    }

    /// Whether two recordings are the same speaker, with a similarity score. 5 credits.
    public func speakerVerification(reference: FileInput, candidate: FileInput, options: RequestOptions = .init()) async throws -> SpeakerVerificationResult {
        let data = try await upload(
            "/v1/speaker-verification/api",
            [("reference", reference, .audio), ("candidate", candidate, .audio)],
            options
        )
        return try decode(data)
    }

    // MARK: Images

    /// Male or female label with a score for each face or body in a photo (JPEG, PNG, WebP, BMP, GIF). 5 credits.
    public func genderByImage(_ file: FileInput, options: RequestOptions = .init()) async throws -> GenderByImageResult {
        try await single("/v1/image-gender/api", file, .image, options)
    }

    /// Apparent age in years of each face or person in a photo. Not an age verification. 5 credits.
    public func ageByImage(_ file: FileInput, options: RequestOptions = .init()) async throws -> AgeByImageResult {
        try await single("/v1/image-gender/api/age", file, .image, options)
    }

    // MARK: CSV

    /// Checks a CSV of names (columns firstName/first_name and lastName/last_name) and returns
    /// its row count and headers. Uses no credits. Throws `.quotaExceeded` when the key has
    /// fewer credits left than the file has rows.
    public func validateCsv(_ file: FileInput, options: RequestOptions = .init()) async throws -> CsvValidationResult {
        try await single("/v1/voice-gender-recognition/api/csv/validate", file, .csv, options)
    }

    /// Gender, age, ethnicity and language for every row of a CSV of names. Uses 1 credit per
    /// row; a file with more rows than the key has credits left is refused.
    ///
    /// Rows are processed one after another, so a large file takes a while: keep files small
    /// enough to finish within `timeout`. A retry would start the whole file again from the
    /// first row, so this method does not retry unless you pass `maxRetries`.
    public func processCsv(_ file: FileInput, options: RequestOptions = .init()) async throws -> CsvProcessResult {
        try decode(try await processCsvData(file, options, asText: false))
    }

    /// The same as `processCsv(_:options:)`, with the result as CSV text.
    public func processCsvText(_ file: FileInput, options: RequestOptions = .init()) async throws -> String {
        String(decoding: try await processCsvData(file, options, asText: true).data, as: UTF8.self)
    }

    // MARK: Helpers

    private typealias Answer = (data: Data, status: Int, headers: [String: String])

    private func processCsvData(_ file: FileInput, _ options: RequestOptions, asText: Bool) async throws -> Answer {
        let request = RequestOptions(timeout: options.timeout, maxRetries: options.maxRetries ?? 0)
        return try await upload(
            "/v1/voice-gender-recognition/api/csv", [("file", file, .csv)], request,
            fields: asText ? [("responseFormat", "csv")] : [], acceptText: asText
        )
    }

    private func json<T: Decodable>(_ path: String, _ body: [String: String], _ options: RequestOptions) async throws -> T {
        let data = try JSONSerialization.data(withJSONObject: body)
        return try decode(try await core.send(path: path, body: .json(data), options: options))
    }

    private func single<T: Decodable>(_ path: String, _ file: FileInput, _ kind: UploadKind, _ options: RequestOptions) async throws -> T {
        try decode(try await upload(path, [("file", file, kind)], options))
    }

    private func upload(
        _ path: String,
        _ parts: [(field: String, input: FileInput, kind: UploadKind)],
        _ options: RequestOptions,
        fields: [(String, String)] = [],
        acceptText: Bool = false
    ) async throws -> Answer {
        let uploads = try parts.map { try toUpload($0.input, kind: $0.kind, field: $0.field) }
        let form = encodeMultipart(uploads, fields: fields)
        return try await core.send(path: path, body: .form(form.body, contentType: form.contentType), options: options, acceptText: acceptText)
    }

    private func decode<T: Decodable>(_ answer: Answer) throws -> T {
        let text = String(decoding: answer.data, as: UTF8.self)
        let data = text.trimmed.isEmpty ? Data("{}".utf8) : answer.data
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            let body = parseLoose(data, text: text)
            let isJSON = (try? JSONDecoder().decode(JSONValue.self, from: data)) != nil
            throw GenderRecognitionError.api(APIErrorResponse(
                status: answer.status,
                message: isJSON
                    ? "The API returned a response this version of the SDK could not read: \(error)"
                    : "The API returned a response that is not JSON.",
                body: body, headers: answer.headers
            ))
        }
    }
}

private func nameBody(_ firstName: String, _ lastName: String?, needsLastName: Bool = true) throws -> [String: String] {
    let first = firstName.trimmed
    let last = (lastName ?? "").trimmed
    if first.isEmpty { throw GenderRecognitionError.invalidArgument(message: "firstName is required.") }
    if !last.isEmpty { return ["firstName": first, "lastName": last] }
    if needsLastName {
        throw GenderRecognitionError.invalidArgument(message: "lastName is required: this call needs both names.")
    }
    return ["firstName": first]
}
