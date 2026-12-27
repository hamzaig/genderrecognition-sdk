using System;
using System.Collections.Generic;
using System.IO;
using System.Net.Http;
using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;
using GenderRecognition.Internal;

namespace GenderRecognition
{
    /// <summary>
    /// Client for the GenderRecognition.com API.
    /// <code>
    /// using var client = new GenderRecognitionClient(); // reads GENDERRECOGNITION_API_KEY
    /// GenderByNameResult result = await client.GenderByNameAsync("Alex", "Morgan");
    /// </code>
    /// Results are model estimates, not facts about a person. Every call uses your key's
    /// credits: the amount is in each method's description. The client is safe to share
    /// between threads; create one and reuse it.
    /// </summary>
    public sealed class GenderRecognitionClient : IDisposable
    {
        /// <summary>The API address used when no other is given.</summary>
        public const string DefaultBaseUrl = "https://api.genderrecognition.com";

        /// <summary>Environment variable read when no API key is given.</summary>
        public const string ApiKeyEnvironmentVariable = "GENDERRECOGNITION_API_KEY";

        /// <summary>The version of this package.</summary>
        public const string Version = Transport.Version;

        private static readonly Regex HttpUrl = new Regex(@"\Ahttps?://\S+\z", RegexOptions.IgnoreCase | RegexOptions.CultureInvariant);
        private static readonly Regex BaseUrlShape = new Regex(@"\Ahttps?://[^/\s]+", RegexOptions.IgnoreCase | RegexOptions.CultureInvariant);
        private static readonly KeyValuePair<string, string>[] NoFields = Array.Empty<KeyValuePair<string, string>>();

        private readonly Transport _transport;
        private readonly HttpClient? _ownedHttpClient;

        /// <summary>Creates a client that reads the key from the <c>GENDERRECOGNITION_API_KEY</c> environment variable.</summary>
        /// <exception cref="GenderRecognitionException">No API key was found.</exception>
        public GenderRecognitionClient()
            : this(new GenderRecognitionClientOptions())
        {
        }

        /// <summary>Creates a client with an API key.</summary>
        /// <param name="apiKey">Your API key.</param>
        /// <exception cref="GenderRecognitionException">The key is empty and the environment variable is not set.</exception>
        public GenderRecognitionClient(string apiKey)
            : this(new GenderRecognitionClientOptions { ApiKey = apiKey })
        {
        }

        /// <summary>Creates a client from options.</summary>
        /// <param name="options">The settings. Anything left out keeps its default.</param>
        /// <exception cref="GenderRecognitionException">No API key was found.</exception>
        /// <exception cref="ArgumentException">An option has a value that can't be used.</exception>
        public GenderRecognitionClient(GenderRecognitionClientOptions options)
        {
            if (options == null) throw new ArgumentNullException(nameof(options));
            string apiKey = (options.ApiKey ?? Environment.GetEnvironmentVariable(ApiKeyEnvironmentVariable) ?? "").Trim();
            if (apiKey.Length == 0)
            {
                throw new GenderRecognitionException(
                    "Missing API key. Pass an API key or set the " + ApiKeyEnvironmentVariable + " environment variable. " +
                    "Get a free key at https://www.genderrecognition.com/key");
            }
            foreach (char c in apiKey)
            {
                if (c < 0x20 || c > 0x7e) throw new GenderRecognitionException("The API key has a character that can't be sent in a header.");
            }

            string baseUrl = string.IsNullOrEmpty(options.BaseUrl) ? DefaultBaseUrl : options.BaseUrl!;
            baseUrl = baseUrl.Trim().TrimEnd('/');
            if (!BaseUrlShape.IsMatch(baseUrl)) throw new ArgumentException("BaseUrl must be an http or https URL.", nameof(options));

            TimeSpan timeout = options.Timeout.HasValue ? Transport.CheckTimeout(options.Timeout.Value, nameof(options)) : TimeSpan.FromMinutes(5);
            int maxRetries = options.MaxRetries.HasValue ? Transport.CheckRetries(options.MaxRetries.Value, nameof(options)) : 2;

            HttpClient? http = options.HttpClient;
            if (http == null)
            {
                // Redirects are not followed: a redirected POST would be resent as a GET without its body.
                var handler = new HttpClientHandler { AllowAutoRedirect = false };
                _ownedHttpClient = new HttpClient(handler, disposeHandler: true) { Timeout = System.Threading.Timeout.InfiniteTimeSpan };
                http = _ownedHttpClient;
            }
            try
            {
                _transport = new Transport(apiKey, baseUrl, timeout, maxRetries, http, new List<KeyValuePair<string, string>>(options.Headers));
            }
            catch
            {
                _ownedHttpClient?.Dispose();
                throw;
            }
        }

