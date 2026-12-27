using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Net.Http;
using System.Text;
using System.Threading;
using System.Threading.Tasks;

namespace GenderRecognition.Internal
{
    internal sealed class ApiResponse
    {
        internal ApiResponse(int status, string text, IReadOnlyDictionary<string, string> headers)
        {
            Status = status;
            Text = text;
            Headers = headers;
        }

        internal int Status { get; }

        internal string Text { get; }

        internal IReadOnlyDictionary<string, string> Headers { get; }
    }

    /// <summary>Sends API requests, retrying where that can help.</summary>
    internal sealed class Transport
    {
        internal const string Version = "1.1.0";
        internal const string UserAgent = "genderrecognition-dotnet/" + Version;

        // The same upper limit as the JavaScript client (about 24.8 days).
        internal const double MaxTimeoutMilliseconds = 2147483647;

        // Statuses that can pass by themselves. The API refunds the quota of a failed
        // request, so a retry normally costs nothing extra; it is charged twice only
        // when the first attempt finished on the server after the connection broke.
        private static readonly HashSet<int> RetryStatuses = new HashSet<int> { 408, 429, 500, 502, 503, 504 };

        private static readonly Random Jitter = new Random();

        private readonly string _apiKey;
        private readonly string _baseUrl;
        private readonly TimeSpan _timeout;
        private readonly int _maxRetries;
        private readonly HttpClient _http;
        private readonly KeyValuePair<string, string>[] _headers;

        internal Transport(string apiKey, string baseUrl, TimeSpan timeout, int maxRetries, HttpClient http, IEnumerable<KeyValuePair<string, string>> headers)
        {
            _apiKey = apiKey;
            _baseUrl = baseUrl;
            _timeout = timeout;
            _maxRetries = maxRetries;
            _http = http;
            _headers = headers
                .Where(header => !Same(header.Key, "apiKey") && !Same(header.Key, "Content-Type"))
                .ToArray();
            // Fail now, not on the first call, when a header can't be sent.
            using (HttpRequestMessage probe = NewRequest("/", Array.Empty<byte>(), "application/json", "application/json"))
            {
            }
        }

        internal static TimeSpan CheckTimeout(TimeSpan value, string parameter)
        {
            if (value <= TimeSpan.Zero || value.TotalMilliseconds > MaxTimeoutMilliseconds)
            {
                throw new ArgumentOutOfRangeException(parameter, "Timeout must be above zero and at most 2147483647 milliseconds.");
            }
            return value;
        }

        internal static int CheckRetries(int value, string parameter)
        {
            if (value < 0) throw new ArgumentOutOfRangeException(parameter, "MaxRetries must be 0 or more.");
            return value;
        }

        internal async Task<ApiResponse> SendAsync(
            string path,
            byte[]? body,
            string? contentType,
            bool asText,
            TimeSpan? requestTimeout,
            int? requestRetries,
            CancellationToken cancellationToken)
        {
            TimeSpan timeout = requestTimeout.HasValue ? CheckTimeout(requestTimeout.Value, "options") : _timeout;
            int maxRetries = requestRetries.HasValue ? CheckRetries(requestRetries.Value, "options") : _maxRetries;
            string accept = asText ? "text/csv, application/json" : "application/json";

            for (int attempt = 0; ; attempt++)
            {
                cancellationToken.ThrowIfCancellationRequested();
                int status;
                string text;
                Dictionary<string, string> headers;
                bool failed = false;

                using (HttpRequestMessage request = NewRequest(path, body, contentType, accept))
                using (CancellationTokenSource deadline = CancellationTokenSource.CreateLinkedTokenSource(cancellationToken))
                {
                    deadline.CancelAfter(timeout);
                    HttpResponseMessage? response = null;
                    try
                    {
                        // The whole body is read here, so the timeout covers it too.
                        response = await _http.SendAsync(request, HttpCompletionOption.ResponseContentRead, deadline.Token).ConfigureAwait(false);
                        byte[] raw = response.Content == null
                            ? Array.Empty<byte>()
                            : await response.Content.ReadAsByteArrayAsync().ConfigureAwait(false);
                        text = Decode(raw);
                        status = (int)response.StatusCode;
                        headers = HeadersOf(response);
                    }
                    catch (Exception error) when (error is HttpRequestException || error is IOException || error is OperationCanceledException)
                    {
                        if (cancellationToken.IsCancellationRequested)
                        {
                            throw new OperationCanceledException("The call was cancelled.", error, cancellationToken);
                        }
                        // Also covers an injected HttpClient's own Timeout.
                        if (error is OperationCanceledException)
                        {
                            throw new ApiTimeoutException(
                                "No response within " + timeout.TotalMilliseconds.ToString("0", CultureInfo.InvariantCulture) + " ms.", error);
                        }
                        if (attempt >= maxRetries)
                        {
                            throw new ApiConnectionException("Could not reach " + _baseUrl + ": " + Describe(error), error);
                        }
                        failed = true;
                        status = 0;
                        text = "";
                        headers = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
                    }
                    finally
                    {
                        response?.Dispose();
                    }
                }

                if (failed)
                {
                    await Task.Delay(Backoff(attempt), cancellationToken).ConfigureAwait(false);
                    continue;
                }

                if (status >= 200 && status < 300) return new ApiResponse(status, text, headers);
                if (status >= 300 && status < 400)
                {
                    // Redirects are not followed: a redirected POST would be resent as a GET without its body.
                    string location = headers.TryGetValue("Location", out string? value) && value.Length > 0 ? value : "another address";
                    throw new ApiException(status, "The API redirected to " + location + ". Check BaseUrl.", null, text) { Headers = headers };
                }
                if (attempt < maxRetries && RetryStatuses.Contains(status))
                {
                    headers.TryGetValue("Retry-After", out string? retryAfter);
                    await Task.Delay(RetryDelay(retryAfter, attempt, DateTimeOffset.UtcNow), cancellationToken).ConfigureAwait(false);
                    continue;
                }
                throw ErrorMapper.FromResponse(status, text, headers);
            }
        }

