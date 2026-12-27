<?php

declare(strict_types=1);

namespace GenderRecognition;

use GenderRecognition\Exception\GenderRecognitionError;
use GenderRecognition\Internal\Core;
use GenderRecognition\Internal\Files;

/**
 * Client for the GenderRecognition.com API.
 *
 * ```php
 * use GenderRecognition\GenderRecognition;
 *
 * $gvr = new GenderRecognition(); // reads GENDERRECOGNITION_API_KEY
 * $result = $gvr->genderByName('Alex', 'Morgan');
 * ```
 *
 * Every method returns the API's JSON response as an array, unchanged; the
 * `@return` shapes list the documented fields, and the API may add more.
 * Results are model estimates, not facts about a person. Every call uses
 * credits from your key; each method says how many.
 *
 * File methods take a local path (`string` or `\SplFileInfo`), an open stream
 * resource, or a {@see FileInput} (for a string of bytes, or to set a name).
 *
 * Every method also takes `timeout` (seconds for each attempt) and
 * `maxRetries`, which replace the client's settings for that call.
 */
final class GenderRecognition
{
    /** Version of this package. */
    public const VERSION = '1.1.0';

    public const DEFAULT_BASE_URL = 'https://api.genderrecognition.com';

    /** Environment variable read when no `apiKey` is given. */
    public const API_KEY_ENV = 'GENDERRECOGNITION_API_KEY';

    /** Models of `genderByVoice()`. */
    public const VOICE_MODELS = ['v1', 'v2', 'v3'];

    private readonly Core $core;

    /**
     * @param string|null $apiKey Your API key. Defaults to the `GENDERRECOGNITION_API_KEY` environment variable.
     * @param string|null $baseUrl Defaults to `https://api.genderrecognition.com`.
     * @param float $timeout Seconds to wait for each attempt. Default 300 (5 minutes).
     * @param int $maxRetries Retries after a connection error or HTTP 408, 429, 500, 502, 503, 504. Default 2.
     *     `processCsv()` does not retry unless asked per call.
     * @param array<string, string> $headers Extra headers sent with every request.
     *
     * @throws GenderRecognitionError When there is no API key.
     * @throws \InvalidArgumentException When an option is not valid.
     */
    public function __construct(
        #[\SensitiveParameter]
        ?string $apiKey = null,
        ?string $baseUrl = null,
        float $timeout = 300.0,
        int $maxRetries = 2,
        array $headers = [],
    ) {
        $key = trim($apiKey ?? self::readEnv(self::API_KEY_ENV) ?? '');
        if ($key === '') {
            throw new GenderRecognitionError(
                'Missing API key. Pass apiKey or set the ' . self::API_KEY_ENV . ' environment variable. '
                . 'Get a free key at https://www.genderrecognition.com/key'
            );
        }
        if (preg_match('/[\x00-\x1f\x7f]/', $key) === 1) {
            throw new \InvalidArgumentException('apiKey must not contain line breaks or other control characters.');
        }

        $url = rtrim(trim($baseUrl ?? ''), '/');
        if ($url === '') {
            $url = self::DEFAULT_BASE_URL;
        }
        if (preg_match('~^https?://[^/\s]+~i', $url) !== 1 || preg_match('/[\x00-\x20\x7f]/', $url) === 1) {
            throw new \InvalidArgumentException('baseUrl must be an http or https URL.');
        }

        $extra = [];
        foreach ($headers as $name => $value) {
            if (!is_string($name) || preg_match('/^[A-Za-z0-9!#$%&\'*+.^_`|~-]+$/', $name) !== 1) {
                throw new \InvalidArgumentException('headers must be an array of header name => value, with valid header names.');
            }
            if (!is_scalar($value) || preg_match('/[\r\n\0]/', (string) $value) === 1) {
                throw new \InvalidArgumentException("The value of header {$name} must be a string without line breaks.");
            }
            $extra[$name] = (string) $value;
        }

        $this->core = new Core($key, $url, Core::checkTimeout($timeout), Core::checkRetries($maxRetries), $extra);
    }

    // Names --------------------------------------------------------------------

    /**
     * Gender most often associated with a name. `$lastName` is optional here (the other
     * name calls need it). A name cannot tell a person's gender identity. Uses 1 credit.
     *
     * @return array{
     *     success: bool,
     *     name: string,
     *     gender: string,
     *     confidence: int|float,
     *     remainingRequests?: int,
     *     message?: string,
     *     ...
     * } `gender` is `Male`, `Female`, `Unisex` or `unknown`; `confidence` is 0-100.
     */
    public function genderByName(string $firstName, ?string $lastName = null, ?float $timeout = null, ?int $maxRetries = null): array
    {
        return $this->json('/v1/voice-gender-recognition/api/name', self::nameBody($firstName, $lastName, false), $timeout, $maxRetries);
    }

