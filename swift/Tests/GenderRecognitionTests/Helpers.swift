import Foundation
import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import GenderRecognition

/// One request as the client really sent it.
struct Recorded {
    let method: String
    let path: String
    /// Header names in lower case.
    let headers: [String: String]
    let body: Data

    var json: [String: String] {
        ((try? JSONSerialization.jsonObject(with: body)) as? [String: String]) ?? [:]
    }

    var form: [FormPart] { parseMultipart(body, contentType: headers["content-type"] ?? "") }
}

/// What the stand-in for the API answers.
struct Reply {
    var status = 200
    var headers: [String: String] = [:]
    var body = Data()
    var delay: TimeInterval = 0
    var failure: URLError?

    static func json(_ text: String, status: Int = 200, headers: [String: String] = [:]) -> Reply {
        var all = ["Content-Type": "application/json"]
        for (name, value) in headers { all[name] = value }
        return Reply(status: status, headers: all, body: Data(text.utf8))
    }

    static func text(_ text: String, status: Int = 200, headers: [String: String] = [:]) -> Reply {
        var all = ["Content-Type": "text/plain"]
        for (name, value) in headers { all[name] = value }
        return Reply(status: status, headers: all, body: Data(text.utf8))
    }
}

struct FormPart {
    let name: String
    let filename: String?
    let contentType: String?
    let data: Data

    var text: String { String(decoding: data, as: UTF8.self) }
}

/// A local stand-in for the API: no request leaves the process.
final class StubAPI: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    private static var handler: (Recorded, Int) -> Reply = { _, _ in .json("{\"success\":true}") }
    private static var recorded: [Recorded] = []

    static var requests: [Recorded] {
        lock.lock()
        defer { lock.unlock() }
        return recorded
    }

    static func reset(_ handler: @escaping (Recorded, Int) -> Reply) {
        lock.lock()
        self.handler = handler
        recorded = []
        lock.unlock()
    }

    private let stateLock = NSLock()
    private var stopped = false

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        var headers: [String: String] = [:]
        for (name, value) in request.allHTTPHeaderFields ?? [:] { headers[name.lowercased()] = value }
        var path = request.url?.path ?? ""
        if let query = request.url?.query { path += "?" + query }
        let record = Recorded(method: request.httpMethod ?? "", path: path, headers: headers, body: Self.body(of: request))

        Self.lock.lock()
        Self.recorded.append(record)
        let count = Self.recorded.count
        let handler = Self.handler
        Self.lock.unlock()

        let reply = handler(record, count)
        if reply.delay > 0 {
            DispatchQueue.global().asyncAfter(deadline: .now() + reply.delay) { self.finish(reply) }
        } else {
            finish(reply)
        }
    }

    override func stopLoading() {
        stateLock.lock()
        stopped = true
        stateLock.unlock()
    }

    private func finish(_ reply: Reply) {
        stateLock.lock()
        let stopped = self.stopped
        stateLock.unlock()
        if stopped { return }
        if let failure = reply.failure {
            client?.urlProtocol(self, didFailWithError: failure)
            return
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: reply.status, httpVersion: "HTTP/1.1", headerFields: reply.headers)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: reply.body)
        client?.urlProtocolDidFinishLoading(self)
    }

    // URLSession hands a URLProtocol the body as a stream.
    private static func body(of request: URLRequest) -> Data {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return Data() }
        stream.open()
        defer { stream.close() }
        var out = Data()
        var buffer = [UInt8](repeating: 0, count: 16 * 1024)
        while true {
            let read = stream.read(&buffer, maxLength: buffer.count)
            if read <= 0 { break }
            out.append(buffer, count: read)
        }
        return out
    }
}

let testKey = "test-key-123"

func makeClient(
    apiKey: String? = testKey,
    baseURL: String? = "https://api.test.invalid",
    timeout: TimeInterval = 300,
    maxRetries: Int = 2,
    headers: [String: String] = [:]
) throws -> GenderRecognitionClient {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [StubAPI.self]
    return try GenderRecognitionClient(
        apiKey: apiKey, baseURL: baseURL, timeout: timeout, maxRetries: maxRetries, headers: headers, configuration: configuration
    )
}

/// Runs `body` and returns the `GenderRecognitionError` it throws.
func failure(_ body: () async throws -> Void, file: StaticString = #filePath, line: UInt = #line) async -> GenderRecognitionError? {
    do {
        try await body()
        XCTFail("Expected an error.", file: file, line: line)
    } catch let error as GenderRecognitionError {
        return error
    } catch {
        XCTFail("Expected a GenderRecognitionError, got \(error).", file: file, line: line)
    }
    return nil
}

func parseMultipart(_ body: Data, contentType: String) -> [FormPart] {
    guard let range = contentType.range(of: "boundary=") else { return [] }
    let delimiter = Data("--\(contentType[range.upperBound...])".utf8)
    let headerEnd = Data("\r\n\r\n".utf8)
    var parts: [FormPart] = []
    var position = body.startIndex
    var sections: [Data] = []
    while let found = body.range(of: delimiter, in: position..<body.endIndex) {
        if found.lowerBound > position { sections.append(body.subdata(in: position..<found.lowerBound)) }
        position = found.upperBound
    }
    for section in sections {
        // A section is "\r\n" + headers + "\r\n\r\n" + data + "\r\n".
        guard let split = section.range(of: headerEnd) else { continue }
        let head = String(decoding: section.subdata(in: section.startIndex..<split.lowerBound), as: UTF8.self)
        let data = section.subdata(in: split.upperBound..<(section.endIndex - 2))
        func attribute(_ name: String) -> String? {
            guard let start = head.range(of: "\(name)=\"") else { return nil }
            let rest = head[start.upperBound...]
            return rest.firstIndex(of: "\"").map { String(rest[..<$0]) }
        }
        var type: String?
        for line in head.components(separatedBy: "\r\n") where line.lowercased().hasPrefix("content-type:") {
            type = String(line.dropFirst("content-type:".count)).trimmingCharacters(in: .whitespaces)
        }
        parts.append(FormPart(name: attribute(" name") ?? "", filename: attribute("filename"), contentType: type, data: data))
    }
    return parts
}

/// A valid 16 kHz mono WAV file with a few silent samples.
func wavBytes() -> Data {
    var bytes = Data()
    func u32(_ value: UInt32) { withUnsafeBytes(of: value.littleEndian) { bytes.append(contentsOf: $0) } }
    func u16(_ value: UInt16) { withUnsafeBytes(of: value.littleEndian) { bytes.append(contentsOf: $0) } }
    bytes.append(Data("RIFF".utf8)); u32(44)
    bytes.append(Data("WAVE".utf8))
    bytes.append(Data("fmt ".utf8)); u32(16); u16(1); u16(1); u32(16000); u32(32000); u16(2); u16(16)
    bytes.append(Data("data".utf8)); u32(8)
    bytes.append(Data(count: 8))
    return bytes
}

let pngBytes = Data([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0, 0, 0, 0x0d, 0x49, 0x48, 0x44, 0x52])
let jpegBytes = Data([0xff, 0xd8, 0xff, 0xe0, 0x00, 0x10, 0x4a, 0x46, 0x49, 0x46, 0x00, 0x01, 0x01, 0x00])

func temporaryFile(_ name: String, _ data: Data) throws -> URL {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("gvr-sdk-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let url = folder.appendingPathComponent(name)
    try data.write(to: url)
    return url
}
