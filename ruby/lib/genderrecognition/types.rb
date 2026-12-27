# frozen_string_literal: true

module GenderRecognition
  # A read-only view of a JSON object from the API. Known fields have reader
  # methods; every field, including ones added to the API later, is available
  # with #[] and #to_h.
  class Model
    class << self
      # @api private
      def fields
        @fields ||= superclass.respond_to?(:fields) ? superclass.fields.dup : {}
      end

      # @api private
      # Declares a reader for the JSON field `key`. `type` is a Model class for
      # a nested object, or [Model class] for a list of objects.
      def field(name, key = name.to_s, type = nil)
        fields[name] = [key, type]
        define_method(name) { @values[name] }
      end
    end

    # @param raw [Hash] the parsed JSON object
    def initialize(raw)
      @raw = Model.deep_freeze(raw.is_a?(Hash) ? raw : {})
      @values = self.class.fields.to_h { |name, (key, type)| [name, Model.convert(@raw[key], type)] }.freeze
      freeze
    end

    # The API's JSON for this object, unchanged, as a frozen Hash with String keys.
    def to_h
      @raw
    end
    alias raw to_h

    # The value of a JSON field by its name in the API, for example result["remainingRequests"].
    def [](key)
      @raw[key.to_s]
    end

    def key?(key)
      @raw.key?(key.to_s)
    end

    def dig(key, *rest)
      @raw.dig(key.to_s, *rest)
    end

    def ==(other)
      other.class == self.class && other.to_h == @raw
    end
    alias eql? ==

    def hash
      [self.class, @raw].hash
    end

    def inspect
      "#<#{self.class.name} #{@raw.inspect}>"
    end

    # @api private
    def self.convert(value, type)
      case type
      when nil then value
      when Array then value.is_a?(Array) ? value.map { |item| item.is_a?(Hash) ? type.first.new(item) : item }.freeze : [].freeze
      else value.is_a?(Hash) ? type.new(value) : nil
      end
    end

    # @api private
    def self.deep_freeze(value)
      case value
      when Hash then value.each { |key, item| deep_freeze(key) && deep_freeze(item) }
      when Array then value.each { |item| deep_freeze(item) }
      end
      value.freeze
    end
  end

  # Fields most successful responses share. The API may add fields over time.
  class Result < Model
    field :success
    # Credits left on the key, as recorded when this request reserved its quota.
    field :remaining_requests, "remainingRequests"
    # Explanation when no estimate could be made, for example when no clear speech was found.
    field :message

    def success?
      success == true
    end
  end

  # `remaining_requests` is the number of credits left on the key.
  class AccountResult < Result
  end

  class GenderByNameResult < Result
    field :name
    # "Male", "Female", "Unisex" or "unknown".
    field :gender
    # 0-100.
    field :confidence
  end

  class AgeByNameResult < Result
    field :name
    # Typical age in years associated with the name.
    field :age
    # 0-100.
    field :confidence
  end

  class EthnicityByNameResult < Result
    field :name
    # nil when no estimate could be made.
    field :ethnicity
    # 0-100; 0 when there is no estimate.
    field :confidence
  end

  class LanguageByNameResult < Result
    field :name
    field :language
    # 0-100.
    field :confidence
  end

  class GenderByVoiceResult < Result
    # "female", "male" or "unknown". "unknown" (v2 and v3 models) means no clear speech was found.
    field :gender
    # 0-100. Not sent for gender_by_voice_url.
    field :confidence
    # A note the URL endpoint adds when a request was slow.
    field :info
  end

  # Voice profile probabilities, 0-100.
  class VoiceProfileProbabilities < Model
    field :male
    field :female
    field :child
  end

  class VoiceAgeResult < Result
    field :estimated_age_years
    # 0-100.
    field :confidence
    field :probabilities, "probabilities", VoiceProfileProbabilities
  end

  class DeepfakeProbabilities < Model
    field :real
    field :fake
  end

  class DeepfakeVoiceResult < Result
    # "real" or "fake".
    field :prediction
    # 0-100.
    field :confidence
    field :probabilities, "probabilities", DeepfakeProbabilities
  end

  class SpeechEmotionResult < Result
    # "angry", "disgusted", "fearful", "happy", "neutral", "other", "sad" or "surprised".
    field :predicted_emotion
    # 0-100.
    field :confidence
    # Score per emotion, 0-100, as a Hash.
    field :expressions
  end

  class AudioQualityResult < Result
    class Speech < Model
      field :detected
      field :duration
      # The percentage of the file that is speech, 0-100.
      field :ratio
    end

    # nil values when background noise can't be measured.
    class Noise < Model
      # "low", "medium" or "high".
      field :level
      field :snr_db
    end

    class Volume < Model
      field :too_quiet
      # Loudness in dBFS; 0 is the loudest possible level.
      field :rms_dbfs
    end

    class Clipping < Model
      field :detected
      field :ratio
    end

    class Audio < Model
      field :duration
      field :sample_rate
      field :channels
    end

    # Overall perceptual quality, 0-100. nil when no speech is detected.
    field :quality_score
    # "excellent", "good", "fair" or "poor". nil when quality_score is nil.
    field :quality_label
    # Predicted mean opinion score, 1-5 (higher is better). nil when no speech is detected.
    field :mos_score
    field :speech, "speech", Speech
    field :noise, "noise", Noise
    field :volume, "volume", Volume
    field :clipping, "clipping", Clipping
    field :audio, "audio", Audio
  end

  class AudioInfo < Model
    field :duration
    field :sample_rate
  end

  class SpeakerVerificationResult < Result
    field :same_speaker
    # 0-100.
    field :similarity
    # Similarity at or above which the recordings count as the same speaker.
    field :threshold
    field :reference_audio, "reference_audio", AudioInfo
    field :candidate_audio, "candidate_audio", AudioInfo

    def same_speaker?
      same_speaker == true
    end
  end

  class ImageGenderDetection < Model
    # "face" or "person".
    field :category
    # "female" or "male".
    field :gender
    # 0-100.
    field :probability
  end

  class GenderByImageResult < Result
    field :detections, "detections", [ImageGenderDetection]
  end

  class ImageAgeDetection < Model
    # Apparent age in years.
    field :age
    # Confidence of the detection, 0-100.
    field :probability
  end

  class AgeByImageResult < Result
    field :detections, "detections", [ImageAgeDetection]
  end

  class CsvInfo < Model
    # Data rows, header excluded.
    field :row_count, "rowCount"
    field :headers
    # Up to the first five data rows, as Hashes.
    field :sample_data, "sampleData"
  end

  class CsvUserInfo < Model
    field :remaining_requests, "remainingRequests"
    # Always true here: a file with too many rows is a QuotaExceededError instead.
    field :can_process, "canProcess"
  end

  class CsvValidationResult < Result
    field :csv_info, "csvInfo", CsvInfo
    field :user_info, "userInfo", CsvUserInfo
  end

  # A row of the input, with its own column names (read them with #[]), plus the estimates.
  class CsvRow < Model
    # Set when the row could not be processed; the estimates are then nil.
    field :error
    field :gender
    field :gender_probability, "genderProbability"
    field :age
    field :age_probability, "ageProbability"
    field :ethnicity
    field :ethnicity_probability, "ethnicityProbability"
    field :language
    field :language_probability, "languageProbability"

    def first_name
      self["firstName"] || self["first_name"]
    end

    def last_name
      self["lastName"] || self["last_name"]
    end
  end

  class CsvSummary < Model
    field :total_rows, "totalRows"
    field :processed_rows, "processedRows"
    field :remaining_requests, "remainingRequests"
  end

  class CsvProcessResult < Result
    field :data, "data", [CsvRow]
    field :summary, "summary", CsvSummary
  end
end
