/// A decoded JSON object.
typedef Json = Map<String, dynamic>;

String? _string(Object? value) => value is String ? value : null;

num? _num(Object? value) => value is num ? value : null;

bool? _bool(Object? value) => value is bool ? value : null;

int? _int(Object? value) {
  if (value is int) return value;
  if (value is double && value.isFinite && value == value.truncateToDouble()) {
    return value.toInt();
  }
  return null;
}

Json _map(Object? value) => value is Map
    ? value.map((key, item) => MapEntry('$key', item))
    : const <String, dynamic>{};

List<Json> _maps(Object? value) => List.unmodifiable([
      if (value is List)
        for (final item in value)
          if (item is Map) _map(item),
    ]);

Map<String, num> _nums(Object? value) => Map.unmodifiable({
      if (value is Map)
        for (final entry in value.entries)
          if (entry.value is num) '${entry.key}': entry.value as num,
    });

/// Fields most successful responses share.
///
/// Every result keeps the API's JSON in [raw], so a field the API adds later
/// can be read before this package knows about it. A field the API leaves
/// out, or sends with another type, is `null`.
abstract class ApiResult {
  /// Reads the shared fields from the API's JSON.
  ApiResult(Json json)
      : raw = Map.unmodifiable(json),
        success = json['success'] == true,
        remainingRequests = _int(json['remainingRequests']),
        message = _string(json['message']);

  /// The API's JSON response, unchanged.
  final Json raw;

  /// Whether the API reported success.
  final bool success;

  /// Credits left on the key, as recorded when this request reserved its
  /// quota.
  final int? remainingRequests;

  /// Explanation when no estimate could be made, for example when no clear
  /// speech was found.
  final String? message;

  @override
  String toString() => raw.toString();
}

/// The answer from `account()`: [remainingRequests] is the number of credits
/// left on the key.
class AccountResult extends ApiResult {
  /// Reads the API's JSON. Unknown fields are ignored.
  AccountResult.fromJson(super.json);
}

/// The estimate from `genderByName()`.
class GenderByNameResult extends ApiResult {
  /// Reads the API's JSON. Unknown fields are ignored.
  GenderByNameResult.fromJson(super.json)
      : name = _string(json['name']),
        gender = _string(json['gender']),
        confidence = _num(json['confidence']);

  /// The name the estimate is for.
  final String? name;

  /// `Male`, `Female`, `Unisex` or `unknown`.
  final String? gender;

  /// 0–100.
  final num? confidence;
}

/// The estimate from `ageByName()`.
class AgeByNameResult extends ApiResult {
  /// Reads the API's JSON. Unknown fields are ignored.
  AgeByNameResult.fromJson(super.json)
      : name = _string(json['name']),
        age = _num(json['age']),
        confidence = _num(json['confidence']);

  /// The name the estimate is for.
  final String? name;

  /// Typical age in years associated with the name.
  final num? age;

  /// 0–100.
  final num? confidence;
}

/// The estimate from `ethnicityByName()`.
class EthnicityByNameResult extends ApiResult {
  /// Reads the API's JSON. Unknown fields are ignored.
  EthnicityByNameResult.fromJson(super.json)
      : name = _string(json['name']),
        ethnicity = _string(json['ethnicity']),
        confidence = _num(json['confidence']);

  /// The name the estimate is for.
  final String? name;

  /// `null` when no estimate could be made.
  final String? ethnicity;

  /// 0–100; 0 when there is no estimate.
  final num? confidence;
}

/// The estimate from `languageByName()`.
class LanguageByNameResult extends ApiResult {
  /// Reads the API's JSON. Unknown fields are ignored.
  LanguageByNameResult.fromJson(super.json)
      : name = _string(json['name']),
        language = _string(json['language']),
        confidence = _num(json['confidence']);

  /// The name the estimate is for.
  final String? name;

  /// The language most associated with the name.
  final String? language;

  /// 0–100.
  final num? confidence;
}

/// The estimate from `genderByVoice()` and `genderByVoiceUrl()`.
class GenderByVoiceResult extends ApiResult {
  /// Reads the API's JSON. Unknown fields are ignored.
  GenderByVoiceResult.fromJson(super.json)
      : gender = _string(json['gender']),
        confidence = _num(json['confidence']),
        info = _string(json['info']);