        /// <summary>Releases the client's own connections. An <see cref="HttpClient"/> you passed in is left open.</summary>
        public void Dispose()
        {
            _ownedHttpClient?.Dispose();
        }

        // Names ------------------------------------------------------------------

        /// <summary>
        /// Gender most often associated with a name. <paramref name="lastName"/> is optional here (the
        /// other name calls need it). A name cannot tell a person's gender identity. Uses 1 credit.
        /// </summary>
        /// <param name="firstName">Given name, for example "Alex".</param>
        /// <param name="lastName">Family name, for example "Morgan". Optional.</param>
        /// <param name="options">Timeout and retries for this call.</param>
        /// <param name="cancellationToken">Cancels the call.</param>
        public Task<GenderByNameResult> GenderByNameAsync(string firstName, string? lastName = null, RequestOptions? options = null, CancellationToken cancellationToken = default)
        {
            return JsonAsync<GenderByNameResult>("/v1/voice-gender-recognition/api/name", NameBody(firstName, lastName, false), options, cancellationToken);
        }

        /// <summary>Typical age associated with a first and last name: a rough statistical estimate, not a person's age. Uses 1 credit.</summary>
        /// <param name="firstName">Given name, for example "Alex".</param>
        /// <param name="lastName">Family name, for example "Morgan".</param>
        /// <param name="options">Timeout and retries for this call.</param>
        /// <param name="cancellationToken">Cancels the call.</param>
        public Task<AgeByNameResult> AgeByNameAsync(string firstName, string lastName, RequestOptions? options = null, CancellationToken cancellationToken = default)
        {
            return JsonAsync<AgeByNameResult>("/v1/voice-gender-recognition/api/age", NameBody(firstName, lastName, true), options, cancellationToken);
        }

        /// <summary>Ethnic-origin association of a name. Statistical only: never use it to classify or treat a person. Uses 1 credit.</summary>
        /// <param name="firstName">Given name, for example "Alex".</param>
        /// <param name="lastName">Family name, for example "Morgan".</param>
        /// <param name="options">Timeout and retries for this call.</param>
        /// <param name="cancellationToken">Cancels the call.</param>
        public Task<EthnicityByNameResult> EthnicityByNameAsync(string firstName, string lastName, RequestOptions? options = null, CancellationToken cancellationToken = default)
        {
            return JsonAsync<EthnicityByNameResult>("/v1/voice-gender-recognition/api/ethnicity", NameBody(firstName, lastName, true), options, cancellationToken);
        }

        /// <summary>Language most associated with a first and last name. Uses 1 credit.</summary>
        /// <param name="firstName">Given name, for example "Alex".</param>
        /// <param name="lastName">Family name, for example "Morgan".</param>
        /// <param name="options">Timeout and retries for this call.</param>
        /// <param name="cancellationToken">Cancels the call.</param>
        public Task<LanguageByNameResult> LanguageByNameAsync(string firstName, string lastName, RequestOptions? options = null, CancellationToken cancellationToken = default)
        {
            return JsonAsync<LanguageByNameResult>("/v1/voice-gender-recognition/api/language", NameBody(firstName, lastName, true), options, cancellationToken);
        }

