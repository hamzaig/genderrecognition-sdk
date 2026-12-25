using System;
using System.Collections.Generic;
using System.Net.Http;

namespace GenderRecognition
{
    /// <summary>Settings for a <see cref="GenderRecognitionClient"/>.</summary>
    public sealed class GenderRecognitionClientOptions
    {
        /// <summary>Your API key. Defaults to the <c>GENDERRECOGNITION_API_KEY</c> environment variable.</summary>
        public string? ApiKey { get; set; }

        /// <summary>The API address. Defaults to <c>https://api.genderrecognition.com</c>.</summary>
        public string? BaseUrl { get; set; }

        /// <summary>Time to wait for each attempt. Default 5 minutes.</summary>
        public TimeSpan? Timeout { get; set; }

        /// <summary>
        /// Retries after a connection error or HTTP 408, 429, 500, 502, 503, 504. Default 2.
        /// CSV processing does not retry unless asked per call.
        /// </summary>
        public int? MaxRetries { get; set; }

        /// <summary>
        /// An <see cref="System.Net.Http.HttpClient"/> to use instead of the client's own, for example for a
        /// proxy or in tests. The client does not dispose it. Its own <see cref="System.Net.Http.HttpClient.Timeout"/>
        /// also applies (100 seconds unless you change it), and its handler should not follow redirects.
        /// </summary>
        public HttpClient? HttpClient { get; set; }

        /// <summary>Extra headers sent with every request. They can replace <c>Accept</c> and <c>User-Agent</c>, but not the key or the content type.</summary>
        public IDictionary<string, string> Headers { get; } = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
    }

    /// <summary>Settings for one call.</summary>
    public sealed class RequestOptions
    {
        /// <summary>Time to wait for each attempt. Overrides the client's timeout.</summary>
        public TimeSpan? Timeout { get; set; }

        /// <summary>Retries after a connection error or HTTP 408, 429, 500, 502, 503, 504. Overrides the client's setting.</summary>
        public int? MaxRetries { get; set; }
    }

    /// <summary>The model for <see cref="GenderRecognitionClient.GenderByVoiceAsync(FileInput, VoiceModel, RequestOptions, System.Threading.CancellationToken)"/>.</summary>
    public enum VoiceModel
    {
        /// <summary>The default model. Uses 5 credits.</summary>
        V1 = 1,

        /// <summary>Whole-clip analysis. Uses 5 credits.</summary>
        V2 = 2,

        /// <summary>Speaker-aware analysis for calls and interviews. Uses 10 credits.</summary>
        V3 = 3,
    }
}