  /// `female`, `male` or, with the v2 and v3 models when no clear speech was
  /// found, `unknown`.
  final String? gender;

  /// 0–100. Not sent by `genderByVoiceUrl()`.
  final num? confidence;

  /// A note the URL endpoint adds when a request was slow.
  final String? info;
}

/// The estimate from `voiceAge()`.
class VoiceAgeResult extends ApiResult {
  /// Reads the API's JSON. Unknown fields are ignored.
  VoiceAgeResult.fromJson(super.json)
      : estimatedAgeYears = _num(json['estimated_age_years']),
        confidence = _num(json['confidence']),
        probabilities = _nums(json['probabilities']);

  /// The API's `estimated_age_years`.
  final num? estimatedAgeYears;

  /// 0–100.
  final num? confidence;

  /// Voice profile probabilities (`male`, `female`, `child`), 0–100.
  final Map<String, num> probabilities;
}

/// The estimate from `deepfakeVoiceDetection()`.
class DeepfakeVoiceResult extends ApiResult {
  /// Reads the API's JSON. Unknown fields are ignored.
  DeepfakeVoiceResult.fromJson(super.json)
      : prediction = _string(json['prediction']),
        confidence = _num(json['confidence']),
        probabilities = _nums(json['probabilities']);

  /// `real` or `fake`.
  final String? prediction;

  /// 0–100.
  final num? confidence;

  /// Probabilities for `real` and `fake`.
  final Map<String, num> probabilities;
}

/// The estimate from `speechEmotion()`.
class SpeechEmotionResult extends ApiResult {
  /// Reads the API's JSON. Unknown fields are ignored.
  SpeechEmotionResult.fromJson(super.json)
      : predictedEmotion = _string(json['predicted_emotion']),
        confidence = _num(json['confidence']),
        expressions = _nums(json['expressions']);

  /// The API's `predicted_emotion`: `angry`, `disgusted`, `fearful`, `happy`,
  /// `neutral`, `other`, `sad` or `surprised`.
  final String? predictedEmotion;

  /// 0–100.
  final num? confidence;

  /// Score per emotion, 0–100.
  final Map<String, num> expressions;
}

/// The speech found in a recording.
class SpeechInfo {
  /// Reads the API's JSON. Unknown fields are ignored.
  SpeechInfo.fromJson(Json json)
      : detected = _bool(json['detected']),
        duration = _num(json['duration']),
        ratio = _num(json['ratio']);

  /// Whether speech was found.
  final bool? detected;

  /// Seconds of speech.
  final num? duration;

  /// The percentage of the file that is speech, 0–100.
  final num? ratio;
}

/// The background noise of a recording.
class NoiseInfo {
  /// Reads the API's JSON. Unknown fields are ignored.
  NoiseInfo.fromJson(Json json)
      : level = _string(json['level']),
        snrDb = _num(json['snr_db']);

  /// `low`, `medium` or `high`; `null` when noise can't be measured.
  final String? level;

  /// The API's `snr_db`: signal-to-noise ratio in dB.
  final num? snrDb;
}

/// The loudness of a recording.
class VolumeInfo {
  /// Reads the API's JSON. Unknown fields are ignored.
  VolumeInfo.fromJson(Json json)
      : tooQuiet = _bool(json['too_quiet']),
        rmsDbfs = _num(json['rms_dbfs']);

  /// The API's `too_quiet`.
  final bool? tooQuiet;

  /// The API's `rms_dbfs`: loudness in dBFS; 0 is the loudest possible level.
  final num? rmsDbfs;
}

/// The clipping in a recording.
class ClippingInfo {
  /// Reads the API's JSON. Unknown fields are ignored.
  ClippingInfo.fromJson(Json json)
      : detected = _bool(json['detected']),
        ratio = _num(json['ratio']);

  /// Whether clipping was found.
  final bool? detected;

  /// The share of clipped samples.
  final num? ratio;
}

/// Technical facts about an audio file.
class AudioInfo {
  /// Reads the API's JSON. Unknown fields are ignored.
  AudioInfo.fromJson(Json json)
      : raw = Map.unmodifiable(json),
        duration = _num(json['duration']),
        sampleRate = _num(json['sample_rate']),
        channels = _int(json['channels']);