        // Voice ------------------------------------------------------------------

        /// <summary>
        /// Voice gender (female or male; v2 and v3 answer unknown when there is no clear speech)
        /// from a recording. Uses 5 credits; the v3 model uses 10.
        /// </summary>
        /// <param name="file">The recording: a path, bytes or a stream.</param>
        /// <param name="model"><see cref="VoiceModel.V1"/> (default), <see cref="VoiceModel.V2"/> whole-clip analysis, or <see cref="VoiceModel.V3"/> speaker-aware analysis for calls.</param>
        /// <param name="options">Timeout and retries for this call.</param>
        /// <param name="cancellationToken">Cancels the call.</param>
        public Task<GenderByVoiceResult> GenderByVoiceAsync(FileInput file, VoiceModel model = VoiceModel.V1, RequestOptions? options = null, CancellationToken cancellationToken = default)
        {
            string path;
            switch (model)
            {
                case VoiceModel.V1: path = "/v1/voice-gender-recognition/api"; break;
                case VoiceModel.V2: path = "/v1/voice-gender-recognition/api/v2"; break;
                case VoiceModel.V3: path = "/v1/voice-gender-recognition/api/v3"; break;
                default: throw new ArgumentOutOfRangeException(nameof(model), "model must be one of V1, V2, V3.");
            }
            return SingleAsync<GenderByVoiceResult>(path, file, UploadKind.Audio, options, cancellationToken);
        }

        /// <summary>
        /// Voice gender (v1 model) from a public http(s) audio URL. The API downloads the file
        /// itself: up to 10 MB, 3 redirects and 20 seconds. The result has a gender but no
        /// confidence. Uses 5 credits.
        /// </summary>
        /// <param name="url">The http or https address of the audio file.</param>
        /// <param name="options">Timeout and retries for this call.</param>
        /// <param name="cancellationToken">Cancels the call.</param>
        public Task<GenderByVoiceResult> GenderByVoiceUrlAsync(string url, RequestOptions? options = null, CancellationToken cancellationToken = default)
        {
            string href = (url ?? "").Trim();
            if (!HttpUrl.IsMatch(href)) throw new ArgumentException("url must be an http or https URL.", nameof(url));
            return JsonAsync<GenderByVoiceResult>("/v1/voice-gender-recognition/api/url", new Dictionary<string, string> { ["url"] = href }, options, cancellationToken);
        }

        /// <inheritdoc cref="GenderByVoiceUrlAsync(string, RequestOptions, CancellationToken)"/>
        public Task<GenderByVoiceResult> GenderByVoiceUrlAsync(Uri url, RequestOptions? options = null, CancellationToken cancellationToken = default)
        {
            if (url == null) throw new ArgumentNullException(nameof(url));
            return GenderByVoiceUrlAsync(url.IsAbsoluteUri ? url.AbsoluteUri : url.OriginalString, options, cancellationToken);
        }

        /// <summary>Speaker's age in years from a recording, with female, male and child profile probabilities. Not an age verification. Uses 5 credits.</summary>
        /// <param name="file">The recording: a path, bytes or a stream.</param>
        /// <param name="options">Timeout and retries for this call.</param>
        /// <param name="cancellationToken">Cancels the call.</param>
        public Task<VoiceAgeResult> VoiceAgeAsync(FileInput file, RequestOptions? options = null, CancellationToken cancellationToken = default)
        {
            return SingleAsync<VoiceAgeResult>("/v1/voice-age/api", file, UploadKind.Audio, options, cancellationToken);
        }