        // A null body is sent as a GET, with no content and no Content-Type.
        private HttpRequestMessage NewRequest(string path, byte[]? body, string? contentType, string accept)
        {
            var request = new HttpRequestMessage(body == null ? HttpMethod.Get : HttpMethod.Post, _baseUrl + path);
            try
            {
                if (body != null)
                {
                    var content = new ByteArrayContent(body);
                    request.Content = content;
                    Add(content.Headers, "Content-Type", contentType!);
                }
                Add(request.Headers, "Accept", accept);
                Add(request.Headers, "User-Agent", UserAgent);
                // Extra headers may replace Accept and User-Agent, but never the key or the content type.
                foreach (KeyValuePair<string, string> header in _headers)
                {
                    try
                    {
                        request.Headers.Remove(header.Key);
                    }
                    catch (Exception error) when (error is InvalidOperationException || error is FormatException || error is ArgumentException)
                    {
                        throw new ArgumentException("The header \"" + header.Key + "\" can't be set on a request.", "options", error);
                    }
                    Add(request.Headers, header.Key, header.Value);
                }
                Add(request.Headers, "apiKey", _apiKey);
                return request;
            }
            catch
            {
                request.Dispose();
                throw;
            }
        }

        private static void Add(System.Net.Http.Headers.HttpHeaders headers, string name, string value)
        {
            bool added;
            try
            {
                added = !HasControlCharacter(value) && headers.TryAddWithoutValidation(name, value);
            }
            catch (Exception error) when (error is InvalidOperationException || error is FormatException || error is ArgumentException)
            {
                added = false;
            }
            if (!added) throw new ArgumentException("The header \"" + name + "\" can't be sent with that name or value.", "options");
        }

        internal static bool HasControlCharacter(string value)
        {
            foreach (char c in value)
            {
                if (c < 0x20 || c == 0x7f) return true;
            }
            return false;
        }

        private static bool Same(string a, string b)
        {
            return string.Equals(a, b, StringComparison.OrdinalIgnoreCase);
        }

        private static string Decode(byte[] raw)
        {
            int start = raw.Length >= 3 && raw[0] == 0xEF && raw[1] == 0xBB && raw[2] == 0xBF ? 3 : 0;
            return Encoding.UTF8.GetString(raw, start, raw.Length - start);
        }

        private static Dictionary<string, string> HeadersOf(HttpResponseMessage response)
        {
            var all = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
            foreach (KeyValuePair<string, IEnumerable<string>> header in response.Headers) all[header.Key] = string.Join(", ", header.Value);
            if (response.Content != null)
            {
                foreach (KeyValuePair<string, IEnumerable<string>> header in response.Content.Headers) all[header.Key] = string.Join(", ", header.Value);
            }
            return all;
        }

        private static string Describe(Exception error)
        {
            string message = error.Message;
            string? reason = error.InnerException?.Message;
            return !string.IsNullOrEmpty(reason) && message.IndexOf(reason!, StringComparison.Ordinal) < 0 ? message + " (" + reason + ")" : message;
        }

        internal static TimeSpan Backoff(int attempt)
        {
            double factor;
            lock (Jitter)
            {
                factor = 0.75 + Jitter.NextDouble() * 0.5;
            }
            return TimeSpan.FromMilliseconds(Math.Min(8000, 500 * Math.Pow(2, attempt)) * factor);
        }

        /// <summary>The wait before the next attempt: Retry-After (seconds or a date, at most 60 seconds) when the API sends it, the backoff otherwise.</summary>
        internal static TimeSpan RetryDelay(string? retryAfter, int attempt, DateTimeOffset now)
        {
            string value = retryAfter == null ? "" : retryAfter.Trim();
            if (value.Length > 0)
            {
                double milliseconds = double.NaN;
                if (double.TryParse(value, NumberStyles.Float, CultureInfo.InvariantCulture, out double seconds))
                {
                    milliseconds = seconds * 1000;
                }
                else if (DateTimeOffset.TryParse(value, CultureInfo.InvariantCulture, DateTimeStyles.AssumeUniversal | DateTimeStyles.AdjustToUniversal, out DateTimeOffset date))
                {
                    milliseconds = (date - now).TotalMilliseconds;
                }
                if (!double.IsNaN(milliseconds) && !double.IsInfinity(milliseconds) && milliseconds >= 0)
                {
                    return TimeSpan.FromMilliseconds(Math.Min(milliseconds, 60000));
                }
            }
            return Backoff(attempt);
        }
    }
}
