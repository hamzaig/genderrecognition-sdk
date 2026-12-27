import Foundation
import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import GenderRecognition

private let nameOK = #"{"success":true,"name":"Alex Valen","gender":"Unisex","confidence":85,"remainingRequests":2999,"somethingNew":{"a":1}}"#
private let quota = """
{"error":{"code":"RATE_LIMIT_EXCEEDED","message":"You have exceeded your free tier limit of 300 requests.",\
"detailedMessage":"Insufficient remaining requests. Required: 1, Available: 0",\
"details":{"limit":300,"used":300,"reset_date":"2026-07-01T00:00:00.000Z"},\
"suggested_action":"Please upgrade to a premium plan to continue using the API."}}
"""
private let busy = #"{"error":"busy"}"#

final class ClientTests: XCTestCase {
    // MARK: Client options

    func testTheClientNeedsAnAPIKeyFromTheArgumentOrTheEnvironment() throws {
        let name = GenderRecognitionClient.apiKeyEnvironmentVariable
        XCTAssertEqual(name, "GENDERRECOGNITION_API_KEY")
        let saved = ProcessInfo.processInfo.environment[name]
        unsetenv(name)
        defer {
            if let saved { setenv(name, saved, 1) } else { unsetenv(name) }
        }
        XCTAssertThrowsError(try makeClient(apiKey: nil)) { error in
            guard case GenderRecognitionError.missingAPIKey(let message) = error else { return XCTFail("\(error)") }
            XCTAssertTrue(message.contains("GENDERRECOGNITION_API_KEY"))
        }
        XCTAssertThrowsError(try makeClient(apiKey: "   ")) { error in
            guard case GenderRecognitionError.missingAPIKey = error else { return XCTFail("\(error)") }
        }
        setenv(name, "from-env", 1)
        XCTAssertNoThrow(try makeClient(apiKey: nil))
    }

    func testTheKeyFromTheEnvironmentIsSent() async throws {
        let name = GenderRecognitionClient.apiKeyEnvironmentVariable
        let saved = ProcessInfo.processInfo.environment[name]
        setenv(name, "from-env", 1)
        defer {
            if let saved { setenv(name, saved, 1) } else { unsetenv(name) }
        }
        StubAPI.reset { _, _ in .json(nameOK) }
        _ = try await makeClient(apiKey: nil).genderByName(firstName: "Alex")
        XCTAssertEqual(StubAPI.requests[0].headers["apikey"], "from-env")
    }

    func testBadClientOptionsAreRefused() throws {
        func refused(_ make: @autoclosure () throws -> GenderRecognitionClient, line: UInt = #line) {
            XCTAssertThrowsError(try make(), line: line) { error in
                guard case GenderRecognitionError.invalidArgument = error else { return XCTFail("\(error)", line: line) }
            }
        }
        refused(try makeClient(timeout: 0))
        refused(try makeClient(timeout: -1))
        refused(try makeClient(timeout: .infinity))
        refused(try makeClient(timeout: .nan))
        refused(try makeClient(maxRetries: -1))
        refused(try makeClient(baseURL: "ftp://example.com"))
        refused(try makeClient(baseURL: "example.com"))
        XCTAssertNoThrow(try makeClient(baseURL: ""))
        XCTAssertNoThrow(try makeClient(baseURL: nil))
    }

    func testTheDefaultBaseURLAndTrailingSlashes() async throws {
        XCTAssertEqual(GenderRecognitionClient.defaultBaseURL, "https://api.genderrecognition.com")
        StubAPI.reset { _, _ in .json(nameOK) }
        _ = try await makeClient(baseURL: "  https://api.test.invalid/prefix///  ").genderByName(firstName: "Alex")
        XCTAssertEqual(StubAPI.requests[0].path, "/prefix/v1/voice-gender-recognition/api/name")
    }

    // MARK: Account