        /// <summary>Whether a recording is likely real or AI-generated or cloned, with probabilities. A signal, not proof. Uses 5 credits.</summary>
        /// <param name="file">The recording: a path, bytes or a stream.</param>
        /// <param name="options">Timeout and retries for this call.</param>
        /// <param name="cancellationToken">Cancels the call.</param>
        public Task<DeepfakeVoiceResult> DeepfakeVoiceDetectionAsync(FileInput file, RequestOptions? options = null, CancellationToken cancellationToken = default)
        {
            return SingleAsync<DeepfakeVoiceResult>("/v1/deep-voice-fake/api", file, UploadKind.Audio, options, cancellationToken);
        }

        /// <summary>Emotion expressed in a speech recording, with a score per emotion. Uses 5 credits.</summary>
        /// <param name="file">The recording: a path, bytes or a stream.</param>
        /// <param name="options">Timeout and retries for this call.</param>
        /// <param name="cancellationToken">Cancels the call.</param>
        public Task<SpeechEmotionResult> SpeechEmotionAsync(FileInput file, RequestOptions? options = null, CancellationToken cancellationToken = default)
        {
            return SingleAsync<SpeechEmotionResult>("/v1/speech-emotion/api", file, UploadKind.Audio, options, cancellationToken);
        }

        /// <summary>Technical quality of a recording: speech, noise, loudness, clipping and an overall score. Uses 5 credits.</summary>
        /// <param name="file">The recording: a path, bytes or a stream.</param>
        /// <param name="options">Timeout and retries for this call.</param>
        /// <param name="cancellationToken">Cancels the call.</param>
        public Task<AudioQualityResult> AudioQualityAsync(FileInput file, RequestOptions? options = null, CancellationToken cancellationToken = default)
        {
            return SingleAsync<AudioQualityResult>("/v1/audio/quality/api", file, UploadKind.Audio, options, cancellationToken);
        }

        /// <summary>Whether two recordings are the same speaker, with a similarity score. Uses 5 credits.</summary>
        /// <param name="reference">The recording of the known speaker.</param>
        /// <param name="candidate">The recording to compare with it.</param>
        /// <param name="options">Timeout and retries for this call.</param>
        /// <param name="cancellationToken">Cancels the call.</param>
        public Task<SpeakerVerificationResult> SpeakerVerificationAsync(FileInput reference, FileInput candidate, RequestOptions? options = null, CancellationToken cancellationToken = default)
        {
            if (reference == null) throw new ArgumentNullException(nameof(reference));
            if (candidate == null) throw new ArgumentNullException(nameof(candidate));
            var parts = new[]
            {
                new Part("reference", reference, UploadKind.Audio),
                new Part("candidate", candidate, UploadKind.Audio),
            };
            return ParsedUploadAsync<SpeakerVerificationResult>("/v1/speaker-verification/api", parts, options, cancellationToken);
        }

        // Images -----------------------------------------------------------------

        /// <summary>Male or female label with a score for each face or body in a photo (JPEG, PNG, WebP, BMP, GIF). Uses 5 credits.</summary>
        /// <param name="file">The photo: a path, bytes or a stream.</param>
        /// <param name="options">Timeout and retries for this call.</param>
        /// <param name="cancellationToken">Cancels the call.</param>
        public Task<GenderByImageResult> GenderByImageAsync(FileInput file, RequestOptions? options = null, CancellationToken cancellationToken = default)
        {
            return SingleAsync<GenderByImageResult>("/v1/image-gender/api", file, UploadKind.Image, options, cancellationToken);
        }

        /// <summary>Apparent age in years of each face or person in a photo. Not an age verification. Uses 5 credits.</summary>
        /// <param name="file">The photo: a path, bytes or a stream.</param>
        /// <param name="options">Timeout and retries for this call.</param>
        /// <param name="cancellationToken">Cancels the call.</param>
        public Task<AgeByImageResult> AgeByImageAsync(FileInput file, RequestOptions? options = null, CancellationToken cancellationToken = default)
        {
            return SingleAsync<AgeByImageResult>("/v1/image-gender/api/age", file, UploadKind.Image, options, cancellationToken);
        }

        // CSV --------------------------------------------------------------------

