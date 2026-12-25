using System;
using System.Collections.Generic;
using System.Text.Json;

namespace GenderRecognition
{
    /// <summary>
    /// Base class of the exceptions this package throws for a failed API call. Wrong
    /// arguments (a missing name, an unsupported model) throw an <see cref="ArgumentException"/>
    /// before any request; a file that can't be read throws .NET's own exception.
    /// </summary>
    public class GenderRecognitionException : Exception
    {
        /// <summary>Creates the exception.</summary>
        /// <param name="message">What went wrong.</param>
        /// <param name="innerException">The exception that caused this one, when there is one.</param>
        public GenderRecognitionException(string message, Exception? innerException = null)
            : base(message, innerException)
        {
        }
    }

    /// <summary>The API answered with an HTTP error status.</summary>
    public class ApiException : GenderRecognitionException
    {
        private static readonly IReadOnlyDictionary<string, string> NoHeaders =
            new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);

        /// <summary>Creates the exception.</summary>
        /// <param name="statusCode">HTTP status code.</param>
        /// <param name="message">The API's error message, or a description of the failure.</param>
        /// <param name="code">Machine-readable code, when the API sends one.</param>
        /// <param name="responseBody">The response body as text.</param>
        public ApiException(int statusCode, string message, string? code = null, string? responseBody = null)
            : base(message)
        {
            StatusCode = statusCode;
            Code = code;
            ResponseBody = responseBody;
        }

        /// <summary>HTTP status code.</summary>
        public int StatusCode { get; }

        /// <summary>Machine-readable code when the API sends one, for example <c>RATE_LIMIT_EXCEEDED</c>.</summary>
        public string? Code { get; }

        /// <summary>Extra explanation when the API sends one, for example the required and available credits.</summary>
        public string? DetailedMessage { get; internal set; }

        /// <summary>Structured details when the API sends them, for example <c>limit</c>, <c>used</c> and <c>reset_date</c>.</summary>
        public IReadOnlyDictionary<string, JsonElement>? Details { get; internal set; }

        /// <summary>What the API suggests doing next, when it says.</summary>
        public string? SuggestedAction { get; internal set; }

        /// <summary>The response body as text.</summary>
        public string? ResponseBody { get; }

        /// <summary>The response body parsed as JSON, or <c>null</c> when it is not JSON.</summary>
        public JsonElement? ResponseJson { get; internal set; }

        /// <summary>The response headers. Names are not case-sensitive; repeated headers are joined with a comma.</summary>
        public IReadOnlyDictionary<string, string> Headers { get; internal set; } = NoHeaders;
    }

    /// <summary>HTTP 400 and other 4xx: the request was not valid (a missing name, an unsupported file type and so on).</summary>
    public class BadRequestException : ApiException
    {
        /// <inheritdoc cref="ApiException(int, string, string, string)"/>
        public BadRequestException(int statusCode, string message, string? code = null, string? responseBody = null)
            : base(statusCode, message, code, responseBody)
        {
        }
    }

    /// <summary>HTTP 401: no API key or an invalid key. An older 404 "Invalid API key" answer is treated the same.</summary>
    public class AuthenticationException : ApiException
    {
        /// <inheritdoc cref="ApiException(int, string, string, string)"/>
        public AuthenticationException(int statusCode, string message, string? code = null, string? responseBody = null)
            : base(statusCode, message, code, responseBody)
        {
        }
    }

    /// <summary>Not enough credits left on the key (HTTP 402, or 400 with <c>RATE_LIMIT_EXCEEDED</c>).</summary>
    public class QuotaExceededException : ApiException
    {
        /// <inheritdoc cref="ApiException(int, string, string, string)"/>
        public QuotaExceededException(int statusCode, string message, string? code = null, string? responseBody = null)
            : base(statusCode, message, code, responseBody)
        {
        }
    }

    /// <summary>HTTP 404: usually a wrong base URL.</summary>
    public class NotFoundException : ApiException
    {
        /// <inheritdoc cref="ApiException(int, string, string, string)"/>
        public NotFoundException(int statusCode, string message, string? code = null, string? responseBody = null)
            : base(statusCode, message, code, responseBody)
        {
        }
    }

    /// <summary>HTTP 429: too many requests in a short time.</summary>
    public class RateLimitException : ApiException
    {
        /// <inheritdoc cref="ApiException(int, string, string, string)"/>
        public RateLimitException(int statusCode, string message, string? code = null, string? responseBody = null)
            : base(statusCode, message, code, responseBody)
        {
        }
    }

    /// <summary>HTTP 5xx: the API could not process the request.</summary>
    public class InternalServerException : ApiException
    {
        /// <inheritdoc cref="ApiException(int, string, string, string)"/>
        public InternalServerException(int statusCode, string message, string? code = null, string? responseBody = null)
            : base(statusCode, message, code, responseBody)
        {
        }
    }

    /// <summary>The API could not be reached (DNS, refused or reset connection).</summary>
    public class ApiConnectionException : GenderRecognitionException
    {
        /// <inheritdoc cref="GenderRecognitionException(string, Exception)"/>
        public ApiConnectionException(string message, Exception? innerException = null)
            : base(message, innerException)
        {
        }
    }

    /// <summary>No complete answer within the timeout.</summary>
    public class ApiTimeoutException : ApiConnectionException
    {
        /// <inheritdoc cref="GenderRecognitionException(string, Exception)"/>
        public ApiTimeoutException(string message, Exception? innerException = null)
            : base(message, innerException)
        {
        }
    }
}