    func testAccountSendsAGetWithoutABodyAndReadsTheResult() async throws {
        StubAPI.reset { _, _ in .json(#"{"success":true,"remainingRequests":135}"#) }
        let result = try await makeClient().account()
        XCTAssertEqual(result.success, true)
        XCTAssertEqual(result.remainingRequests, 135)

        XCTAssertEqual(StubAPI.requests.count, 1)
        let request = StubAPI.requests[0]
        XCTAssertEqual(request.method, "GET")
        XCTAssertEqual(request.path, "/v1/account")
        XCTAssertEqual(request.headers["apikey"], testKey)
        XCTAssertEqual(request.headers["accept"], "application/json")
        XCTAssertEqual(request.headers["user-agent"], "genderrecognition-swift/\(genderRecognitionSDKVersion)")
        XCTAssertNil(request.headers["content-type"])
        XCTAssertTrue(request.body.isEmpty)
    }

    func testAccountWithABadKeyIsAnAuthenticationError() async throws {
        StubAPI.reset { _, _ in .json(#"{"error":"Invalid API key","code":"INVALID_API_KEY"}"#, status: 401) }
        let client = try makeClient()
        let error = await failure { _ = try await client.account() }
        guard case .authentication(let response) = error else { return XCTFail("\(String(describing: error))") }
        XCTAssertEqual(response.status, 401)
        XCTAssertEqual(response.message, "Invalid API key")
        XCTAssertEqual(response.code, "INVALID_API_KEY")
        XCTAssertEqual(StubAPI.requests.count, 1)
    }

    // MARK: Names

    func testGenderByNameSendsTheRequestAndReadsTheResult() async throws {
        StubAPI.reset { _, _ in .json(nameOK) }
        let result = try await makeClient().genderByName(firstName: " Alex ", lastName: " Valen ")
        XCTAssertEqual(result.success, true)
        XCTAssertEqual(result.name, "Alex Valen")
        XCTAssertEqual(result.gender, "Unisex")
        XCTAssertEqual(result.confidence, 85)
        XCTAssertEqual(result.remainingRequests, 2999)

        XCTAssertEqual(StubAPI.requests.count, 1)
        let request = StubAPI.requests[0]
        XCTAssertEqual(request.method, "POST")
        XCTAssertEqual(request.path, "/v1/voice-gender-recognition/api/name")
        XCTAssertEqual(request.headers["apikey"], testKey)
        XCTAssertEqual(request.headers["content-type"], "application/json")
        XCTAssertEqual(request.headers["accept"], "application/json")
        XCTAssertEqual(request.headers["user-agent"], "genderrecognition-swift/\(genderRecognitionSDKVersion)")
        XCTAssertEqual(request.json, ["firstName": "Alex", "lastName": "Valen"])
    }

    func testGenderByNameWorksWithAFirstNameAlone() async throws {
        StubAPI.reset { _, _ in .json(nameOK) }
        _ = try await makeClient().genderByName(firstName: "Maria")
        _ = try await makeClient().genderByName(firstName: "Maria", lastName: "  ")
        XCTAssertEqual(StubAPI.requests.map(\.json), [["firstName": "Maria"], ["firstName": "Maria"]])
    }

    func testTheOtherNameCalls() async throws {
        StubAPI.reset { record, _ in
            switch record.path {
            case "/v1/voice-gender-recognition/api/age": return .json(#"{"success":true,"name":"Alex Valen","age":34,"confidence":61.5}"#)
            case "/v1/voice-gender-recognition/api/ethnicity": return .json(#"{"success":true,"name":"Alex Valen","ethnicity":null,"confidence":0}"#)
            case "/v1/voice-gender-recognition/api/language": return .json(#"{"success":true,"name":"Alex Valen","language":"English","confidence":90}"#)
            default: return .json("{}", status: 404)
            }
        }
        let client = try makeClient()
        let age = try await client.ageByName(firstName: "Alex", lastName: "Valen")
        XCTAssertEqual(age.age, 34)
        XCTAssertEqual(age.confidence, 61.5)
        let ethnicity = try await client.ethnicityByName(firstName: "Alex", lastName: "Valen")
        XCTAssertNil(ethnicity.ethnicity)
        XCTAssertEqual(ethnicity.confidence, 0)
        let language = try await client.languageByName(firstName: "Alex", lastName: "Valen")
        XCTAssertEqual(language.language, "English")
        XCTAssertEqual(StubAPI.requests.map(\.path), [
            "/v1/voice-gender-recognition/api/age",
            "/v1/voice-gender-recognition/api/ethnicity",
            "/v1/voice-gender-recognition/api/language",
        ])
        for request in StubAPI.requests {
            XCTAssertEqual(request.method, "POST")
            XCTAssertEqual(request.json, ["firstName": "Alex", "lastName": "Valen"])
        }
    }

    func testMissingNamesAreRefusedBeforeAnyRequest() async throws {
        StubAPI.reset { _, _ in .json(nameOK) }
        let client = try makeClient()
        let noFirst = await failure { _ = try await client.genderByName(firstName: "  ") }
        let noLastAge = await failure { _ = try await client.ageByName(firstName: "Alex", lastName: "") }
        let noLastEthnicity = await failure { _ = try await client.ethnicityByName(firstName: "Alex", lastName: " ") }
        let noLastLanguage = await failure { _ = try await client.languageByName(firstName: "Alex", lastName: "") }
        for error in [noFirst, noLastAge, noLastEthnicity, noLastLanguage] {
            guard case .invalidArgument = error else { return XCTFail("\(String(describing: error))") }
        }
        XCTAssertEqual(noFirst?.message, "firstName is required.")
        XCTAssertEqual(StubAPI.requests.count, 0)
    }

    // MARK: Voice

    func testGenderByVoiceUsesThePathOfEachModel() async throws {
        StubAPI.reset { _, _ in .json(#"{"success":true,"gender":"female","confidence":97.2,"remainingRequests":10}"#) }
        let client = try makeClient()
        let file = FileInput.data(wavBytes(), filename: "call.wav")
        let result = try await client.genderByVoice(file)
        XCTAssertEqual(result.gender, "female")
        XCTAssertEqual(result.confidence, 97.2)
        _ = try await client.genderByVoice(file, model: .v1)
        _ = try await client.genderByVoice(file, model: .v2)
        _ = try await client.genderByVoice(file, model: .v3)
        XCTAssertEqual(StubAPI.requests.map(\.path), [
            "/v1/voice-gender-recognition/api",
            "/v1/voice-gender-recognition/api",
            "/v1/voice-gender-recognition/api/v2",
            "/v1/voice-gender-recognition/api/v3",
        ])

        let request = StubAPI.requests[0]
        XCTAssertEqual(request.method, "POST")
        XCTAssertEqual(request.headers["apikey"], testKey)
        XCTAssertEqual(request.headers["accept"], "application/json")
        XCTAssertTrue(request.headers["content-type"]?.hasPrefix("multipart/form-data; boundary=") ?? false)
        let form = request.form
        XCTAssertEqual(form.count, 1)
        XCTAssertEqual(form[0].name, "file")
        XCTAssertEqual(form[0].filename, "call.wav")
        XCTAssertEqual(form[0].contentType, "audio/wav")
        XCTAssertEqual(form[0].data, wavBytes())
    }

    func testGenderByVoiceUrl() async throws {
        StubAPI.reset { _, _ in .json(#"{"success":true,"gender":"male","info":"slow"}"#) }
        let client = try makeClient()
        let result = try await client.genderByVoiceUrl(" https://example.com/a.wav ")
        XCTAssertEqual(result.gender, "male")
        XCTAssertNil(result.confidence)
        XCTAssertEqual(result.info, "slow")
        _ = try await client.genderByVoiceUrl(URL(string: "http://example.com/b.mp3")!)
        XCTAssertEqual(StubAPI.requests.map(\.path), Array(repeating: "/v1/voice-gender-recognition/api/url", count: 2))
        XCTAssertEqual(StubAPI.requests[0].json, ["url": "https://example.com/a.wav"])
        XCTAssertEqual(StubAPI.requests[0].headers["content-type"], "application/json")
        XCTAssertEqual(StubAPI.requests[1].json, ["url": "http://example.com/b.mp3"])

        for bad in ["", "ftp://example.com/a.wav", "example.com/a.wav", "https://exa mple.com/a.wav"] {
            let error = await failure { _ = try await client.genderByVoiceUrl(bad) }
            guard case .invalidArgument = error else { return XCTFail("\(String(describing: error))") }
        }
        XCTAssertEqual(StubAPI.requests.count, 2)
    }

    func testTheOtherVoiceCalls() async throws {
        StubAPI.reset { record, _ in
            switch record.path {
            case "/v1/voice-age/api":
                return .json(#"{"success":true,"estimated_age_years":41.3,"confidence":70,"probabilities":{"male":80,"female":15,"child":5}}"#)
            case "/v1/deep-voice-fake/api":
                return .json(#"{"success":true,"prediction":"fake","confidence":91,"probabilities":{"real":9,"fake":91}}"#)
            case "/v1/speech-emotion/api":
                return .json(#"{"success":true,"predicted_emotion":"happy","confidence":66,"expressions":{"happy":66,"sad":4}}"#)
            case "/v1/audio/quality/api":
                return .json("""
                {"success":true,"quality_score":null,"quality_label":null,"mos_score":3.4,\
                "speech":{"detected":false,"duration":0,"ratio":null},"noise":{"level":"low","snr_db":31.5},\
                "volume":{"too_quiet":true,"rms_dbfs":-41.2},"clipping":{"detected":false,"ratio":0},\
                "audio":{"duration":2.5,"sample_rate":16000,"channels":1}}
                """)
            default:
                return .json("{}", status: 404)
            }
        }
        let client = try makeClient()
        let file = FileInput.data(wavBytes(), filename: "call.wav")

        let age = try await client.voiceAge(file)
        XCTAssertEqual(age.estimatedAgeYears, 41.3)
        XCTAssertEqual(age.probabilities?["child"], 5)

        let fake = try await client.deepfakeVoiceDetection(file)
        XCTAssertEqual(fake.prediction, "fake")
        XCTAssertEqual(fake.probabilities?["fake"], 91)

        let emotion = try await client.speechEmotion(file)
        XCTAssertEqual(emotion.predictedEmotion, "happy")
        XCTAssertEqual(emotion.expressions?["sad"], 4)

        let quality = try await client.audioQuality(file)
        XCTAssertNil(quality.qualityScore)
        XCTAssertNil(quality.qualityLabel)
        XCTAssertEqual(quality.mosScore, 3.4)
        XCTAssertEqual(quality.speech?.detected, false)
        XCTAssertNil(quality.speech?.ratio)
        XCTAssertEqual(quality.noise?.level, "low")
        XCTAssertEqual(quality.noise?.snrDb, 31.5)
        XCTAssertEqual(quality.volume?.tooQuiet, true)
        XCTAssertEqual(quality.volume?.rmsDbfs, -41.2)
        XCTAssertEqual(quality.audio?.sampleRate, 16000)

        XCTAssertEqual(StubAPI.requests.map(\.path), ["/v1/voice-age/api", "/v1/deep-voice-fake/api", "/v1/speech-emotion/api", "/v1/audio/quality/api"])
        for request in StubAPI.requests {
            XCTAssertEqual(request.method, "POST")
            XCTAssertEqual(request.form.map(\.name), ["file"])
            XCTAssertEqual(request.form[0].filename, "call.wav")
            XCTAssertEqual(request.form[0].contentType, "audio/wav")
        }
    }

    func testSpeakerVerificationSendsTwoFiles() async throws {
        StubAPI.reset { _, _ in
            .json("""
            {"success":true,"same_speaker":true,"similarity":88.1,"threshold":70,\
            "reference_audio":{"duration":3.1,"sample_rate":16000},"candidate_audio":{"duration":2,"sample_rate":8000}}
            """)
        }
        let mp3 = Data([0x49, 0x44, 0x33, 0x04, 0, 0, 0, 0])
        let result = try await makeClient().speakerVerification(
            reference: .data(wavBytes(), filename: "enrolled.wav"), candidate: .data(mp3)
        )
        XCTAssertEqual(result.sameSpeaker, true)
        XCTAssertEqual(result.similarity, 88.1)
        XCTAssertEqual(result.threshold, 70)
        XCTAssertEqual(result.referenceAudio?.duration, 3.1)
        XCTAssertEqual(result.candidateAudio?.sampleRate, 8000)

        let request = StubAPI.requests[0]
        XCTAssertEqual(request.path, "/v1/speaker-verification/api")
        let form = request.form
        XCTAssertEqual(form.map(\.name), ["reference", "candidate"])
        XCTAssertEqual(form.map(\.filename), ["enrolled.wav", "audio.mp3"])
        XCTAssertEqual(form.map(\.contentType), ["audio/wav", "audio/mpeg"])
        XCTAssertEqual(form[1].data, mp3)
    }

    // MARK: Images

    func testTheImageCalls() async throws {
        StubAPI.reset { record, _ in
            record.path.hasSuffix("/age")
                ? .json(#"{"success":true,"detections":[{"age":29.5,"probability":93,"box":[1,2,3,4]}]}"#)
                : .json(#"{"success":true,"detections":[{"category":"face","gender":"female","probability":98.5}]}"#)
        }
        let client = try makeClient()
        let gender = try await client.genderByImage(.data(pngBytes))
        XCTAssertEqual(gender.detections?.count, 1)
        XCTAssertEqual(gender.detections?[0].category, "face")
        XCTAssertEqual(gender.detections?[0].gender, "female")
        XCTAssertEqual(gender.detections?[0].probability, 98.5)
        let age = try await client.ageByImage(.data(jpegBytes, filename: "team"))
        XCTAssertEqual(age.detections?[0].age, 29.5)

        XCTAssertEqual(StubAPI.requests.map(\.path), ["/v1/image-gender/api", "/v1/image-gender/api/age"])
        XCTAssertEqual(StubAPI.requests[0].form.map(\.name), ["file"])
        XCTAssertEqual(StubAPI.requests[0].form[0].filename, "image.png")
        XCTAssertEqual(StubAPI.requests[0].form[0].contentType, "image/png")
        XCTAssertEqual(StubAPI.requests[1].form[0].filename, "team.jpg")
        XCTAssertEqual(StubAPI.requests[1].form[0].contentType, "image/jpeg")
    }

    // MARK: Files

    func testALocalFileIsReadAndKeepsItsName() async throws {
        StubAPI.reset { _, _ in .json(#"{"success":true}"#) }
        let client = try makeClient()
        let url = try temporaryFile("interview.mp3", Data([0xff, 0xfb, 0x90, 0x00, 1, 2, 3]))
        _ = try await client.voiceAge(.file(url))
        _ = try await client.voiceAge(.file(url, filename: "renamed.flac"))
        _ = try await client.voiceAge(.file(url, contentType: "audio/x-custom"))
        let parts = StubAPI.requests.map { $0.form[0] }
        XCTAssertEqual(parts.map(\.filename), ["interview.mp3", "renamed.flac", "interview.mp3"])
        XCTAssertEqual(parts.map(\.contentType), ["audio/mpeg", "audio/flac", "audio/x-custom"])
        XCTAssertEqual(parts[0].data, Data([0xff, 0xfb, 0x90, 0x00, 1, 2, 3]))
    }

    func testFileNamesGetAnExtensionTheAPIAccepts() async throws {
        StubAPI.reset { _, _ in .json(#"{"success":true}"#) }
        let client = try makeClient()
        _ = try await client.voiceAge(.data(wavBytes()))
        _ = try await client.voiceAge(.data(wavBytes(), filename: "voice.wave"))
        _ = try await client.voiceAge(.data(wavBytes(), filename: "upload.bin"))
        _ = try await client.voiceAge(.data(Data([1, 2, 3, 4, 5]), filename: "mystery"))
        _ = try await client.voiceAge(.data(wavBytes(), filename: "a \"quoted\".wav"))
        let parts = StubAPI.requests.map { $0.form[0] }
        XCTAssertEqual(parts[0].filename, "audio.wav")
        XCTAssertEqual(parts[1].filename, "voice.wave.wav")
        XCTAssertEqual(parts[2].filename, "upload.bin.wav")
        XCTAssertEqual(parts[2].contentType, "audio/wav")
        XCTAssertEqual(parts[3].filename, "mystery")
        XCTAssertEqual(parts[3].contentType, "application/octet-stream")
        XCTAssertEqual(parts[4].filename, "a %22quoted%22.wav")
    }

    func testWebURLsAndMissingFilesAreNotUploaded() async throws {
        StubAPI.reset { _, _ in .json(#"{"success":true}"#) }
        let client = try makeClient()
        let web = await failure { _ = try await client.genderByImage(.file(URL(string: "https://example.com/a.jpg")!)) }
        guard case .invalidArgument(let message) = web else { return XCTFail("\(String(describing: web))") }
        XCTAssertTrue(message.contains("web URL"))
        let other = await failure { _ = try await client.genderByImage(.file(URL(string: "ftp://example.com/a.jpg")!)) }
        guard case .invalidArgument = other else { return XCTFail("\(String(describing: other))") }

        do {
            _ = try await client.voiceAge(.file(URL(fileURLWithPath: "/no/such/folder/missing.wav")))
            XCTFail("Expected an error.")
        } catch {
            XCTAssertFalse(error is GenderRecognitionError, "A file that can't be read throws Foundation's own error.")
        }
        XCTAssertEqual(StubAPI.requests.count, 0)
    }

    func testFormatsAreRecognisedFromTheFirstBytes() {
        XCTAssertEqual(sniff(wavBytes(), kind: .audio), "audio/wav")
        XCTAssertEqual(sniff(Data("RIFF....WEBPVP8 ".utf8), kind: .image), "image/webp")
        XCTAssertEqual(sniff(Data("fLaC....".utf8), kind: .audio), "audio/flac")
        XCTAssertEqual(sniff(Data("OggS....".utf8), kind: .audio), "audio/ogg")
        XCTAssertEqual(sniff(Data("FORM....AIFF".utf8), kind: .audio), "audio/aiff")
        XCTAssertEqual(sniff(Data("#!AMR\n".utf8), kind: .audio), "audio/amr")
        XCTAssertEqual(sniff(Data("ID3....".utf8), kind: .audio), "audio/mpeg")
        XCTAssertEqual(sniff(Data([0x1a, 0x45, 0xdf, 0xa3]), kind: .audio), "audio/webm")
        XCTAssertEqual(sniff(Data([0x30, 0x26, 0xb2, 0x75]), kind: .audio), "audio/x-ms-wma")
        XCTAssertNil(sniff(Data([0x30, 0x26, 0xb2, 0x75]), kind: .image))
        XCTAssertEqual(sniff(Data([0, 0, 0, 0x20]) + Data("ftypM4A ".utf8), kind: .audio), "audio/mp4")
        XCTAssertEqual(sniff(jpegBytes, kind: .image), "image/jpeg")
        XCTAssertEqual(sniff(pngBytes, kind: .image), "image/png")
        XCTAssertEqual(sniff(Data("GIF89a".utf8), kind: .image), "image/gif")
        XCTAssertEqual(sniff(Data([0xff, 0xf1, 0x50, 0x80]), kind: .audio), "audio/aac")
        XCTAssertEqual(sniff(Data([0xff, 0xfb, 0x90, 0x00]), kind: .audio), "audio/mpeg")
        XCTAssertEqual(sniff(Data("BM....".utf8), kind: .image), "image/bmp")
        XCTAssertNil(sniff(Data("BM....".utf8), kind: .audio))
        XCTAssertNil(sniff(Data([1, 2, 3]), kind: .audio))
        XCTAssertNil(sniff(Data("RIFF".utf8), kind: .audio))
    }

    // MARK: CSV

    func testValidateCsv() async throws {
        StubAPI.reset { _, _ in
            .json("""
            {"success":true,"csvInfo":{"rowCount":2,"headers":["firstName","lastName"],\
            "sampleData":[{"firstName":"Alex","lastName":"Valen"}]},"userInfo":{"remainingRequests":298,"canProcess":true}}
            """)
        }
        let csv = Data("firstName,lastName\nAlex,Valen\nSam,Rivera\n".utf8)
        let result = try await makeClient().validateCsv(.data(csv))
        XCTAssertEqual(result.csvInfo?.rowCount, 2)
        XCTAssertEqual(result.csvInfo?.headers, ["firstName", "lastName"])
        XCTAssertEqual(result.csvInfo?.sampleData?[0]["lastName"], .string("Valen"))
        XCTAssertEqual(result.userInfo?.remainingRequests, 298)
        XCTAssertEqual(result.userInfo?.canProcess, true)

        let request = StubAPI.requests[0]
        XCTAssertEqual(request.method, "POST")
        XCTAssertEqual(request.path, "/v1/voice-gender-recognition/api/csv/validate")
        XCTAssertEqual(request.form.map(\.name), ["file"])
        XCTAssertEqual(request.form[0].filename, "names.csv")
        XCTAssertEqual(request.form[0].contentType, "text/csv")
        XCTAssertEqual(request.form[0].data, csv)
    }

    func testProcessCsvAsJSON() async throws {
        StubAPI.reset { _, _ in
            .json("""
            {"success":true,"data":[{"firstName":"Alex","lastName":"Valen","team":"A","gender":"Unisex","genderProbability":85,\
            "age":34,"ageProbability":60,"ethnicity":null,"ethnicityProbability":null,"language":"English","languageProbability":90},\
            {"firstName":"","lastName":"","error":"Missing name","gender":null}],\
            "summary":{"totalRows":2,"processedRows":1,"remainingRequests":297}}
            """)
        }
        let result = try await makeClient().processCsv(.data(Data("firstName,lastName,team\nAlex,Valen,A\n,,\n".utf8), filename: "list.csv"))
        XCTAssertEqual(result.summary?.totalRows, 2)
        XCTAssertEqual(result.summary?.processedRows, 1)
        XCTAssertEqual(result.summary?.remainingRequests, 297)
        let rows = try XCTUnwrap(result.data)
        XCTAssertEqual(rows[0].gender, "Unisex")
        XCTAssertEqual(rows[0].genderProbability, 85)
        XCTAssertEqual(rows[0].age, 34)
        XCTAssertNil(rows[0].ethnicity)
        XCTAssertEqual(rows[0].language, "English")
        XCTAssertEqual(rows[0]["team"], .string("A"))
        XCTAssertEqual(rows[1].error, "Missing name")
        XCTAssertNil(rows[1].gender)

        let request = StubAPI.requests[0]
        XCTAssertEqual(request.path, "/v1/voice-gender-recognition/api/csv")
        XCTAssertEqual(request.headers["accept"], "application/json")
        XCTAssertEqual(request.form.map(\.name), ["file"])
        XCTAssertEqual(request.form[0].filename, "list.csv")
    }

    func testProcessCsvAsCSVText() async throws {
        let answer = "firstName,lastName,gender\nAlex,Valen,Unisex\n"
        StubAPI.reset { _, _ in .text(answer, headers: ["Content-Type": "text/csv"]) }
        let text = try await makeClient().processCsvText(.data(Data("firstName,lastName\nAlex,Valen\n".utf8)))
        XCTAssertEqual(text, answer)

        let request = StubAPI.requests[0]
        XCTAssertEqual(request.method, "POST")
        XCTAssertEqual(request.path, "/v1/voice-gender-recognition/api/csv")
        XCTAssertEqual(request.headers["accept"], "text/csv, application/json")
        let form = request.form
        XCTAssertEqual(form.map(\.name), ["file", "responseFormat"])
        XCTAssertEqual(form[0].filename, "names.csv")
        XCTAssertNil(form[1].filename)
        XCTAssertEqual(form[1].text, "csv")
    }

    func testProcessCsvDoesNotRetryUnlessAsked() async throws {
        StubAPI.reset { _, _ in .json(busy, status: 503, headers: ["Retry-After": "0"]) }
        let client = try makeClient()
        let csv = FileInput.data(Data("firstName,lastName\nAlex,Valen\n".utf8))
        let first = await failure { _ = try await client.processCsv(csv) }
        guard case .server = first else { return XCTFail("\(String(describing: first))") }
        XCTAssertEqual(StubAPI.requests.count, 1)
        _ = await failure { _ = try await client.processCsvText(csv) }
        XCTAssertEqual(StubAPI.requests.count, 2)
        _ = await failure { _ = try await client.processCsv(csv, options: RequestOptions(maxRetries: 1)) }
        XCTAssertEqual(StubAPI.requests.count, 4)
    }

    // MARK: Errors

    func testEachErrorFromItsStatus() async throws {
        let cases: [(Reply, String)] = [
            (.json(#"{"error":"API key is required"}"#, status: 401), "authentication"),
            (.json(#"{"error":"Invalid API key"}"#, status: 404), "authentication"),
            (.json(#"{"error":"Not here"}"#, status: 404), "notFound"),
            (.json(#"{"error":"Payment required"}"#, status: 402), "quotaExceeded"),
            (.json(quota, status: 400), "quotaExceeded"),
            (.json(#"{"error":"Insufficient remaining requests. Required: 5, Available: 1"}"#, status: 400), "quotaExceeded"),
            (.json(#"{"error":"First name is required"}"#, status: 400), "badRequest"),
            (.json(#"{"message":"Unsupported file type"}"#, status: 415), "badRequest"),
            (.json(#"{"error":"Too many requests"}"#, status: 429), "rateLimit"),
            (.json(#"{"error":"Model failed"}"#, status: 500), "server"),
            (.text("upstream down", status: 502), "server"),
        ]
        let client = try makeClient(maxRetries: 0)
        for (reply, expected) in cases {
            StubAPI.reset { _, _ in reply }
            let error = await failure { _ = try await client.genderByName(firstName: "Alex") }
            let name: String
            switch error {
            case .authentication: name = "authentication"
            case .notFound: name = "notFound"
            case .quotaExceeded: name = "quotaExceeded"
            case .badRequest: name = "badRequest"
            case .rateLimit: name = "rateLimit"
            case .server: name = "server"
            default: name = "other: \(String(describing: error))"
            }
            XCTAssertEqual(name, expected, "HTTP \(reply.status)")
            XCTAssertEqual(error?.status, reply.status)
            XCTAssertEqual(error?.isConnectionError, false)
            XCTAssertEqual(StubAPI.requests.count, 1)
        }
    }

    func testAnErrorCarriesWhatTheAPISent() async throws {
        StubAPI.reset { _, _ in .json(quota, status: 400, headers: ["X-RateLimit-Remaining": "0"]) }
        let error = await failure { _ = try await makeClient().genderByName(firstName: "Alex") }
        guard case .quotaExceeded(let response) = error else { return XCTFail("\(String(describing: error))") }
        XCTAssertEqual(response.status, 400)
        XCTAssertEqual(response.code, "RATE_LIMIT_EXCEEDED")
        XCTAssertEqual(response.message, "You have exceeded your free tier limit of 300 requests.")
        XCTAssertEqual(response.detailedMessage, "Insufficient remaining requests. Required: 1, Available: 0")
        XCTAssertEqual(response.details?["limit"], .number(300))
        XCTAssertEqual(response.details?["reset_date"], .string("2026-07-01T00:00:00.000Z"))
        XCTAssertEqual(response.suggestedAction, "Please upgrade to a premium plan to continue using the API.")
        XCTAssertEqual(response.body?["error"]?["code"], .string("RATE_LIMIT_EXCEEDED"))
        XCTAssertEqual(response.headers["x-ratelimit-remaining"], "0")
        XCTAssertEqual(error?.code, "RATE_LIMIT_EXCEEDED")
        XCTAssertEqual(error?.message, response.message)
        XCTAssertEqual(error?.localizedDescription, response.message)
    }

    func testErrorMessagesFromOtherBodies() async throws {
        let client = try makeClient(maxRetries: 0)

        StubAPI.reset { _, _ in .text("upstream down", status: 502) }
        var error = await failure { _ = try await client.genderByName(firstName: "Alex") }
        XCTAssertEqual(error?.message, "Request failed with HTTP 502: upstream down")
        XCTAssertEqual(error?.response?.body, .string("upstream down"))

        StubAPI.reset { _, _ in .text("<html><body>Bad gateway</body></html>", status: 502) }
        error = await failure { _ = try await client.genderByName(firstName: "Alex") }
        XCTAssertEqual(error?.message, "Request failed with HTTP 502")

        StubAPI.reset { _, _ in .json(#"{"error":{"code":"SOMETHING_ELSE"}}"#, status: 400) }
        error = await failure { _ = try await client.genderByName(firstName: "Alex") }
        XCTAssertEqual(error?.message, "SOMETHING_ELSE")
        XCTAssertEqual(error?.code, "SOMETHING_ELSE")
        guard case .badRequest = error else { return XCTFail("\(String(describing: error))") }

        StubAPI.reset { _, _ in .json("{}", status: 400) }
        error = await failure { _ = try await client.genderByName(firstName: "Alex") }
        XCTAssertEqual(error?.message, "Request failed with HTTP 400")
    }

    func testRedirectsAreNotFollowed() async throws {
        StubAPI.reset { _, _ in .text("", status: 302, headers: ["Location": "https://elsewhere.example/v1"]) }
        let error = await failure { _ = try await makeClient().genderByName(firstName: "Alex") }
        guard case .api(let response) = error else { return XCTFail("\(String(describing: error))") }
        XCTAssertEqual(response.status, 302)
        XCTAssertEqual(response.message, "The API redirected to https://elsewhere.example/v1. Check baseURL.")
        XCTAssertEqual(StubAPI.requests.count, 1)
    }

    func testASuccessResponseThatIsNotJSON() async throws {
        StubAPI.reset { _, _ in .text("<html>hello</html>") }
        let error = await failure { _ = try await makeClient().genderByName(firstName: "Alex") }
        guard case .api(let response) = error else { return XCTFail("\(String(describing: error))") }
        XCTAssertEqual(response.status, 200)
        XCTAssertEqual(response.message, "The API returned a response that is not JSON.")
        XCTAssertEqual(response.body, .string("<html>hello</html>"))

        StubAPI.reset { _, _ in .json(#"{"success":"yes","confidence":"high"}"#) }
        let unreadable = await failure { _ = try await makeClient().genderByName(firstName: "Alex") }
        guard case .api(let other) = unreadable else { return XCTFail("\(String(describing: unreadable))") }
        XCTAssertTrue(other.message.hasPrefix("The API returned a response this version of the SDK could not read"))
        XCTAssertEqual(other.body?["confidence"], .string("high"))
    }

    func testAnEmptySuccessResponseAndMissingFields() async throws {
        StubAPI.reset { _, count in count == 1 ? .text("") : .json(#"{"success":true,"message":"No clear speech"}"#) }
        let client = try makeClient()
        let empty = try await client.genderByName(firstName: "Alex")
        XCTAssertNil(empty.success)
        XCTAssertNil(empty.gender)
        let partial = try await client.voiceAge(.data(wavBytes()))
        XCTAssertEqual(partial.message, "No clear speech")
        XCTAssertNil(partial.estimatedAgeYears)
    }

    // MARK: Headers

    func testExtraHeadersCannotReplaceTheKeyOrTheContentType() async throws {
        StubAPI.reset { _, _ in .json(nameOK) }
        let client = try makeClient(headers: [
            "APIKEY": "other", "content-type": "text/plain", "User-Agent": "my-app/2.0", "X-Trace": "abc",
        ])
        _ = try await client.genderByName(firstName: "Alex")
        let headers = StubAPI.requests[0].headers
        XCTAssertEqual(headers["apikey"], testKey)
        XCTAssertEqual(headers["content-type"], "application/json")
        XCTAssertEqual(headers["user-agent"], "my-app/2.0")
        XCTAssertEqual(headers["x-trace"], "abc")
    }

    // MARK: Retries

    func testRetries503And429HonouringRetryAfterThenSucceeds() async throws {
        StubAPI.reset { _, count in
            count < 3 ? .json(busy, status: count == 1 ? 503 : 429, headers: ["Retry-After": "0"]) : .json(nameOK)
        }
        let result = try await makeClient().genderByName(firstName: "Alex", lastName: "Valen")
        XCTAssertEqual(result.gender, "Unisex")
        XCTAssertEqual(StubAPI.requests.count, 3)
        XCTAssertEqual(Set(StubAPI.requests.map(\.body)).count, 1, "Every attempt sends the same body.")
    }

    func testRetriesEveryRetryableStatus() async throws {
        for status in [408, 429, 500, 502, 503, 504] {
            StubAPI.reset { _, count in count == 1 ? .json(busy, status: status, headers: ["Retry-After": "0"]) : .json(nameOK) }
            _ = try await makeClient().genderByName(firstName: "Alex")
            XCTAssertEqual(StubAPI.requests.count, 2, "HTTP \(status)")
        }
    }

    func testGivesUpAfterMaxRetries() async throws {
        StubAPI.reset { _, _ in .json(busy, status: 503, headers: ["Retry-After": "0"]) }
        var error = await failure { _ = try await makeClient().genderByName(firstName: "Alex") }
        guard case .server(let response) = error else { return XCTFail("\(String(describing: error))") }
        XCTAssertEqual(response.status, 503)
        XCTAssertEqual(response.message, "busy")
        XCTAssertEqual(StubAPI.requests.count, 3)

        StubAPI.reset { _, _ in .json(busy, status: 503, headers: ["Retry-After": "0"]) }
        error = await failure { _ = try await makeClient(maxRetries: 4).genderByName(firstName: "Alex", options: RequestOptions(maxRetries: 0)) }
        XCTAssertEqual(StubAPI.requests.count, 1)

        StubAPI.reset { _, _ in .json(busy, status: 503, headers: ["Retry-After": "0"]) }
        error = await failure { _ = try await makeClient(maxRetries: 0).genderByName(firstName: "Alex", options: RequestOptions(maxRetries: 1)) }
        XCTAssertEqual(StubAPI.requests.count, 2)
        _ = error
    }

    func testOtherStatusesAreNotRetried() async throws {
        for status in [400, 401, 402, 404, 501] {
            StubAPI.reset { _, _ in .json(#"{"error":"no"}"#, status: status) }
            _ = await failure { _ = try await makeClient().genderByName(firstName: "Alex") }
            XCTAssertEqual(StubAPI.requests.count, 1, "HTTP \(status)")
        }
    }

    func testWaitsForRetryAfter() async throws {
        StubAPI.reset { _, count in count == 1 ? .json(busy, status: 429, headers: ["Retry-After": "1"]) : .json(nameOK) }
        let start = Date()
        _ = try await makeClient().genderByName(firstName: "Alex")
        let elapsed = Date().timeIntervalSince(start)
        XCTAssertEqual(StubAPI.requests.count, 2)
        XCTAssertGreaterThanOrEqual(elapsed, 0.95)
        XCTAssertLessThan(elapsed, 5)
    }

    func testWaitsWithBackoffWithoutRetryAfter() async throws {
        StubAPI.reset { _, count in count == 1 ? .json(busy, status: 500) : .json(nameOK) }
        let start = Date()
        _ = try await makeClient().genderByName(firstName: "Alex")
        let elapsed = Date().timeIntervalSince(start)
        XCTAssertEqual(StubAPI.requests.count, 2)
        XCTAssertGreaterThanOrEqual(elapsed, 0.35) // 0.5 s, less up to a quarter
        XCTAssertLessThan(elapsed, 5)
    }

    func testTheWaitRule() {
        XCTAssertEqual(retryDelay(["retry-after": "3"], attempt: 0), 3)
        XCTAssertEqual(retryDelay(["retry-after": " 1.5 "], attempt: 0), 1.5)
        XCTAssertEqual(retryDelay(["retry-after": "0"], attempt: 5), 0)
        XCTAssertEqual(retryDelay(["retry-after": "600"], attempt: 0), 60, "Never more than 60 seconds.")

        let now = Date(timeIntervalSince1970: 1_800_000_000) // Fri, 15 Jan 2027 08:00:00 GMT
        XCTAssertEqual(retryDelay(["retry-after": "Fri, 15 Jan 2027 08:00:20 GMT"], attempt: 0, now: now), 20, accuracy: 0.001)
        XCTAssertEqual(retryDelay(["retry-after": "Fri, 15 Jan 2027 09:00:00 GMT"], attempt: 0, now: now), 60)

        // Without a usable Retry-After: 0.5 s doubling per attempt, at most 8 s, give or take a quarter.
        let ranges: [(Int, ClosedRange<Double>)] = [(0, 0.375...0.625), (1, 0.75...1.25), (2, 1.5...2.5), (4, 6...10), (9, 6...10)]
        for (attempt, range) in ranges {
            for headers in [[:], ["retry-after": "soon"], ["retry-after": "-5"], ["retry-after": "Fri, 15 Jan 2027 07:00:00 GMT"]] {
                for _ in 0..<20 {
                    let delay = retryDelay(headers, attempt: attempt, now: now)
                    XCTAssertTrue(range.contains(delay), "attempt \(attempt): \(delay)")
                }
            }
        }
    }

    // MARK: Connection errors, timeouts and cancelling

    func testAConnectionErrorIsRetriedThenReported() async throws {
        StubAPI.reset { _, count in count == 1 ? Reply(failure: URLError(.networkConnectionLost)) : .json(nameOK) }
        let result = try await makeClient().genderByName(firstName: "Alex")
        XCTAssertEqual(result.gender, "Unisex")
        XCTAssertEqual(StubAPI.requests.count, 2)

        StubAPI.reset { _, _ in Reply(failure: URLError(.cannotConnectToHost)) }
        let error = await failure { _ = try await makeClient(maxRetries: 1).genderByName(firstName: "Alex") }
        guard case .connection(let message, let underlying) = error else { return XCTFail("\(String(describing: error))") }
        XCTAssertTrue(message.hasPrefix("Could not reach https://api.test.invalid: "), message)
        XCTAssertEqual((underlying as? URLError)?.code, .cannotConnectToHost)
        XCTAssertEqual(error?.isConnectionError, true)
        XCTAssertNil(error?.status)
        XCTAssertEqual(StubAPI.requests.count, 2)
    }

    func testATimeoutIsReportedAndNotRetried() async throws {
        StubAPI.reset { _, _ in
            var reply = Reply.json(nameOK)
            reply.delay = 3
            return reply
        }
        let start = Date()
        let error = await failure { _ = try await makeClient(timeout: 0.2).genderByName(firstName: "Alex") }
        guard case .timeout(let message) = error else { return XCTFail("\(String(describing: error))") }
        XCTAssertEqual(message, "No response within 0.2 s.")
        XCTAssertEqual(error?.isConnectionError, true)
        XCTAssertLessThan(Date().timeIntervalSince(start), 2)
        XCTAssertEqual(StubAPI.requests.count, 1)
    }

    func testTheTimeoutOfOneCall() async throws {
        StubAPI.reset { _, _ in
            var reply = Reply.json(nameOK)
            reply.delay = 0.4
            return reply
        }
        let client = try makeClient()
        let error = await failure { _ = try await client.genderByName(firstName: "Alex", options: RequestOptions(timeout: 0.1)) }
        guard case .timeout = error else { return XCTFail("\(String(describing: error))") }
        let slowButFine = try await client.genderByName(firstName: "Alex", options: RequestOptions(timeout: 5))
        XCTAssertEqual(slowButFine.gender, "Unisex")

        let bad = await failure { _ = try await client.genderByName(firstName: "Alex", options: RequestOptions(timeout: 0)) }
        guard case .invalidArgument = bad else { return XCTFail("\(String(describing: bad))") }
        let badRetries = await failure { _ = try await client.genderByName(firstName: "Alex", options: RequestOptions(maxRetries: -1)) }
        guard case .invalidArgument = badRetries else { return XCTFail("\(String(describing: badRetries))") }
    }

    func testACancelledTaskStopsTheCall() async throws {
        StubAPI.reset { _, _ in
            var reply = Reply.json(nameOK)
            reply.delay = 3
            return reply
        }
        let client = try makeClient()
        let start = Date()
        let task = Task { try await client.genderByName(firstName: "Alex") }
        try await Task.sleep(nanoseconds: 200_000_000)
        task.cancel()
        do {
            _ = try await task.value
            XCTFail("Expected a cancellation.")
        } catch {
            XCTAssertTrue(error is CancellationError, "\(error)")
        }
        XCTAssertLessThan(Date().timeIntervalSince(start), 2)
        XCTAssertEqual(StubAPI.requests.count, 1)
    }

    func testTheVersion() {
        XCTAssertEqual(genderRecognitionSDKVersion, "1.1.0")
    }
}