        /// <summary>
        /// Checks a CSV of names (columns firstName/first_name and lastName/last_name) and
        /// returns its row count and headers. Uses no credits. Throws
        /// <see cref="QuotaExceededException"/> when the key has fewer credits left than rows.
        /// </summary>
        /// <param name="file">The CSV file: a path, bytes or a stream.</param>
        /// <param name="options">Timeout and retries for this call.</param>
        /// <param name="cancellationToken">Cancels the call.</param>
        public Task<CsvValidationResult> ValidateCsvAsync(FileInput file, RequestOptions? options = null, CancellationToken cancellationToken = default)
        {
            return SingleAsync<CsvValidationResult>("/v1/voice-gender-recognition/api/csv/validate", file, UploadKind.Csv, options, cancellationToken);
        }

        /// <summary>
        /// Gender, age, ethnicity and language for every row of a CSV of names. Uses 1 credit
        /// per row; a file with more rows than the key has credits left is refused.
        /// <para>
        /// Rows are processed one after another, so a large file takes a while: keep files
        /// small enough to finish within the timeout. A retry would start the whole file
        /// again from the first row, so this method does not retry unless you set
        /// <see cref="RequestOptions.MaxRetries"/>.
        /// </para>
        /// </summary>
        /// <param name="file">The CSV file: a path, bytes or a stream.</param>
        /// <param name="options">Timeout and retries for this call.</param>
        /// <param name="cancellationToken">Cancels the call.</param>
        public async Task<CsvProcessResult> ProcessCsvAsync(FileInput file, RequestOptions? options = null, CancellationToken cancellationToken = default)
        {
            ApiResponse response = await CsvAsync(file, false, options, cancellationToken).ConfigureAwait(false);
            return Parse<CsvProcessResult>(response);
        }

        /// <summary>
        /// The same as <see cref="ProcessCsvAsync(FileInput, RequestOptions, CancellationToken)"/>,
        /// but returns the results as CSV text. Uses 1 credit per row and does not retry
        /// unless you set <see cref="RequestOptions.MaxRetries"/>.
        /// </summary>
        /// <param name="file">The CSV file: a path, bytes or a stream.</param>
        /// <param name="options">Timeout and retries for this call.</param>
        /// <param name="cancellationToken">Cancels the call.</param>
        public async Task<string> ProcessCsvAsTextAsync(FileInput file, RequestOptions? options = null, CancellationToken cancellationToken = default)
        {
            ApiResponse response = await CsvAsync(file, true, options, cancellationToken).ConfigureAwait(false);
            return response.Text;
        }

        // Account ----------------------------------------------------------------

        /// <summary>Checks your API key and returns the credits left. Uses no credits.</summary>
        /// <param name="options">Timeout and retries for this call.</param>
        /// <param name="cancellationToken">Cancels the call.</param>
        /// <exception cref="AuthenticationException">The key is not valid.</exception>
        public async Task<AccountResult> AccountAsync(RequestOptions? options = null, CancellationToken cancellationToken = default)
        {
            CheckOptions(options);
            ApiResponse response = await _transport
                .SendAsync("/v1/account", null, null, false, options?.Timeout, options?.MaxRetries, cancellationToken)
                .ConfigureAwait(false);
            return Parse<AccountResult>(response);
        }

        // Helpers ----------------------------------------------------------------

        private readonly struct Part
        {
            internal Part(string field, FileInput input, UploadKind kind)
            {
                Field = field;
                Input = input;
                Kind = kind;
            }

            internal string Field { get; }

            internal FileInput Input { get; }

            internal UploadKind Kind { get; }
        }

        private Task<ApiResponse> CsvAsync(FileInput file, bool asText, RequestOptions? options, CancellationToken cancellationToken)
        {
            if (file == null) throw new ArgumentNullException(nameof(file));
            var request = new RequestOptions { Timeout = options?.Timeout, MaxRetries = options?.MaxRetries ?? 0 };
            KeyValuePair<string, string>[] fields = asText
                ? new[] { new KeyValuePair<string, string>("responseFormat", "csv") }
                : NoFields;
            return UploadAsync("/v1/voice-gender-recognition/api/csv", new[] { new Part("file", file, UploadKind.Csv) }, fields, asText, request, cancellationToken);
        }