    /**
     * Typical age associated with a first and last name: a rough statistical estimate,
     * not a person's age. Uses 1 credit.
     *
     * @return array{
     *     success: bool,
     *     name: string,
     *     age: int|float,
     *     confidence: int|float,
     *     remainingRequests?: int,
     *     message?: string,
     *     ...
     * } `age` is in years; `confidence` is 0-100.
     */
    public function ageByName(string $firstName, string $lastName, ?float $timeout = null, ?int $maxRetries = null): array
    {
        return $this->json('/v1/voice-gender-recognition/api/age', self::nameBody($firstName, $lastName), $timeout, $maxRetries);
    }

    /**
     * Ethnic-origin association of a name. Statistical only: never use it to classify
     * or treat a person. Uses 1 credit.
     *
     * @return array{
     *     success: bool,
     *     name: string,
     *     ethnicity: string|null,
     *     confidence: int|float,
     *     remainingRequests?: int,
     *     message?: string,
     *     ...
     * } `ethnicity` is `null` when no estimate could be made; `confidence` is 0-100, and 0 then.
     */
    public function ethnicityByName(string $firstName, string $lastName, ?float $timeout = null, ?int $maxRetries = null): array
    {
        return $this->json('/v1/voice-gender-recognition/api/ethnicity', self::nameBody($firstName, $lastName), $timeout, $maxRetries);
    }

    /**
     * Language most associated with a first and last name. Uses 1 credit.
     *
     * @return array{
     *     success: bool,
     *     name: string,
     *     language: string,
     *     confidence: int|float,
     *     remainingRequests?: int,
     *     message?: string,
     *     ...
     * } `confidence` is 0-100.
     */
    public function languageByName(string $firstName, string $lastName, ?float $timeout = null, ?int $maxRetries = null): array
    {
        return $this->json('/v1/voice-gender-recognition/api/language', self::nameBody($firstName, $lastName), $timeout, $maxRetries);
    }

    // Voice ----------------------------------------------------------------------

    /**
     * Voice gender (female or male; v2 and v3 answer unknown when there is no clear
     * speech) from a recording. Uses 5 credits; model `v3` uses 10.
     *
     * @param string|\SplFileInfo|FileInput|resource $file A path, a stream or a FileInput.
     * @param string $model `v1` (default), `v2` whole-clip analysis, or `v3` speaker-aware
     *     analysis for calls and interviews.
     * @param string|null $filename File name with extension to send, for example `call.wav`.
     *     Replaces the input's own name.
     *
     * @return array{
     *     success: bool,
     *     gender: string,
     *     confidence?: int|float,
     *     remainingRequests?: int,
     *     message?: string,
     *     ...
     * } `gender` is `female`, `male` or `unknown` (no clear speech found); `confidence` is 0-100.
     */
    public function genderByVoice(mixed $file, string $model = 'v1', ?string $filename = null, ?float $timeout = null, ?int $maxRetries = null): array
    {
        if (!in_array($model, self::VOICE_MODELS, true)) {
            throw new \InvalidArgumentException('model must be one of ' . implode(', ', self::VOICE_MODELS) . '.');
        }
        $path = $model === 'v1' ? '/v1/voice-gender-recognition/api' : "/v1/voice-gender-recognition/api/{$model}";

        return $this->upload($path, [['file', $file, Files::AUDIO, $filename]], $timeout, $maxRetries);
    }

    /**
     * Voice gender (v1 model) from a public http(s) audio URL. The API downloads the
     * file itself: up to 10 MB, 3 redirects and 20 seconds. Uses 5 credits.
     *
     * @return array{
     *     success: bool,
     *     gender: string,
     *     info?: string,
     *     remainingRequests?: int,
     *     message?: string,
     *     ...
     * } `gender` is `female` or `male`. There is no `confidence`. `info` is a note the API adds
     *     when a request was slow.
     */
    public function genderByVoiceUrl(string $url, ?float $timeout = null, ?int $maxRetries = null): array
    {
        $href = trim($url);
        if (preg_match('~^https?://\S+$~i', $href) !== 1) {
            throw new \InvalidArgumentException('url must be an http or https URL.');
        }

        return $this->json('/v1/voice-gender-recognition/api/url', ['url' => $href], $timeout, $maxRetries);
    }

