import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// Statuses that can pass by themselves. The API refunds the quota of a failed
// request, so a retry normally costs nothing extra; it is charged twice only
// when the first attempt finished on the server after the connection broke.
private let retryStatuses: Set<Int> = [408, 429, 500, 502, 503, 504]

enum RequestBody {
    /// No body: the request is a GET.
    case empty
    case json(Data)
    case form(Data, contentType: String)
}

// Redirects are not followed: a redirected POST would be sent again as a GET without its body.
final class NoRedirects: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

func checkTimeout(_ value: TimeInterval) throws -> TimeInterval {
    guard value.isFinite, value > 0 else {
        throw GenderRecognitionError.invalidArgument(message: "timeout must be a number of seconds above 0.")
    }
    return value
}

func checkRetries(_ value: Int) throws -> Int {
    guard value >= 0 else {
        throw GenderRecognitionError.invalidArgument(message: "maxRetries must be a whole number of 0 or more.")
    }
    return value
}

struct Core: Sendable {
    let apiKey: String
    let baseURL: String
    let timeout: TimeInterval
    let maxRetries: Int
    let headers: [String: String]
    let session: URLSession

    /// Sends one API request, retrying where that can help. Returns the body of a successful response.
    func send(path: String, body: RequestBody, options: RequestOptions, acceptText: Bool = false) async throws -> (data: Data, status: Int, headers: [String: String]) {
        let timeout = try options.timeout.map(checkTimeout) ?? self.timeout
        let maxRetries = try options.maxRetries.map(checkRetries) ?? self.maxRetries
        guard let url = URL(string: baseURL + path) else {
            throw GenderRecognitionError.invalidArgument(message: "baseURL must be an http or https URL.")
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        // The idle timer of URLSession (60 seconds by default) must not end an attempt early.
        request.timeoutInterval = timeout
        // Extra headers may replace Accept and User-Agent, but never the key or the content type.
        request.setValue(acceptText ? "text/csv, application/json" : "application/json", forHTTPHeaderField: "Accept")
        request.setValue("genderrecognition-swift/\(genderRecognitionSDKVersion)", forHTTPHeaderField: "User-Agent")
        for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
        request.setValue(apiKey, forHTTPHeaderField: "apiKey")
        switch body {
        case .empty:
            request.httpMethod = "GET"
        case .json(let data):
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = data
        case .form(let data, let contentType):
            request.setValue(contentType, forHTTPHeaderField: "Content-Type")
            request.httpBody = data
        }

        var attempt = 0
        while true {
            try Task.checkCancellation()
            let data: Data
            let response: HTTPURLResponse
            switch await perform(request, timeout: timeout) {
            case .success(let value):
                (data, response) = value
            case .timedOut:
                if Task.isCancelled { throw CancellationError() }
                throw GenderRecognitionError.timeout(message: "No response within \(String(format: "%g", timeout)) s.")
            case .failed(let error):
                if Task.isCancelled { throw CancellationError() }
                if (error as? URLError)?.code == .timedOut {
                    throw GenderRecognitionError.timeout(message: "No response within \(String(format: "%g", timeout)) s.")
                }
                if attempt < maxRetries {
                    try await pause(backoff(attempt))
                    attempt += 1
                    continue
                }
                throw GenderRecognitionError.connection(
                    message: "Could not reach \(baseURL): \(error.localizedDescription)", underlying: error
                )
            }

            let status = response.statusCode
            let responseHeaders = lowerCaseHeaders(response)
            if (200..<300).contains(status) { return (data, status, responseHeaders) }
            let text = String(decoding: data, as: UTF8.self)
            if (300..<400).contains(status) {
                let location = responseHeaders["location"] ?? "another address"
                throw GenderRecognitionError.api(APIErrorResponse(
                    status: status, message: "The API redirected to \(location). Check baseURL.",
                    body: .string(text), headers: responseHeaders
                ))
            }
            if attempt < maxRetries, retryStatuses.contains(status) {
                try await pause(retryDelay(responseHeaders, attempt: attempt))
                attempt += 1
                continue
            }
            throw errorFromResponse(status: status, body: parseLoose(data, text: text), headers: responseHeaders)
        }
    }

    private enum Outcome {
        case success((Data, HTTPURLResponse))
        case timedOut
        case failed(any Error)
    }

    // One attempt. Ends when the response is complete, when `timeout` seconds have passed,
    // or when the calling task is cancelled.
    private func perform(_ request: URLRequest, timeout: TimeInterval) async -> Outcome {
        let state = AttemptState()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Outcome, Never>) in
                let task = session.dataTask(with: request) { data, response, error in
                    let timedOut = state.finish()
                    if timedOut {
                        continuation.resume(returning: .timedOut)
                    } else if let error {
                        continuation.resume(returning: .failed(error))
                    } else if let http = response as? HTTPURLResponse {
                        continuation.resume(returning: .success((data ?? Data(), http)))
                    } else {
                        continuation.resume(returning: .failed(URLError(.badServerResponse)))
                    }
                }
                state.start(task, timeout: timeout)
                task.resume()
            }
        } onCancel: {
            state.cancel()
        }
    }
}

private final class AttemptState: @unchecked Sendable {
    private let lock = NSLock()
    private var task: URLSessionTask?
    private var timer: DispatchWorkItem?
    private var cancelled = false
    private var finished = false
    private var timedOut = false

    func start(_ task: URLSessionTask, timeout: TimeInterval) {
        let timer = DispatchWorkItem { [weak self] in self?.expire() }
        lock.lock()
        self.task = task
        self.timer = timer
        let cancelled = self.cancelled
        lock.unlock()
        if cancelled { task.cancel() }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: timer)
    }

    private func expire() {
        lock.lock()
        let task = finished ? nil : self.task
        if task != nil { timedOut = true }
        lock.unlock()
        task?.cancel()
    }

    func cancel() {
        lock.lock()
        cancelled = true
        let task = self.task
        lock.unlock()
        task?.cancel()
    }

    /// Returns whether the attempt ended because of the timeout.
    func finish() -> Bool {
        lock.lock()
        finished = true
        let timer = self.timer
        let timedOut = self.timedOut
        self.timer = nil
        self.task = nil
        lock.unlock()
        timer?.cancel()
        return timedOut
    }
}

private func lowerCaseHeaders(_ response: HTTPURLResponse) -> [String: String] {
    var out: [String: String] = [:]
    for (name, value) in response.allHeaderFields {
        out[String(describing: name).lowercased()] = String(describing: value)
    }
    return out
}

func parseLoose(_ data: Data, text: String) -> JSONValue {
    (try? JSONDecoder().decode(JSONValue.self, from: data)) ?? .string(text)
}

private func backoff(_ attempt: Int) -> TimeInterval {
    min(8.0, 0.5 * pow(2.0, Double(attempt))) * Double.random(in: 0.75...1.25)
}

func retryDelay(_ headers: [String: String], attempt: Int, now: Date = Date()) -> TimeInterval {
    if let value = headers["retry-after"]?.trimmed, !value.isEmpty {
        var seconds: TimeInterval?
        if let number = Double(value), number.isFinite {
            seconds = number
        } else {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = TimeZone(identifier: "GMT")
            formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
            if let date = formatter.date(from: value) { seconds = date.timeIntervalSince(now) }
        }
        if let seconds, seconds >= 0 { return min(seconds, 60) }
    }
    return backoff(attempt)
}

private func pause(_ seconds: TimeInterval) async throws {
    try await Task.sleep(nanoseconds: UInt64(max(0, seconds) * 1_000_000_000))
}
