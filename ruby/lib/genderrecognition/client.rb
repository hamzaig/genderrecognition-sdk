# frozen_string_literal: true

require "json"

module GenderRecognition
  DEFAULT_BASE_URL = "https://api.genderrecognition.com"
  # Environment variable read when no api_key is given.
  API_KEY_ENV = "GENDERRECOGNITION_API_KEY"
  # Seconds to wait for each attempt.
  DEFAULT_TIMEOUT = 300
  DEFAULT_MAX_RETRIES = 2
  VOICE_MODELS = %w[v1 v2 v3].freeze

  # Client for the GenderRecognition.com API.
  #
  #   gvr = GenderRecognition::Client.new # reads GENDERRECOGNITION_API_KEY
  #   result = gvr.gender_by_name("Alex", "Morgan")
  #
  # Results are model estimates, not facts about a person. Every call uses
  # credits from your key: see each method.
  #
  # Every method also takes `timeout:` (seconds for each attempt) and
  # `max_retries:`, which override the client's settings for that call.
  class Client
    # @param api_key [String, nil] your API key. Defaults to the GENDERRECOGNITION_API_KEY environment variable.
    # @param base_url [String, nil] defaults to https://api.genderrecognition.com
    # @param timeout [Numeric] seconds to wait for each attempt. Default 300 (5 minutes).
    # @param max_retries [Integer] retries after a connection error or HTTP 408, 429, 500, 502, 503, 504.
    #   Default 2. process_csv does not retry unless asked per call.
    # @param headers [Hash] extra headers sent with every request
    def initialize(api_key: nil, base_url: nil, timeout: DEFAULT_TIMEOUT, max_retries: DEFAULT_MAX_RETRIES, headers: {})
      key = (api_key.nil? ? ENV.fetch(API_KEY_ENV, "") : api_key).to_s.strip
      if key.empty?
        raise Error, "Missing API key. Pass api_key: or set the #{API_KEY_ENV} environment variable. " \
                     "Get a free key at https://www.genderrecognition.com/key"
      end
      raise ArgumentError, "api_key must not contain line breaks." if key.match?(/[\r\n]/)

      url = (base_url.nil? || base_url.to_s.strip.empty? ? DEFAULT_BASE_URL : base_url.to_s).strip.sub(%r{/+\z}, "")
      raise ArgumentError, "base_url must be an http or https URL." unless url.match?(%r{\Ahttps?://[^/\s]+}i)
      raise ArgumentError, "headers must be a Hash." unless headers.is_a?(Hash)

      @core = Core.new(
        api_key: key, base_url: url, timeout: Client.check_timeout(timeout),
        max_retries: Client.check_retries(max_retries), headers: headers.dup
      )
    end

    def inspect # never show the key
      "#<#{self.class.name} base_url=#{@core.base_url.inspect}>"
    end

    # Account ------------------------------------------------------------------

    # Checks your API key and returns the credits left (`remaining_requests`). Uses no credits.
    # @return [AccountResult]
    def account(timeout: nil, max_retries: nil)
      timeout = Client.check_timeout(timeout) unless timeout.nil?
      max_retries = Client.check_retries(max_retries) unless max_retries.nil?
      AccountResult.new(@core.send_request("/v1/account", nil, nil, timeout: timeout, max_retries: max_retries))
    end

    # Names --------------------------------------------------------------------

    # Gender most often associated with a name. `last_name` is optional here (the other
    # name calls need it). A name cannot tell a person's gender identity. Uses 1 credit.
    # @return [GenderByNameResult]
    def gender_by_name(first_name, last_name = nil, timeout: nil, max_retries: nil)
      json(GenderByNameResult, "/v1/voice-gender-recognition/api/name", name_body(first_name, last_name, false), timeout, max_retries)
    end

    # Typical age associated with a first and last name: a rough statistical estimate,
    # not a person's age. Uses 1 credit.
    # @return [AgeByNameResult]
    def age_by_name(first_name, last_name, timeout: nil, max_retries: nil)
      json(AgeByNameResult, "/v1/voice-gender-recognition/api/age", name_body(first_name, last_name), timeout, max_retries)
    end

    # Ethnic-origin association of a name. Statistical only: never use it to classify
    # or treat a person. Uses 1 credit.
    # @return [EthnicityByNameResult]
    def ethnicity_by_name(first_name, last_name, timeout: nil, max_retries: nil)
      json(EthnicityByNameResult, "/v1/voice-gender-recognition/api/ethnicity", name_body(first_name, last_name), timeout, max_retries)
    end

    # Language most associated with a first and last name. Uses 1 credit.
    # @return [LanguageByNameResult]
    def language_by_name(first_name, last_name, timeout: nil, max_retries: nil)
      json(LanguageByNameResult, "/v1/voice-gender-recognition/api/language", name_body(first_name, last_name), timeout, max_retries)
    end

    # Voice ----------------------------------------------------------------------

    # Voice gender (female or male; v2 and v3 answer unknown when there is no clear
    # speech) from a recording. `model`: "v1" (default), "v2" whole-clip analysis, or
    # "v3" speaker-aware analysis for calls. Uses 5 credits; "v3" uses 10.
    # @return [GenderByVoiceResult]
    def gender_by_voice(file, model: "v1", filename: nil, timeout: nil, max_retries: nil)
      model = model.to_s
      raise ArgumentError, "model must be one of #{VOICE_MODELS.join(", ")}." unless VOICE_MODELS.include?(model)

      path = model == "v1" ? "/v1/voice-gender-recognition/api" : "/v1/voice-gender-recognition/api/#{model}"
      upload(GenderByVoiceResult, path, [["file", file, :audio, filename]], timeout, max_retries)
    end

    # Voice gender (v1 model) from a public http(s) audio URL. The API downloads the
    # file itself: up to 10 MB, 3 redirects and 20 seconds. The result has `gender`
    # but no `confidence`. Uses 5 credits.
    # @return [GenderByVoiceResult]
    def gender_by_voice_url(url, timeout: nil, max_retries: nil)
      href = url.to_s.strip
      raise ArgumentError, "url must be an http or https URL." unless href.match?(%r{\Ahttps?://\S+\z}i)

      json(GenderByVoiceResult, "/v1/voice-gender-recognition/api/url", { "url" => href }, timeout, max_retries)
    end

    # Speaker's age in years from a recording, with female, male and child profile
    # probabilities. Not an age verification. Uses 5 credits.
    # @return [VoiceAgeResult]
    def voice_age(file, filename: nil, timeout: nil, max_retries: nil)
      upload(VoiceAgeResult, "/v1/voice-age/api", [["file", file, :audio, filename]], timeout, max_retries)
    end

    # Whether a recording is likely real or AI-generated or cloned, with probabilities.
    # A signal, not proof. Uses 5 credits.
    # @return [DeepfakeVoiceResult]
    def deepfake_voice_detection(file, filename: nil, timeout: nil, max_retries: nil)
      upload(DeepfakeVoiceResult, "/v1/deep-voice-fake/api", [["file", file, :audio, filename]], timeout, max_retries)
    end

    # Emotion expressed in a speech recording, with a score per emotion. Uses 5 credits.
    # @return [SpeechEmotionResult]
    def speech_emotion(file, filename: nil, timeout: nil, max_retries: nil)
      upload(SpeechEmotionResult, "/v1/speech-emotion/api", [["file", file, :audio, filename]], timeout, max_retries)
    end

    # Technical quality of a recording: speech, noise, loudness, clipping and an
    # overall score. Uses 5 credits.
    # @return [AudioQualityResult]
    def audio_quality(file, filename: nil, timeout: nil, max_retries: nil)
      upload(AudioQualityResult, "/v1/audio/quality/api", [["file", file, :audio, filename]], timeout, max_retries)
    end

    # Whether two recordings are the same speaker, with a similarity score. Uses 5 credits.
    # @return [SpeakerVerificationResult]
    def speaker_verification(reference, candidate, timeout: nil, max_retries: nil)
      parts = [["reference", reference, :audio, nil], ["candidate", candidate, :audio, nil]]
      upload(SpeakerVerificationResult, "/v1/speaker-verification/api", parts, timeout, max_retries)
    end

    # Images ---------------------------------------------------------------------

    # Male or female label with a score for each face or body in a photo (JPEG, PNG,
    # WebP, BMP, GIF). Uses 5 credits.
    # @return [GenderByImageResult]
    def gender_by_image(file, filename: nil, timeout: nil, max_retries: nil)
      upload(GenderByImageResult, "/v1/image-gender/api", [["file", file, :image, filename]], timeout, max_retries)
    end

    # Apparent age in years of each face or person in a photo. Not an age
    # verification. Uses 5 credits.
    # @return [AgeByImageResult]
    def age_by_image(file, filename: nil, timeout: nil, max_retries: nil)
      upload(AgeByImageResult, "/v1/image-gender/api/age", [["file", file, :image, filename]], timeout, max_retries)
    end

    # CSV ------------------------------------------------------------------------

    # Checks a CSV of names (columns firstName/first_name and lastName/last_name) and
    # returns its row count and headers. Uses no credits. Raises QuotaExceededError
    # when the key has fewer credits left than the file has rows.
    # @return [CsvValidationResult]
    def validate_csv(file, filename: nil, timeout: nil, max_retries: nil)
      upload(CsvValidationResult, "/v1/voice-gender-recognition/api/csv/validate", [["file", file, :csv, filename]], timeout, max_retries)
    end

    # Gender, age, ethnicity and language for every row of a CSV of names. Uses one
    # credit per row; a file with more rows than the key has credits left is refused.
    #
    # Rows are processed one after another, so a large file takes a while: keep files
    # small enough to finish within `timeout`. A retry would start the whole file
    # again from the first row, so this method does not retry unless you pass
    # `max_retries`.
    #
    # @param response_format [String, Symbol] "json" (default) returns a CsvProcessResult;
    #   "csv" returns the results as CSV text.
    # @return [CsvProcessResult, String]
    def process_csv(file, response_format: "json", filename: nil, timeout: nil, max_retries: nil)
      format = response_format.to_s
      raise ArgumentError, 'response_format must be "json" or "csv".' unless %w[json csv].include?(format)

      parts = [["file", file, :csv, filename]]
      retries = max_retries.nil? ? 0 : max_retries
      path = "/v1/voice-gender-recognition/api/csv"
      if format == "csv"
        upload(nil, path, parts, timeout, retries, fields: { "responseFormat" => "csv" }, accept: "text/csv, application/json", as_text: true)
      else
        upload(CsvProcessResult, path, parts, timeout, retries)
      end
    end

    # @api private
    def self.check_timeout(value)
      unless value.is_a?(Numeric) && value.real? && value.to_f.finite? && value.positive?
        raise ArgumentError, "timeout must be a number of seconds above 0."
      end

      value
    end

    # @api private
    def self.check_retries(value)
      raise ArgumentError, "max_retries must be a whole number of 0 or more." unless value.is_a?(Integer) && value >= 0

      value
    end

    private

    def json(type, path, payload, timeout, max_retries)
      timeout = Client.check_timeout(timeout) unless timeout.nil?
      max_retries = Client.check_retries(max_retries) unless max_retries.nil?
      type.new(@core.send_request(path, JSON.generate(payload), "application/json", timeout: timeout, max_retries: max_retries))
    end

    def upload(type, path, parts, timeout, max_retries, fields: {}, accept: "application/json", as_text: false)
      timeout = Client.check_timeout(timeout) unless timeout.nil?
      max_retries = Client.check_retries(max_retries) unless max_retries.nil?
      prepared = parts.map { |field, input, kind, filename| Files.prepare(input, kind, field, filename) }
      body, content_type = Files.encode_multipart(prepared, fields)
      answer = @core.send_request(path, body, content_type, accept: accept, as_text: as_text, timeout: timeout, max_retries: max_retries)
      as_text ? answer : type.new(answer)
    end

    def name_body(first_name, last_name, needs_last_name = true)
      unless first_name.is_a?(String) && (last_name.nil? || last_name.is_a?(String))
        raise ArgumentError, "Pass the name as two Strings: first_name, last_name."
      end

      first = first_name.strip
      last = last_name.to_s.strip
      raise ArgumentError, "first_name is required." if first.empty?
      return { "firstName" => first, "lastName" => last } unless last.empty?
      raise ArgumentError, "last_name is required: this call needs both names." if needs_last_name

      { "firstName" => first }
    end
  end
end