        private async Task<T> JsonAsync<T>(string path, Dictionary<string, string> body, RequestOptions? options, CancellationToken cancellationToken)
            where T : class
        {
            CheckOptions(options);
            byte[] payload = JsonSerializer.SerializeToUtf8Bytes(body);
            ApiResponse response = await _transport
                .SendAsync(path, payload, "application/json", false, options?.Timeout, options?.MaxRetries, cancellationToken)
                .ConfigureAwait(false);
            return Parse<T>(response);
        }

        private Task<T> SingleAsync<T>(string path, FileInput file, UploadKind kind, RequestOptions? options, CancellationToken cancellationToken)
            where T : class
        {
            if (file == null) throw new ArgumentNullException(nameof(file));
            return ParsedUploadAsync<T>(path, new[] { new Part("file", file, kind) }, options, cancellationToken);
        }

        private async Task<T> ParsedUploadAsync<T>(string path, Part[] parts, RequestOptions? options, CancellationToken cancellationToken)
            where T : class
        {
            ApiResponse response = await UploadAsync(path, parts, NoFields, false, options, cancellationToken).ConfigureAwait(false);
            return Parse<T>(response);
        }

        private async Task<ApiResponse> UploadAsync(string path, Part[] parts, KeyValuePair<string, string>[] fields, bool asText, RequestOptions? options, CancellationToken cancellationToken)
        {
            CheckOptions(options);
            var uploads = new List<Upload>(parts.Length);
            foreach (Part part in parts)
            {
                uploads.Add(await Uploads.ToUploadAsync(part.Input, part.Kind, part.Field, cancellationToken).ConfigureAwait(false));
            }
            byte[] payload = Multipart.Build(uploads, fields, out string contentType);
            return await _transport
                .SendAsync(path, payload, contentType, asText, options?.Timeout, options?.MaxRetries, cancellationToken)
                .ConfigureAwait(false);
        }

        // Bad per-call options are refused before a file is read or a request is sent.
        private static void CheckOptions(RequestOptions? options)
        {
            if (options == null) return;
            if (options.Timeout.HasValue) Transport.CheckTimeout(options.Timeout.Value, nameof(options));
            if (options.MaxRetries.HasValue) Transport.CheckRetries(options.MaxRetries.Value, nameof(options));
        }

        private static T Parse<T>(ApiResponse response)
            where T : class
        {
            string text = response.Text.Trim().Length == 0 ? "{}" : response.Text;
            if (ErrorMapper.ParseLoose(text) == null)
            {
                throw new ApiException(response.Status, "The API returned a response that is not JSON.", null, response.Text) { Headers = response.Headers };
            }
            T? result = null;
            try
            {
                result = JsonSerializer.Deserialize<T>(text, Json.Options);
            }
            catch (JsonException)
            {
            }
            if (result == null)
            {
                throw new ApiException(response.Status, "The API returned JSON that is not in the expected form.", null, response.Text)
                {
                    Headers = response.Headers,
                    ResponseJson = ErrorMapper.ParseLoose(text),
                };
            }
            return result;
        }

        private static Dictionary<string, string> NameBody(string firstName, string? lastName, bool needsLastName)
        {
            string first = (firstName ?? "").Trim();
            string last = (lastName ?? "").Trim();
            if (first.Length == 0) throw new ArgumentException("firstName is required.", nameof(firstName));
            var body = new Dictionary<string, string> { ["firstName"] = first };
            if (last.Length > 0) body["lastName"] = last;
            else if (needsLastName) throw new ArgumentException("lastName is required: this call needs both names.", nameof(lastName));
            return body;
        }
    }
}