    /**
     * Speaker's age in years from a recording, with female, male and child profile
     * probabilities. Not an age verification. Uses 5 credits.
     *
     * @param string|\SplFileInfo|FileInput|resource $file A path, a stream or a FileInput.
     * @param string|null $filename File name with extension to send. Replaces the input's own name.
     *
     * @return array{
     *     success: bool,
     *     estimated_age_years: int|float,
     *     confidence: int|float,
     *     probabilities: array{male: int|float, female: int|float, child: int|float, ...},
     *     remainingRequests?: int,
     *     message?: string,
     *     ...
     * } `confidence` and the voice profile `probabilities` are 0-100.
     */
    public function voiceAge(mixed $file, ?string $filename = null, ?float $timeout = null, ?int $maxRetries = null): array
    {
        return $this->upload('/v1/voice-age/api', [['file', $file, Files::AUDIO, $filename]], $timeout, $maxRetries);
    }

    /**
     * Whether a recording is likely real or AI-generated or cloned, with probabilities.
     * A signal, not proof. Uses 5 credits.
     *
     * @param string|\SplFileInfo|FileInput|resource $file A path, a stream or a FileInput.
     * @param string|null $filename File name with extension to send. Replaces the input's own name.
     *
     * @return array{
     *     success: bool,
     *     prediction: string,
     *     confidence?: int|float,
     *     probabilities: array{real?: int|float, fake?: int|float, ...},
     *     remainingRequests?: int,
     *     message?: string,
     *     ...
     * } `prediction` is `real` or `fake`; `confidence` and `probabilities` are 0-100.
     */
    public function deepfakeVoiceDetection(mixed $file, ?string $filename = null, ?float $timeout = null, ?int $maxRetries = null): array
    {
        return $this->upload('/v1/deep-voice-fake/api', [['file', $file, Files::AUDIO, $filename]], $timeout, $maxRetries);
    }

    /**
     * Emotion expressed in a speech recording, with a score per emotion. Uses 5 credits.
     *
     * @param string|\SplFileInfo|FileInput|resource $file A path, a stream or a FileInput.
     * @param string|null $filename File name with extension to send. Replaces the input's own name.
     *
     * @return array{
     *     success: bool,
     *     predicted_emotion: string,
     *     confidence: int|float,
     *     expressions: array<string, int|float>,
     *     remainingRequests?: int,
     *     message?: string,
     *     ...
     * } `predicted_emotion` is `angry`, `disgusted`, `fearful`, `happy`, `neutral`, `other`, `sad`
     *     or `surprised`; `confidence` and the score per emotion in `expressions` are 0-100.
     */
    public function speechEmotion(mixed $file, ?string $filename = null, ?float $timeout = null, ?int $maxRetries = null): array
    {
        return $this->upload('/v1/speech-emotion/api', [['file', $file, Files::AUDIO, $filename]], $timeout, $maxRetries);
    }

    /**
     * Technical quality of a recording: speech, noise, loudness, clipping and an
     * overall score. Uses 5 credits.
     *
     * @param string|\SplFileInfo|FileInput|resource $file A path, a stream or a FileInput.
     * @param string|null $filename File name with extension to send. Replaces the input's own name.
     *
     * @return array{
     *     success: bool,
     *     quality_score: int|float|null,
     *     quality_label: string|null,
     *     mos_score: int|float|null,
     *     speech: array{detected: bool, duration: int|float, ratio: int|float|null, ...},
     *     noise: array{level: string|null, snr_db: int|float|null, ...},
     *     volume: array{too_quiet: bool, rms_dbfs: int|float, ...},
     *     clipping: array{detected: bool, ratio: int|float|null, ...},
     *     audio: array{duration: int|float, sample_rate: int, channels: int, ...},
     *     remainingRequests?: int,
     *     message?: string,
     *     ...
     * } `quality_score` is 0-100 and `quality_label` is `excellent`, `good`, `fair` or `poor`;
     *     `mos_score` is a predicted mean opinion score, 1-5. All three are `null` when no speech
     *     is detected. `speech.ratio` is the percentage of the file that is speech. `noise.level`
     *     is `low`, `medium` or `high`, or `null` when noise cannot be measured. `volume.rms_dbfs`
     *     is loudness in dBFS; 0 is the loudest possible level.
     */
    public function audioQuality(mixed $file, ?string $filename = null, ?float $timeout = null, ?int $maxRetries = null): array
    {
        return $this->upload('/v1/audio/quality/api', [['file', $file, Files::AUDIO, $filename]], $timeout, $maxRetries);
    }