  /// The API's JSON for this file, unchanged.
  final Json raw;

  /// Length in seconds.
  final num? duration;

  /// The API's `sample_rate`, in Hz.
  final num? sampleRate;

  /// Number of channels, where the API sends it.
  final int? channels;
}

/// The measurements from `audioQuality()`.
class AudioQualityResult extends ApiResult {
  /// Reads the API's JSON. Unknown fields are ignored.
  AudioQualityResult.fromJson(super.json)
      : qualityScore = _num(json['quality_score']),
        qualityLabel = _string(json['quality_label']),
        mosScore = _num(json['mos_score']),
        speech = SpeechInfo.fromJson(_map(json['speech'])),
        noise = NoiseInfo.fromJson(_map(json['noise'])),
        volume = VolumeInfo.fromJson(_map(json['volume'])),
        clipping = ClippingInfo.fromJson(_map(json['clipping'])),
        audio = AudioInfo.fromJson(_map(json['audio']));

  /// The API's `quality_score`: overall perceptual quality, 0–100. `null`
  /// when no speech is detected.
  final num? qualityScore;

  /// The API's `quality_label`: `excellent`, `good`, `fair` or `poor`.
  final String? qualityLabel;

  /// The API's `mos_score`: predicted mean opinion score, 1–5 (higher is
  /// better). `null` when no speech is detected.
  final num? mosScore;

  /// The speech found.
  final SpeechInfo speech;

  /// The background noise.
  final NoiseInfo noise;

  /// The loudness.
  final VolumeInfo volume;

  /// The clipping.
  final ClippingInfo clipping;

  /// The audio file itself.
  final AudioInfo audio;
}

/// The comparison from `speakerVerification()`.
class SpeakerVerificationResult extends ApiResult {
  /// Reads the API's JSON. Unknown fields are ignored.
  SpeakerVerificationResult.fromJson(super.json)
      : sameSpeaker = _bool(json['same_speaker']),
        similarity = _num(json['similarity']),
        threshold = _num(json['threshold']),
        referenceAudio = AudioInfo.fromJson(_map(json['reference_audio'])),
        candidateAudio = AudioInfo.fromJson(_map(json['candidate_audio']));

  /// The API's `same_speaker`.
  final bool? sameSpeaker;

  /// 0–100.
  final num? similarity;

  /// Similarity at or above which the recordings count as the same speaker.
  final num? threshold;

  /// The API's `reference_audio`.
  final AudioInfo referenceAudio;

  /// The API's `candidate_audio`.
  final AudioInfo candidateAudio;
}

/// One face or person found by `genderByImage()`.
class ImageGenderDetection {
  /// Reads the API's JSON. Unknown fields are ignored.
  ImageGenderDetection.fromJson(Json json)
      : raw = Map.unmodifiable(json),
        category = _string(json['category']),
        gender = _string(json['gender']),
        probability = _num(json['probability']);

  /// The API's JSON for this detection, unchanged.
  final Json raw;

  /// `face` or `person`.
  final String? category;

  /// `female` or `male`.
  final String? gender;

  /// 0–100.
  final num? probability;
}

/// The estimates from `genderByImage()`.
class GenderByImageResult extends ApiResult {
  /// Reads the API's JSON. Unknown fields are ignored.
  GenderByImageResult.fromJson(super.json)
      : detections = List.unmodifiable(
          _maps(json['detections']).map(ImageGenderDetection.fromJson),
        );

  /// One entry per face or person found.
  final List<ImageGenderDetection> detections;
}

/// One face or person found by `ageByImage()`.
class ImageAgeDetection {
  /// Reads the API's JSON. Unknown fields are ignored.
  ImageAgeDetection.fromJson(Json json)
      : raw = Map.unmodifiable(json),
        age = _num(json['age']),
        probability = _num(json['probability']);

  /// The API's JSON for this detection, unchanged.
  final Json raw;

  /// Apparent age in years.
  final num? age;

  /// Confidence of the detection, 0–100.
  final num? probability;
}

/// The estimates from `ageByImage()`.
class AgeByImageResult extends ApiResult {
  /// Reads the API's JSON. Unknown fields are ignored.
  AgeByImageResult.fromJson(super.json)
      : detections = List.unmodifiable(
          _maps(json['detections']).map(ImageAgeDetection.fromJson),
        );

