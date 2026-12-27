# frozen_string_literal: true

require_relative "test_helper"
require "pathname"
require "stringio"
require "tempfile"
require "tmpdir"

class ClientTest < Minitest::Test
  include TestHelpers
  include GenderRecognition

  NAME_OK = { "success" => true, "name" => "Alex Valen", "gender" => "Unisex", "confidence" => 85, "remainingRequests" => 2999 }.freeze
  QUOTA = {
    "error" => {
      "code" => "RATE_LIMIT_EXCEEDED",
      "message" => "You have exceeded your free tier limit of 300 requests.",
      "detailedMessage" => "Insufficient remaining requests. Required: 1, Available: 0",
      "details" => { "limit" => 300, "used" => 300, "reset_date" => "2026-07-01T00:00:00.000Z" },
      "suggested_action" => "Please upgrade to a premium plan to continue using the API."
    }
  }.freeze
  CSV_IN = "firstName,lastName\nAlex,Valen\n"

  def temp_file(name, data)
    path = File.join(Dir.mktmpdir("gvr-sdk-"), name)
    File.binwrite(path, data)
    path
  end

  def without_env_key
    saved = ENV.delete(API_KEY_ENV)
    yield
  ensure
    saved.nil? ? ENV.delete(API_KEY_ENV) : ENV[API_KEY_ENV] = saved
  end

  def test_version_matches_the_gemspec
    spec = Gem::Specification.load(File.expand_path("../genderrecognition.gemspec", __dir__))
    assert_equal VERSION, spec.version.to_s
    assert_equal "1.1.0", VERSION
    assert_empty spec.runtime_dependencies
  end

  def test_the_client_needs_an_api_key_from_an_option_or_the_environment
    without_env_key do
      error = assert_raises(GenderRecognition::Error) { Client.new }
      assert_match(/GENDERRECOGNITION_API_KEY/, error.message)
      assert_instance_of GenderRecognition::Error, error
      assert_raises(GenderRecognition::Error) { Client.new(api_key: "   ") }
      ENV[API_KEY_ENV] = "from-env"
      assert Client.new
    end
  end

  def test_the_key_from_the_environment_is_sent
    without_env_key do
      api = MockApi.new { { json: NAME_OK } }
      ENV[API_KEY_ENV] = " env-key "
      Client.new(base_url: api.base_url).gender_by_name("Alex")
      assert_equal "env-key", api.requests[0].headers["apikey"]
    ensure
      api&.close
    end
  end

  def test_bad_client_options_are_refused
    [0, -5, Float::INFINITY, Float::NAN, "60", nil].each do |timeout|
      assert_raises(ArgumentError, "timeout #{timeout.inspect}") { Client.new(api_key: KEY, timeout: timeout) }
    end
    [-1, 1.5, "2", nil].each do |retries|
      assert_raises(ArgumentError, "max_retries #{retries.inspect}") { Client.new(api_key: KEY, max_retries: retries) }
    end
    assert_raises(ArgumentError) { Client.new(api_key: KEY, base_url: "ftp://example.com") }
    assert_raises(ArgumentError) { Client.new(api_key: "bad\nkey") }
    assert Client.new(api_key: KEY, base_url: "")
  end

  def test_bad_per_call_options_are_refused_before_any_request
    with_api do |gvr, api|
      [0, -5, Float::INFINITY, Float::NAN, "60"].each do |timeout|
        assert_raises(ArgumentError) { gvr.gender_by_name("Alex", "Valen", timeout: timeout) }
      end
      [-1, 1.5].each do |retries|
        assert_raises(ArgumentError) { gvr.voice_age(bytes(wav_bytes), max_retries: retries) }
      end
      assert_empty api.requests
    end
  end

  def test_inspect_never_shows_the_key
    gvr = Client.new(api_key: KEY)
    refute_includes gvr.inspect, KEY
    refute_includes gvr.instance_variable_get(:@core).inspect, KEY
    assert_includes gvr.inspect, "https://api.genderrecognition.com"
  end

  def test_name_endpoints_post_json_with_the_key_and_return_typed_results
    with_api(->(_r, _n) { { json: NAME_OK } }) do |gvr, api|
      calls = {
        gender_by_name: ["/v1/voice-gender-recognition/api/name", GenderByNameResult],
        age_by_name: ["/v1/voice-gender-recognition/api/age", AgeByNameResult],
        ethnicity_by_name: ["/v1/voice-gender-recognition/api/ethnicity", EthnicityByNameResult],
        language_by_name: ["/v1/voice-gender-recognition/api/language", LanguageByNameResult]
      }
      calls.each do |method, (path, type)|
        result = gvr.public_send(method, " Alex ", "Valen")
        assert_instance_of type, result
        assert_equal NAME_OK, result.to_h
        request = api.requests.last
        assert_equal "POST", request.method
        assert_equal path, request.path
        assert_equal KEY, request.headers["apikey"]
        assert_equal "application/json", request.headers["content-type"]
        assert_equal "application/json", request.headers["accept"]
        assert_equal "genderrecognition-ruby/#{VERSION}", request.headers["user-agent"]
        assert_equal request.body.bytesize.to_s, request.headers["content-length"]
        assert_equal 1, request.header_lines.count { |name, _| name.casecmp?("apikey") }
        assert_equal '{"firstName":"Alex","lastName":"Valen"}', request.body
      end
    end
  end

  def test_results_have_readers_and_keep_the_raw_hash
    body = NAME_OK.merge("futureField" => { "a" => [1, 2] })
    with_api(->(_r, _n) { { json: body } }) do |gvr, _api|
      result = gvr.gender_by_name("Alex", "Valen")
      assert_equal "Unisex", result.gender
      assert_equal 85, result.confidence
      assert_equal "Alex Valen", result.name
      assert_equal 2999, result.remaining_requests
      assert_equal 2999, result["remainingRequests"]
      assert_equal 2999, result[:remainingRequests]
      assert result.success?
      assert_nil result.message
      assert_equal({ "a" => [1, 2] }, result["futureField"])
      assert_equal [1, 2], result.dig("futureField", "a")
      assert result.key?("futureField")
      assert_equal body, result.to_h
      assert_equal body, result.raw
      assert result.frozen? && result.to_h.frozen?
      assert_equal GenderByNameResult.new(body), result
      assert_includes result.inspect, "GenderRecognition::GenderByNameResult"
    end
  end

  def test_nested_results
    quality = AudioQualityResult.new(
      "success" => true, "quality_score" => nil, "quality_label" => nil, "mos_score" => nil,
      "speech" => { "detected" => false, "duration" => 0, "ratio" => nil },
      "noise" => { "level" => nil, "snr_db" => nil }, "volume" => { "too_quiet" => true, "rms_dbfs" => -60.5 },
      "clipping" => { "detected" => false, "ratio" => 0 }, "audio" => { "duration" => 1.5, "sample_rate" => 16_000, "channels" => 1, "extra" => 1 }
    )
    assert_nil quality.quality_score
    assert_equal false, quality.speech.detected
    assert_nil quality.noise.level
    assert_equal(-60.5, quality.volume.rms_dbfs)
    assert_equal 16_000, quality.audio.sample_rate
    assert_equal 1, quality.audio["extra"]

    age = VoiceAgeResult.new("estimated_age_years" => 34, "confidence" => 80, "probabilities" => { "male" => 70, "female" => 20, "child" => 10 })
    assert_equal [34, 70, 10], [age.estimated_age_years, age.probabilities.male, age.probabilities.child]
    assert_nil VoiceAgeResult.new({}).probabilities

    fake = DeepfakeVoiceResult.new("prediction" => "real", "probabilities" => { "real" => 91.2, "fake" => 8.8 })
    assert_equal ["real", 91.2], [fake.prediction, fake.probabilities.real]
    emotion = SpeechEmotionResult.new("predicted_emotion" => "happy", "expressions" => { "happy" => 80 })
    assert_equal 80, emotion.expressions["happy"]

    same = SpeakerVerificationResult.new("same_speaker" => true, "similarity" => 87, "threshold" => 70, "reference_audio" => { "duration" => 2.0, "sample_rate" => 16_000 })
    assert same.same_speaker?
    assert_equal 2.0, same.reference_audio.duration
    assert_nil same.candidate_audio

    faces = GenderByImageResult.new("detections" => [{ "category" => "face", "gender" => "female", "probability" => 97, "box" => [1, 2] }])
    assert_equal ["face", "female", 97, [1, 2]], [faces.detections[0].category, faces.detections[0].gender, faces.detections[0].probability, faces.detections[0]["box"]]
    assert_equal [], GenderByImageResult.new({}).detections
    assert_equal 31, AgeByImageResult.new("detections" => [{ "age" => 31, "probability" => 90 }]).detections.first.age

    check = CsvValidationResult.new("csvInfo" => { "rowCount" => 2, "headers" => %w[firstName lastName], "sampleData" => [{ "firstName" => "Alex" }] }, "userInfo" => { "remainingRequests" => 9, "canProcess" => true })
    assert_equal [2, %w[firstName lastName], 9, true], [check.csv_info.row_count, check.csv_info.headers, check.user_info.remaining_requests, check.user_info.can_process]

    done = CsvProcessResult.new(
      "data" => [{ "first_name" => "Mina", "last_name" => "Orlani", "gender" => "Female", "genderProbability" => 90, "age" => nil, "city" => "X" }, { "firstName" => "A", "error" => "bad row" }],
      "summary" => { "totalRows" => 2, "processedRows" => 1, "remainingRequests" => 7 }
    )
    row = done.data[0]
    assert_equal ["Mina", "Orlani", "Female", 90, nil, "X"], [row.first_name, row.last_name, row.gender, row.gender_probability, row.age, row["city"]]
    assert_equal ["A", "bad row"], [done.data[1].first_name, done.data[1].error]
    assert_equal [2, 1, 7], [done.summary.total_rows, done.summary.processed_rows, done.summary.remaining_requests]
  end

  def test_account_gets_the_credits_left_without_a_body
    body = { "success" => true, "remainingRequests" => 135 }
    with_api(->(_r, _n) { { json: body } }, headers: { "Content-Type" => "text/plain" }) do |gvr, api|
      result = gvr.account
      assert_instance_of AccountResult, result
      assert result.success?
      assert_equal 135, result.remaining_requests
      assert_equal body, result.to_h
      request = api.requests[0]
      assert_equal "GET", request.method
      assert_equal "/v1/account", request.path
      assert_equal KEY, request.headers["apikey"]
      assert_equal "genderrecognition-ruby/#{VERSION}", request.headers["user-agent"]
      assert_equal "", request.body
      refute request.headers.key?("content-type")
      refute request.headers.key?("content-length")
    end
  end

  def test_account_with_an_invalid_key_raises_an_authentication_error
    reply = { status: 401, json: { "error" => "Invalid API key", "code" => "INVALID_API_KEY" } }
    with_api(->(_r, _n) { reply }) do |gvr, api|
      error = assert_raises(AuthenticationError) { gvr.account }
      assert_equal [401, "Invalid API key", "INVALID_API_KEY"], [error.status, error.message, error.code]
      assert_equal 1, api.requests.size
    end
  end

  def test_names_are_checked_before_any_request_is_sent
    with_api do |gvr, api|
      %i[age_by_name ethnicity_by_name language_by_name].each do |method|
        error = assert_raises(ArgumentError) { gvr.public_send(method, "Alex", nil) }
        assert_match(/last_name is required/, error.message)
        assert_raises(ArgumentError) { gvr.public_send(method, "Alex", "  ") }
      end
      assert_raises(ArgumentError) { gvr.gender_by_name("", "Valen") }
      assert_raises(ArgumentError) { gvr.age_by_name({ first_name: "Alex" }, "Valen") }
      assert_raises(ArgumentError) { gvr.gender_by_name(nil) }
      assert_empty api.requests
    end
  end

  def test_gender_by_name_works_with_a_first_name_alone
    with_api(->(_r, _n) { { json: NAME_OK } }) do |gvr, api|
      assert_equal NAME_OK, gvr.gender_by_name(" Maria ").to_h
      assert_equal NAME_OK, gvr.gender_by_name("Maria", "  ").to_h
      assert_equal ['{"firstName":"Maria"}'] * 2, api.requests.map(&:body)
    end
  end

  def test_names_are_sent_as_utf8_json
    with_api(->(_r, _n) { { json: NAME_OK } }) do |gvr, api|
      gvr.gender_by_name("Zoë", "Núñez")
      assert_equal({ "firstName" => "Zoë", "lastName" => "Núñez" }, json_of(api.requests[0]))
    end
  end

  def test_the_voice_model_picks_the_endpoint
    with_api(->(_r, _n) { { json: { "success" => true, "gender" => "female", "confidence" => 92 } } }) do |gvr, api|
      wav = bytes(wav_bytes)
      result = gvr.gender_by_voice(wav)
      assert_instance_of GenderByVoiceResult, result
      assert_equal ["female", 92], [result.gender, result.confidence]
      gvr.gender_by_voice(wav, model: "v2")
      gvr.gender_by_voice(wav, model: :v3)
      assert_equal %w[/v1/voice-gender-recognition/api /v1/voice-gender-recognition/api/v2 /v1/voice-gender-recognition/api/v3], api.requests.map(&:path)
      assert_raises(ArgumentError) { gvr.gender_by_voice(wav, model: "v4") }
      assert_equal 3, api.requests.size
    end
  end

  def test_every_file_endpoint_uploads_to_its_documented_path_and_field
    with_api do |gvr, api|
      wav = bytes(wav_bytes)
      calls = [
        [-> { gvr.voice_age(wav) }, "/v1/voice-age/api", VoiceAgeResult],
        [-> { gvr.deepfake_voice_detection(wav) }, "/v1/deep-voice-fake/api", DeepfakeVoiceResult],
        [-> { gvr.speech_emotion(wav) }, "/v1/speech-emotion/api", SpeechEmotionResult],
        [-> { gvr.audio_quality(wav) }, "/v1/audio/quality/api", AudioQualityResult],
        [-> { gvr.gender_by_image(bytes(PNG)) }, "/v1/image-gender/api", GenderByImageResult],
        [-> { gvr.age_by_image(bytes(JPEG)) }, "/v1/image-gender/api/age", AgeByImageResult],
        [-> { gvr.validate_csv(bytes(CSV_IN)) }, "/v1/voice-gender-recognition/api/csv/validate", CsvValidationResult],
        [-> { gvr.process_csv(bytes(CSV_IN)) }, "/v1/voice-gender-recognition/api/csv", CsvProcessResult]
      ]
      calls.each do |call, path, type|
        assert_instance_of type, call.call
        request = api.requests.last
        assert_equal "POST", request.method
        assert_equal path, request.path
        assert_equal KEY, request.headers["apikey"]
        assert_equal "application/json", request.headers["accept"]
        assert_equal request.body.bytesize.to_s, request.headers["content-length"]
        form = form_of(request)
        assert_equal ["file"], form.keys, "#{path} sends one file field"
      end
    end
  end

  def test_the_multipart_body_is_exactly_the_expected_bytes
    with_api do |gvr, api|
      wav = wav_bytes
      gvr.voice_age(bytes(wav, filename: "my \"call\".wav"))
      request = api.requests[0]
      boundary = request.headers["content-type"][/boundary=(\S+)\z/, 1]
      assert_match(/\A----GenderRecognition[0-9a-f]{32}\z/, boundary)
      expected = "--#{boundary}\r\nContent-Disposition: form-data; name=\"file\"; filename=\"my %22call%22.wav\"\r\n" \
                 "Content-Type: audio/wav\r\n\r\n".b + wav + "\r\n--#{boundary}--\r\n".b
      assert_equal expected, request.body
    end
  end

  def test_a_local_path_is_read_and_keeps_its_name
    with_api do |gvr, api|
      path = temp_file("call.wav", wav_bytes)
      gvr.voice_age(path)
      gvr.voice_age(Pathname.new(path))
      api.requests.each do |request|
        file = form_of(request)["file"]
        assert_equal ["call.wav", "audio/wav", wav_bytes], file.values_at(:filename, :content_type, :data)
      end
      assert_raises(Errno::ENOENT) { gvr.voice_age(File.join(Dir.tmpdir, "no-such-file-gvr.wav")) }
      assert_equal 2, api.requests.size
    end
  end

  def test_bytes_get_a_file_name_and_type_from_their_first_bytes
    with_api do |gvr, api|
      gvr.voice_age(bytes(wav_bytes))
      gvr.gender_by_image(bytes(PNG))
      gvr.age_by_image(bytes(JPEG))
      gvr.voice_age(bytes("not audio"))
      gvr.validate_csv(bytes("first_name,last_name\nMina,Orlani\n"))
      files = api.requests.map { |request| form_of(request)["file"].values_at(:filename, :content_type) }
      assert_equal [
        ["audio.wav", "audio/wav"], ["image.png", "image/png"], ["image.jpg", "image/jpeg"],
        ["audio", "application/octet-stream"], ["names.csv", "text/csv"]
      ], files
    end
  end

  def test_io_and_upload_inputs
    with_api do |gvr, api|
      wav = wav_bytes
      gvr.voice_age(StringIO.new(wav))
      File.open(temp_file("from-disk.wma", wav), "rb") { |file| gvr.voice_age(file) }
      Tempfile.create(["take", ".flac"]) do |file|
        file.binmode
        file.write(wav)
        file.rewind
        gvr.voice_age(file)
      end
      gvr.voice_age(bytes(wav, filename: "recording"))
      gvr.voice_age(bytes(wav), filename: "named.wav")
      gvr.voice_age(bytes(wav, content_type: "audio/ogg"))
      gvr.voice_age(bytes(StringIO.new(wav), filename: "stream.mp3"))
      gvr.voice_age(temp_file("on-disk.wav", wav), filename: "renamed.wav")
      gvr.voice_age(bytes(Pathname.new(temp_file("p.wav", wav)), content_type: "audio/x-wav"))
      files = api.requests.map { |request| form_of(request)["file"] }
      names = files.map { |file| file.values_at(:filename, :content_type) }
      assert_equal ["audio.wav", "audio/wav"], names[0]
      assert_equal ["from-disk.wma", "audio/x-ms-wma"], names[1]
      assert_match(/\Atake.*\.flac\z/, names[2][0])
      assert_equal "audio/flac", names[2][1]
      assert_equal [
        ["recording.wav", "audio/wav"], ["named.wav", "audio/wav"], ["audio.ogg", "audio/ogg"],
        ["stream.mp3", "audio/mpeg"], ["renamed.wav", "audio/wav"], ["p.wav", "audio/x-wav"]
      ], names[3..]
      files.each { |file| assert_equal wav, file[:data] }
    end
  end

  def test_binary_bytes_arrive_unchanged
    with_api do |gvr, api|
      data = (0..255).to_a.pack("C*") * 40 + "\r\n--\r\n".b
      gvr.voice_age(bytes(data, filename: "noise.wav"))
      gvr.voice_age(bytes(data.dup.force_encoding("UTF-8"), filename: "Zoë clip.wav"))
      api.requests.each { |request| assert_equal data, form_of(request)["file"][:data] }
      assert_equal "Zoë clip.wav", form_of(api.requests[1])["file"][:filename]
    end
  end

  def test_web_urls_and_other_values_are_not_uploaded
    with_api do |gvr, api|
      error = assert_raises(ArgumentError) { gvr.gender_by_image("https://example.com/photo.jpg") }
      assert_match(/gender_by_voice_url/, error.message)
      assert_raises(ArgumentError) { gvr.voice_age(URI("https://example.com/a.wav")) }
      assert_raises(ArgumentError) { gvr.voice_age(URI("file:///tmp/a.wav")) }
      assert_raises(ArgumentError) { gvr.voice_age(42) }
      assert_raises(ArgumentError) { gvr.voice_age(nil) }
      assert_raises(ArgumentError) { gvr.voice_age(bytes(wav_bytes), filename: 5) }
      assert_empty api.requests
    end
  end

  def test_file_contents_passed_as_a_string_are_refused_with_a_hint
    with_api do |gvr, api|
      error = assert_raises(ArgumentError) { gvr.validate_csv(CSV_IN) }
      assert_match(/file contents/, error.message)
      assert_match(/Upload\.new/, error.message)
      assert_raises(ArgumentError) { gvr.voice_age(wav_bytes) }
      assert_empty api.requests
    end
  end

  def test_gender_by_voice_url_sends_the_url_as_json
    with_api(->(_r, _n) { { json: { "success" => true, "gender" => "male", "remainingRequests" => 2999 } } }) do |gvr, api|
      result = gvr.gender_by_voice_url("https://cdn.example.com/clip.mp3")
      assert_equal "male", result.gender
      assert_nil result.confidence
      assert_equal "/v1/voice-gender-recognition/api/url", api.requests[0].path
      assert_equal "application/json", api.requests[0].headers["content-type"]
      assert_equal '{"url":"https://cdn.example.com/clip.mp3"}', api.requests[0].body
      gvr.gender_by_voice_url(URI("https://cdn.example.com/b.mp3"))
      assert_equal({ "url" => "https://cdn.example.com/b.mp3" }, json_of(api.requests[1]))
      assert_raises(ArgumentError) { gvr.gender_by_voice_url("ftp://example.com/a.wav") }
      assert_raises(ArgumentError) { gvr.gender_by_voice_url("") }
      assert_raises(ArgumentError) { gvr.gender_by_voice_url(nil) }
      assert_equal 2, api.requests.size
    end
  end

  def test_speaker_verification_sends_reference_and_candidate_files
    with_api(->(_r, _n) { { json: { "success" => true, "same_speaker" => true, "similarity" => 87, "threshold" => 70 } } }) do |gvr, api|
      result = gvr.speaker_verification(bytes(wav_bytes), bytes(wav_bytes, filename: "candidate.wav"))
      assert_instance_of SpeakerVerificationResult, result
      assert_equal [true, 87, 70], [result.same_speaker, result.similarity, result.threshold]
      form = form_of(api.requests[0])
      assert_equal "/v1/speaker-verification/api", api.requests[0].path
      assert_equal %w[reference candidate], form.keys
      assert_equal "audio.wav", form["reference"][:filename]
      assert_equal "candidate.wav", form["candidate"][:filename]
      assert_equal wav_bytes, form["candidate"][:data]
    end
  end

  def test_process_csv_returns_a_result_by_default_and_csv_text_on_request
    csv_out = "firstName,lastName,gender\nZoë,Valen,Unisex\n"
    handler = lambda do |request, _count|
      if request.body.include?("responseFormat")
        { text: csv_out, headers: { "content-type" => "text/csv; charset=utf-8" } }
      else
        { json: { "success" => true, "data" => [], "summary" => { "totalRows" => 0, "processedRows" => 0, "remainingRequests" => 5 } } }
      end
    end
    with_api(handler) do |gvr, api|
      result = gvr.process_csv(bytes(CSV_IN))
      assert_equal 5, result.summary.remaining_requests
      text = gvr.process_csv(bytes(CSV_IN), response_format: :csv)
      assert_equal csv_out, text
      assert_equal Encoding::UTF_8, text.encoding
      first, second = api.requests.map { |request| form_of(request) }
      assert_equal ["file"], first.keys
      assert_equal %w[file responseFormat], second.keys
      assert_equal "csv", second["responseFormat"][:data]
      assert_nil second["responseFormat"][:filename]
      assert_equal ["names.csv", "text/csv", CSV_IN.b], second["file"].values_at(:filename, :content_type, :data)
      assert_equal "application/json", api.requests[0].headers["accept"]
      assert_equal "text/csv, application/json", api.requests[1].headers["accept"]
      assert_raises(ArgumentError) { gvr.process_csv(bytes("a"), response_format: "xml") }
      assert_equal 2, api.requests.size
    end
  end

  def test_http_errors_become_typed_errors_with_the_apis_details
    cases = [
      [401, { "error" => "API key is required" }, AuthenticationError, "API key is required"],
      [404, { "error" => "Invalid API key" }, AuthenticationError, "Invalid API key"],
      [404, { "error" => "Route not found" }, NotFoundError, "Route not found"],
      [400, QUOTA, QuotaExceededError, QUOTA["error"]["message"]],
      [400, { "error" => "Insufficient remaining requests" }, QuotaExceededError, "Insufficient remaining requests"],
      [402, {}, QuotaExceededError, "Request failed with HTTP 402"],
      [400, { "error" => "First name is required" }, BadRequestError, "First name is required"],
      [400, { "message" => "Top-level message" }, BadRequestError, "Top-level message"],
      [403, "Forbidden", BadRequestError, "Request failed with HTTP 403: Forbidden"],
      [415, "Unsupported", BadRequestError, "Request failed with HTTP 415: Unsupported"],
      [429, { "error" => "Too many requests from this IP, please try again after some time", "status" => 429 }, RateLimitError, "Too many requests from this IP, please try again after some time"],
      [500, { "error" => "Internal server error" }, InternalServerError, "Internal server error"],
      [502, "<html><body>Bad gateway</body></html>", InternalServerError, "Request failed with HTTP 502"]
    ]
    cases.each do |status, body, error_class, message|
      reply = body.is_a?(String) ? { status: status, text: body } : { status: status, json: body }
      with_api(->(_r, _n) { reply }, max_retries: 0) do |gvr, _api|
        error = assert_raises(error_class) { gvr.gender_by_name("Alex", "Valen") }
        assert_instance_of error_class, error, "#{status} -> #{error_class}"
        assert_kind_of APIError, error
        assert_kind_of GenderRecognition::Error, error
        assert_kind_of StandardError, error
        assert_equal status, error.status
        assert_equal message, error.message
        assert_equal body, error.body
      end
    end
    with_api(->(_r, _n) { { status: 400, json: QUOTA } }) do |gvr, _api|
      error = assert_raises(QuotaExceededError) { gvr.voice_age(bytes(wav_bytes)) }
      assert_equal "RATE_LIMIT_EXCEEDED", error.code
      assert_equal QUOTA["error"]["detailedMessage"], error.detailed_message
      assert_equal QUOTA["error"]["details"], error.details
      assert_equal QUOTA["error"]["suggested_action"], error.suggested_action
      assert error.headers["content-type"].start_with?("application/json")
    end
    with_api(->(_r, _n) { { status: 400, json: { "error" => "First name is required" } } }) do |gvr, _api|
      error = assert_raises(BadRequestError) { gvr.gender_by_name("Alex") }
      assert_nil error.code
      assert_nil error.details
    end
  end

  def test_connection_errors_are_not_api_errors
    refute_includes APIConnectionError.ancestors, APIError
    assert_includes APITimeoutError.ancestors, APIConnectionError
    assert_includes APIConnectionError.ancestors, GenderRecognition::Error
  end

  def test_retries_503_and_429_honouring_retry_after_then_succeeds
    handler = lambda do |_request, count|
      case count
      when 1 then { status: 503, json: { "error" => "busy" }, headers: { "retry-after" => "0" } }
      when 2 then { status: 429, json: { "error" => "busy" }, headers: { "retry-after" => "7" } }
      else { json: NAME_OK }
      end
    end
    with_api(handler) do |gvr, api|
      sleeps = record_sleeps(gvr)
      assert_equal NAME_OK, gvr.gender_by_name("Alex", "Valen").to_h
      assert_equal 3, api.requests.size
      assert_equal [0.0, 7.0], sleeps
      assert_equal api.requests[0].body, api.requests[2].body
    end
  end

  def test_every_retryable_status_is_retried_and_others_are_not
    [408, 429, 500, 502, 503, 504].each do |status|
      with_api(->(_r, count) { count == 1 ? { status: status, json: { "error" => "x" } } : { json: NAME_OK } }) do |gvr, api|
        sleeps = record_sleeps(gvr)
        gvr.gender_by_name("Alex", "Valen")
        assert_equal 2, api.requests.size, "status #{status}"
        assert_operator sleeps[0], :>=, 0.375
        assert_operator sleeps[0], :<=, 0.625
      end
    end
    [400, 401, 402, 403, 404, 501].each do |status|
      with_api(->(_r, _n) { { status: status, json: { "error" => "x" } } }) do |gvr, api|
        record_sleeps(gvr)
        assert_raises(APIError) { gvr.gender_by_name("Alex", "Valen") }
        assert_equal 1, api.requests.size, "status #{status}"
      end
    end
  end

  def test_the_wait_between_retries
    100.times do
      assert_includes 0.375..0.625, Core.backoff(0)
      assert_includes 0.75..1.25, Core.backoff(1)
      assert_includes 6.0..10.0, Core.backoff(4)
      assert_includes 6.0..10.0, Core.backoff(10)
    end
    assert_equal 3.0, Core.retry_delay({ "retry-after" => "3" }, 0)
    assert_equal 1.5, Core.retry_delay({ "retry-after" => "1.5" }, 0)
    assert_equal 60.0, Core.retry_delay({ "retry-after" => "3600" }, 0)
    assert_includes 8.0..10.5, Core.retry_delay({ "retry-after" => (Time.now + 10).httpdate }, 0)
    assert_includes 0.375..0.625, Core.retry_delay({ "retry-after" => (Time.now - 100).httpdate }, 0)
    assert_includes 0.375..0.625, Core.retry_delay({ "retry-after" => "-5" }, 0)
    assert_includes 0.375..0.625, Core.retry_delay({ "retry-after" => "soon" }, 0)
    assert_includes 0.75..1.25, Core.retry_delay({}, 1)
  end

  def test_retries_really_wait
    with_api(->(_r, count) { count == 1 ? { status: 503, json: {}, headers: { "retry-after" => "0.3" } } : { json: NAME_OK } }) do |gvr, _api|
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      gvr.gender_by_name("Alex", "Valen")
      assert_operator Process.clock_gettime(Process::CLOCK_MONOTONIC) - started, :>=, 0.3
    end
  end

  def test_no_retry_for_a_400_and_max_retries_0_turns_retries_off
    with_api(->(_r, _n) { { status: 400, json: { "error" => "Last name is required" } } }) do |gvr, api|
      assert_raises(BadRequestError) { gvr.gender_by_name("Alex", "Valen") }
      assert_equal 1, api.requests.size
    end
    with_api(->(_r, _n) { { status: 503, json: { "error" => "busy" }, headers: { "retry-after" => "0" } } }) do |gvr, api|
      assert_raises(InternalServerError) { gvr.gender_by_name("Alex", "Valen", max_retries: 0) }
      assert_equal 1, api.requests.size
      assert_raises(InternalServerError) { gvr.gender_by_name("Alex", "Valen", max_retries: 1) }
      assert_equal 3, api.requests.size
      assert_raises(InternalServerError) { gvr.gender_by_name("Alex", "Valen") }
      assert_equal 6, api.requests.size
    end
  end

  def test_a_dropped_connection_is_retried_then_reported_as_a_connection_error
    with_api(->(_r, count) { count == 1 ? { drop: true } : { json: NAME_OK } }) do |gvr, api|
      sleeps = record_sleeps(gvr)
      assert_equal NAME_OK, gvr.gender_by_name("Alex", "Valen").to_h
      assert_equal 2, api.requests.size
      assert_equal 1, sleeps.size
    end

    api = MockApi.new
    dead_url = api.base_url
    api.close
    gvr = Client.new(api_key: KEY, base_url: dead_url, max_retries: 0)
    error = assert_raises(APIConnectionError) { gvr.gender_by_name("Alex", "Valen") }
    refute_kind_of APITimeoutError, error
    assert_match(%r{\ACould not reach http://127\.0\.0\.1:\d+: }, error.message)
    assert_kind_of SystemCallError, error.cause

    gvr = Client.new(api_key: KEY, base_url: dead_url)
    sleeps = record_sleeps(gvr)
    assert_raises(APIConnectionError) { gvr.voice_age(bytes(wav_bytes)) }
    assert_equal 2, sleeps.size
  end

  def test_a_slow_answer_times_out_without_a_retry
    with_api(->(_r, _n) { { json: NAME_OK, delay: 1.5 } }) do |gvr, api|
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      error = assert_raises(APITimeoutError) { gvr.gender_by_name("Alex", "Valen", timeout: 0.2) }
      assert_operator Process.clock_gettime(Process::CLOCK_MONOTONIC) - started, :<, 1.2
      assert_kind_of APIConnectionError, error
      assert_equal "No response within 0.2 s.", error.message
      assert_equal 1, api.requests.size
    end
    with_api(->(_r, _n) { { json: NAME_OK, delay: 1.5 } }, timeout: 0.2) do |gvr, api|
      assert_raises(APITimeoutError) { gvr.voice_age(bytes(wav_bytes)) }
      assert_equal 1, api.requests.size
    end
  end

  def test_a_success_response_that_is_not_json_is_an_api_error_and_an_empty_one_is_empty
    with_api(->(_r, _n) { { text: "<html>ok</html>" } }) do |gvr, _api|
      error = assert_raises(APIError) { gvr.gender_by_name("Alex", "Valen") }
      assert_instance_of APIError, error
      assert_equal 200, error.status
      assert_equal "<html>ok</html>", error.body
    end
    with_api(->(_r, _n) { { text: "[1,2]" } }) do |gvr, _api|
      assert_equal 200, assert_raises(APIError) { gvr.gender_by_name("Alex", "Valen") }.status
    end
    with_api(->(_r, _n) { { text: "" } }) do |gvr, _api|
      result = gvr.gender_by_name("Alex", "Valen")
      assert_equal({}, result.to_h)
      assert_nil result.gender
      refute result.success?
    end
  end

  def test_extra_headers_are_sent_but_never_replace_the_key_and_base_url_may_end_with_a_slash
    api = MockApi.new { { json: NAME_OK } }
    gvr = Client.new(api_key: KEY, base_url: "#{api.base_url}/", headers: { "X-Trace" => "abc", "APIKEY" => "other", "content-type" => "text/plain", "user-agent" => "my-app/2" })
    gvr.gender_by_name("Alex", "Valen")
    gvr.voice_age(bytes(wav_bytes))
    assert_equal "/v1/voice-gender-recognition/api/name", api.requests[0].path
    api.requests.each do |request|
      assert_equal KEY, request.headers["apikey"]
      assert_equal "abc", request.headers["x-trace"]
      assert_equal "my-app/2", request.headers["user-agent"]
      %w[apikey content-type user-agent].each do |name|
        assert_equal 1, request.header_lines.count { |header, _| header.downcase == name }, name
      end
    end
    assert_equal "application/json", api.requests[0].headers["content-type"]
    assert_equal wav_bytes, form_of(api.requests[1])["file"][:data]
  ensure
    api&.close
  end

  def test_redirects_are_not_followed
    with_api(->(_r, _n) { { status: 308, text: "", headers: { "location" => "https://elsewhere.example/v1" } } }) do |gvr, api|
      error = assert_raises(APIError) { gvr.gender_by_name("Alex", "Valen") }
      assert_instance_of APIError, error
      assert_equal 308, error.status
      assert_equal "The API redirected to https://elsewhere.example/v1. Check base_url.", error.message
      assert_equal 1, api.requests.size
    end
  end

  def test_the_name_sent_always_ends_in_an_extension_the_api_accepts
    with_api do |gvr, api|
      wav = wav_bytes
      gvr.voice_age(bytes(wav), filename: "voice.wave")
      gvr.voice_age(bytes(wav), filename: "upload.bin")
      gvr.voice_age(bytes("OggS\0\0\0\0", filename: "clip.oga"))
      gvr.voice_age(temp_file("call.2024", wav))
      gvr.voice_age(temp_file("video.MP4", [0, 0, 0, 0x20].pack("C*") + "ftypisom"))
      gvr.gender_by_image(bytes(JPEG), filename: "photo.jfif")
      gvr.validate_csv(bytes("ID3,lastName\nAlex,Valen\n"))
      gvr.validate_csv(bytes("firstName,lastName\n"), filename: "people.txt")
      files = api.requests.map { |request| form_of(request)["file"].values_at(:filename, :content_type) }
      assert_equal [
        ["voice.wave.wav", "audio/wav"], ["upload.bin.wav", "audio/wav"], ["clip.oga.ogg", "audio/ogg"],
        ["call.2024.wav", "audio/wav"], ["video.MP4", "audio/mp4"], ["photo.jfif.jpg", "image/jpeg"],
        ["names.csv", "text/csv"], ["people.txt.csv", "text/csv"]
      ], files
    end
  end

  def test_the_content_type_table_and_the_first_bytes
    {
      "a.wav" => "audio/wav", "a.MP3" => "audio/mpeg", "a.m4a" => "audio/mp4", "a.flac" => "audio/flac", "a.ogg" => "audio/ogg",
      "a.opus" => "audio/opus", "a.webm" => "audio/webm", "a.aac" => "audio/aac", "a.amr" => "audio/amr", "a.3gp" => "audio/3gpp",
      "a.aiff" => "audio/aiff", "a.au" => "audio/basic", "a.mka" => "audio/x-matroska", "a.jpg" => "image/jpeg", "a.jpeg" => "image/jpeg",
      "a.png" => "image/png", "a.webp" => "image/webp", "a.bmp" => "image/bmp", "a.gif" => "image/gif", "a.csv" => "text/csv", "a.xyz" => nil, "a" => nil
    }.each { |name, type| type.nil? ? assert_nil(Files.type_from_name(name), name) : assert_equal(type, Files.type_from_name(name), name) }
    pad = "\0".b * 12
    {
      "RIFF\0\0\0\0WEBP" => "image/webp", "fLaC" => "audio/flac", "FORM\0\0\0\0AIFF" => "audio/aiff", "#!AMR\n" => "audio/amr",
      "ID3\x03" => "audio/mpeg", "\x1A\x45\xDF\xA3".b => "audio/webm", "\x30\x26\xB2\x75".b => "audio/x-ms-wma", "GIF89a" => "image/gif",
      "\xFF\xF1\x50\x80".b => "audio/aac", "\xFF\xFB\x90\x00".b => "audio/mpeg"
    }.each { |head, type| assert_equal type, Files.sniff(head.b + pad, :audio), head.inspect }
    assert_equal "image/bmp", Files.sniff("BM".b + pad, :image)
    assert_nil Files.sniff("BM".b + pad, :audio)
    assert_nil Files.sniff("\0\0\0\x20ftypisom".b, :image)
    assert_nil Files.sniff("RIFF\0\0\0\0AVI ".b, :audio)
    assert_nil Files.sniff("ab".b, :audio)
  end

  def test_process_csv_does_not_retry_unless_asked
    with_api(->(_r, _n) { { status: 503, json: { "error" => "busy" }, headers: { "retry-after" => "0" } } }, max_retries: 2) do |gvr, api|
      csv = bytes(CSV_IN)
      assert_raises(InternalServerError) { gvr.process_csv(csv) }
      assert_equal 1, api.requests.size
      assert_raises(InternalServerError) { gvr.process_csv(csv, response_format: "csv") }
      assert_equal 2, api.requests.size
      assert_raises(InternalServerError) { gvr.process_csv(csv, max_retries: 1) }
      assert_equal 4, api.requests.size
      assert_raises(InternalServerError) { gvr.validate_csv(csv) }
      assert_equal 7, api.requests.size
    end
  end

  def test_an_error_on_the_csv_text_call_is_still_a_typed_error
    with_api(->(_r, _n) { { status: 400, json: QUOTA } }) do |gvr, _api|
      error = assert_raises(QuotaExceededError) { gvr.process_csv(bytes(CSV_IN), response_format: "csv") }
      assert_equal "RATE_LIMIT_EXCEEDED", error.code
    end
  end

  def test_a_403_from_a_proxy_is_not_reported_as_a_key_problem
    with_api(->(_r, _n) { { status: 403, text: "Forbidden" } }) do |gvr, _api|
      error = assert_raises(BadRequestError) { gvr.gender_by_name("Alex", "Valen") }
      refute_kind_of AuthenticationError, error
      assert_equal 403, error.status
    end
  end
end