    /**
     * Whether two recordings are the same speaker, with a similarity score. Uses 5 credits.
     *
     * @param string|\SplFileInfo|FileInput|resource $reference The known speaker's recording.
     * @param string|\SplFileInfo|FileInput|resource $candidate The recording to compare with it.
     *
     * @return array{
     *     success: bool,
     *     same_speaker: bool,
     *     similarity: int|float,
     *     threshold: int|float,
     *     reference_audio: array{duration: int|float, sample_rate: int, ...},
     *     candidate_audio: array{duration: int|float, sample_rate: int, ...},
     *     remainingRequests?: int,
     *     message?: string,
     *     ...
     * } `similarity` is 0-100; at or above `threshold` the recordings count as the same speaker.
     */
    public function speakerVerification(mixed $reference, mixed $candidate, ?float $timeout = null, ?int $maxRetries = null): array
    {
        return $this->upload(
            '/v1/speaker-verification/api',
            [['reference', $reference, Files::AUDIO, null], ['candidate', $candidate, Files::AUDIO, null]],
            $timeout,
            $maxRetries,
        );
    }

    // Images ---------------------------------------------------------------------

    /**
     * Male or female label with a score for each face or body in a photo (JPEG, PNG,
     * WebP, BMP, GIF). Uses 5 credits.
     *
     * @param string|\SplFileInfo|FileInput|resource $file A path, a stream or a FileInput.
     * @param string|null $filename File name with extension to send. Replaces the input's own name.
     *
     * @return array{
     *     success: bool,
     *     detections: list<array{category: string, gender: string, probability: int|float, ...}>,
     *     remainingRequests?: int,
     *     message?: string,
     *     ...
     * } For each detection, `category` is `face` or `person`, `gender` is `female` or `male`
     *     and `probability` is 0-100.
     */
    public function genderByImage(mixed $file, ?string $filename = null, ?float $timeout = null, ?int $maxRetries = null): array
    {
        return $this->upload('/v1/image-gender/api', [['file', $file, Files::IMAGE, $filename]], $timeout, $maxRetries);
    }

    /**
     * Apparent age in years of each face or person in a photo. Not an age
     * verification. Uses 5 credits.
     *
     * @param string|\SplFileInfo|FileInput|resource $file A path, a stream or a FileInput.
     * @param string|null $filename File name with extension to send. Replaces the input's own name.
     *
     * @return array{
     *     success: bool,
     *     detections: list<array{age: int|float, probability: int|float, ...}>,
     *     remainingRequests?: int,
     *     message?: string,
     *     ...
     * } For each detection, `age` is the apparent age in years and `probability` is the
     *     confidence of the detection, 0-100.
     */
    public function ageByImage(mixed $file, ?string $filename = null, ?float $timeout = null, ?int $maxRetries = null): array
    {
        return $this->upload('/v1/image-gender/api/age', [['file', $file, Files::IMAGE, $filename]], $timeout, $maxRetries);
    }

    // CSV ------------------------------------------------------------------------

    /**
     * Checks a CSV of names (columns firstName/first_name and lastName/last_name) and
     * returns its row count and headers. Uses 0 credits. Throws `QuotaExceededError`
     * when the key has fewer credits left than the file has rows.
     *
     * @param string|\SplFileInfo|FileInput|resource $file A path, a stream or a FileInput.
     * @param string|null $filename File name with extension to send. Replaces the input's own name.
     *
     * @return array{
     *     success: bool,
     *     csvInfo: array{rowCount: int, headers: list<string>, sampleData: list<array<string, string>>, ...},
     *     userInfo: array{remainingRequests: int, canProcess: bool, ...},
     *     message?: string,
     *     ...
     * } `csvInfo.rowCount` counts data rows, without the header; `sampleData` has up to the
     *     first five. `userInfo.canProcess` is always `true` here: a file with too many rows
     *     is a `QuotaExceededError` instead.
     */
    public function validateCsv(mixed $file, ?string $filename = null, ?float $timeout = null, ?int $maxRetries = null): array
    {
        return $this->upload('/v1/voice-gender-recognition/api/csv/validate', [['file', $file, Files::CSV, $filename]], $timeout, $maxRetries);
    }