  /// One entry per face or person found.
  final List<ImageAgeDetection> detections;
}

/// What `validateCsv()` found in the file.
class CsvInfo {
  /// Reads the API's JSON. Unknown fields are ignored.
  CsvInfo.fromJson(Json json)
      : rowCount = _int(json['rowCount']),
        headers = List.unmodifiable([
          if (json['headers'] is List)
            for (final header in json['headers'] as List<dynamic>) '$header',
        ]),
        sampleData = _maps(json['sampleData']);

  /// Data rows, header excluded.
  final int? rowCount;

  /// The column names.
  final List<String> headers;

  /// Up to the first five data rows.
  final List<Json> sampleData;
}

/// What `validateCsv()` says about the key.
class CsvUserInfo {
  /// Reads the API's JSON. Unknown fields are ignored.
  CsvUserInfo.fromJson(Json json)
      : remainingRequests = _int(json['remainingRequests']),
        canProcess = _bool(json['canProcess']);

  /// Credits left on the key.
  final int? remainingRequests;

  /// Always `true` here: a file with too many rows is a
  /// `QuotaExceededException` instead.
  final bool? canProcess;
}

/// The answer from `validateCsv()`.
class CsvValidationResult extends ApiResult {
  /// Reads the API's JSON. Unknown fields are ignored.
  CsvValidationResult.fromJson(super.json)
      : csvInfo = CsvInfo.fromJson(_map(json['csvInfo'])),
        userInfo = CsvUserInfo.fromJson(_map(json['userInfo']));

  /// The file's rows and headers.
  final CsvInfo csvInfo;

  /// The key's credits.
  final CsvUserInfo userInfo;
}

/// A row of the input, with its own columns in [raw], plus the estimates.
class CsvRow {
  /// Reads the API's JSON. Unknown fields are ignored.
  CsvRow.fromJson(Json json)
      : raw = Map.unmodifiable(json),
        firstName = _string(json['firstName'] ?? json['first_name']),
        lastName = _string(json['lastName'] ?? json['last_name']),
        error = _string(json['error']),
        gender = _string(json['gender']),
        genderProbability = _num(json['genderProbability']),
        age = _num(json['age']),
        ageProbability = _num(json['ageProbability']),
        ethnicity = _string(json['ethnicity']),
        ethnicityProbability = _num(json['ethnicityProbability']),
        language = _string(json['language']),
        languageProbability = _num(json['languageProbability']);

  /// Every column of the row, unchanged.
  final Json raw;

  /// The `firstName` or `first_name` column.
  final String? firstName;

  /// The `lastName` or `last_name` column.
  final String? lastName;

  /// Set when the row could not be processed; the estimates are then `null`.
  final String? error;

  /// Gender estimate.
  final String? gender;

  /// 0–100.
  final num? genderProbability;

  /// Age estimate in years.
  final num? age;

  /// 0–100.
  final num? ageProbability;

  /// Ethnicity estimate.
  final String? ethnicity;

  /// 0–100.
  final num? ethnicityProbability;

  /// Language estimate.
  final String? language;

  /// 0–100.
  final num? languageProbability;
}

/// The totals from `processCsv()`.
class CsvSummary {
  /// Reads the API's JSON. Unknown fields are ignored.
  CsvSummary.fromJson(Json json)
      : raw = Map.unmodifiable(json),
        totalRows = _int(json['totalRows']),
        processedRows = _int(json['processedRows']),
        remainingRequests = _int(json['remainingRequests']);

  /// The API's JSON for the summary, unchanged.
  final Json raw;

  /// Rows in the file.
  final int? totalRows;

  /// Rows that were processed.
  final int? processedRows;

  /// Credits left on the key.
  final int? remainingRequests;
}

/// The answer from `processCsv()`.
class CsvProcessResult extends ApiResult {
  /// Reads the API's JSON. Unknown fields are ignored.
  CsvProcessResult.fromJson(super.json)
      : data = List.unmodifiable(_maps(json['data']).map(CsvRow.fromJson)),
        summary = CsvSummary.fromJson(_map(json['summary']));

  /// One entry per row of the file.
  final List<CsvRow> data;

  /// The totals.
  final CsvSummary summary;
}