    /**
     * Gender, age, ethnicity and language for every row of a CSV of names. Uses 1 credit
     * per row; a file with more rows than the key has credits left is refused.
     *
     * Rows are processed one after another, so a large file takes a while: keep files
     * small enough to finish within `timeout`. A retry would start the whole file again
     * from the first row, so this method does not retry unless you pass `maxRetries`.
     *
     * @param string|\SplFileInfo|FileInput|resource $file A path, a stream or a FileInput.
     * @param string $responseFormat `json` (default) returns an array; `csv` returns the results as CSV text.
     * @param string|null $filename File name with extension to send. Replaces the input's own name.
     *
     * @return ($responseFormat is 'csv' ? string : array{
     *     success: bool,
     *     data: list<array{
     *         error?: string,
     *         gender?: string|null,
     *         genderProbability?: int|float|null,
     *         age?: int|float|null,
     *         ageProbability?: int|float|null,
     *         ethnicity?: string|null,
     *         ethnicityProbability?: int|float|null,
     *         language?: string|null,
     *         languageProbability?: int|float|null,
     *         ...
     *     }>,
     *     summary: array{totalRows: int, processedRows: int, remainingRequests: int, ...},
     *     message?: string,
     *     ...
     * }) Each row of `data` keeps its own columns and gains the estimates. `error` is set when
     *     a row could not be processed; its estimates are then `null`.
     */
    public function processCsv(mixed $file, string $responseFormat = 'json', ?string $filename = null, ?float $timeout = null, ?int $maxRetries = null): array|string
    {
        if ($responseFormat !== 'json' && $responseFormat !== 'csv') {
            throw new \InvalidArgumentException('responseFormat must be "json" or "csv".');
        }
        $asText = $responseFormat === 'csv';

        return $this->upload(
            '/v1/voice-gender-recognition/api/csv',
            [['file', $file, Files::CSV, $filename]],
            $timeout,
            $maxRetries ?? 0,
            $asText ? ['responseFormat' => 'csv'] : [],
            $asText,
        );
    }

    // Account --------------------------------------------------------------------

    /**
     * Checks your API key and returns the credits left. Uses no credits.
     *
     * @return array{
     *     success: bool,
     *     remainingRequests: int,
     *     ...
     * } `remainingRequests` is the number of credits left on the key.
     */
    public function account(?float $timeout = null, ?int $maxRetries = null): array
    {
        return $this->core->send('/v1/account', null, null, $timeout, $maxRetries);
    }

    // Helpers --------------------------------------------------------------------

    /**
     * @param array<string, string> $body
     * @return array<mixed>
     */
    private function json(string $path, array $body, ?float $timeout, ?int $maxRetries): array
    {
        try {
            $json = json_encode($body, JSON_THROW_ON_ERROR | JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES);
        } catch (\JsonException $error) {
            throw new \InvalidArgumentException('The text to send must be valid UTF-8.', 0, $error);
        }

        return $this->core->send($path, $json, 'application/json', $timeout, $maxRetries);
    }

    /**
     * @param list<array{0: string, 1: mixed, 2: string, 3: string|null}> $parts Field, input, kind and file name.
     * @param array<string, string> $fields
     * @return ($asText is true ? string : array<mixed>)
     */
    private function upload(string $path, array $parts, ?float $timeout, ?int $maxRetries, array $fields = [], bool $asText = false): array|string
    {
        // Check the per-call settings before any file is read.
        if ($timeout !== null) {
            Core::checkTimeout($timeout);
        }
        if ($maxRetries !== null) {
            Core::checkRetries($maxRetries);
        }
        $uploads = [];
        foreach ($parts as [$field, $input, $kind, $filename]) {
            $uploads[] = Files::toUpload($input, $kind, $field, $filename);
        }
        [$body, $contentType] = Files::encodeMultipart($uploads, $fields);

        return $this->core->send($path, $body, $contentType, $timeout, $maxRetries, $asText);
    }

    /**
     * @return array<string, string>
     */
    private static function nameBody(string $firstName, ?string $lastName, bool $needsLastName = true): array
    {
        $firstName = trim($firstName);
        $lastName = trim($lastName ?? '');
        if ($firstName === '') {
            throw new \InvalidArgumentException('firstName is required.');
        }
        if ($lastName !== '') {
            return ['firstName' => $firstName, 'lastName' => $lastName];
        }
        if ($needsLastName) {
            throw new \InvalidArgumentException('lastName is required: this call needs both names.');
        }

        return ['firstName' => $firstName];
    }

    private static function readEnv(string $name): ?string
    {
        // getenv() misses variables a dotenv library put in $_ENV or $_SERVER only.
        foreach ([$_ENV[$name] ?? null, $_SERVER[$name] ?? null, getenv($name)] as $value) {
            if (is_string($value) && trim($value) !== '') {
                return $value;
            }
        }

        return null;
    }
}
