using System;
using System.Collections.Generic;
using System.Text.Json;

namespace GenderRecognition.Internal
{
    /// <summary>Picks the exception class and message for an HTTP error response.</summary>
    internal static class ErrorMapper
    {
        internal static ApiException FromResponse(int status, string text, IReadOnlyDictionary<string, string> headers)
        {
            JsonElement? json = ParseLoose(text);
            string message = "Request failed with HTTP " + status;
            string? code = null;
            string? detailedMessage = null;
            string? suggestedAction = null;
            IReadOnlyDictionary<string, JsonElement>? details = null;

            // The API sends either { "error": "text", "code": "..." } (the code is not always there) or
            // { "error": { code, message, detailedMessage, details, suggested_action } }.
            if (json.HasValue && json.Value.ValueKind == JsonValueKind.Object)
            {
                JsonElement body = json.Value;
                bool hasError = body.TryGetProperty("error", out JsonElement error);
                string? errorText = hasError ? Text(error) : null;
                if (errorText != null && errorText.Trim().Length > 0)
                {
                    message = errorText;
                }
                else if (hasError && (error.ValueKind == JsonValueKind.Object || error.ValueKind == JsonValueKind.Array))
                {
                    if (error.ValueKind == JsonValueKind.Object)
                    {
                        string? detailMessage = Property(error, "message");
                        code = Property(error, "code");
                        if (!string.IsNullOrEmpty(detailMessage)) message = detailMessage!;
                        else if (!string.IsNullOrEmpty(code)) message = code!;
                        detailedMessage = Property(error, "detailedMessage");
                        suggestedAction = Property(error, "suggested_action");
                        if (error.TryGetProperty("details", out JsonElement detailsElement) && detailsElement.ValueKind == JsonValueKind.Object)
                        {
                            var map = new Dictionary<string, JsonElement>(StringComparer.Ordinal);
                            foreach (JsonProperty property in detailsElement.EnumerateObject()) map[property.Name] = property.Value;
                            details = map;
                        }
                    }
                }
                else
                {
                    string? topMessage = Property(body, "message");
                    if (topMessage != null && topMessage.Trim().Length > 0) message = topMessage;
                }
                code ??= Property(body, "code");
            }
            else if (!json.HasValue || json.Value.ValueKind == JsonValueKind.String)
            {
                string raw = json.HasValue ? json.Value.GetString() ?? "" : text;
                string trimmed = raw.Trim();
                if (trimmed.Length > 0 && trimmed.Length <= 300 && !trimmed.StartsWith("<", StringComparison.Ordinal))
                {
                    message = message + ": " + trimmed;
                }
            }

            ApiException exception = Create(status, message, code, text);
            exception.DetailedMessage = detailedMessage;
            exception.Details = details;
            exception.SuggestedAction = suggestedAction;
            exception.ResponseJson = json;
            exception.Headers = headers;
            return exception;
        }

        private static ApiException Create(int status, string message, string? code, string text)
        {
            if (status == 401 || (status == 404 && Contains(message, "invalid api key")))
            {
                return new AuthenticationException(status, message, code, text);
            }
            if (status == 402 || code == "RATE_LIMIT_EXCEEDED" || Contains(message, "insufficient remaining requests"))
            {
                return new QuotaExceededException(status, message, code, text);
            }
            if (status == 429) return new RateLimitException(status, message, code, text);
            if (status == 404) return new NotFoundException(status, message, code, text);
            if (status >= 500) return new InternalServerException(status, message, code, text);
            if (status >= 400) return new BadRequestException(status, message, code, text);
            return new ApiException(status, message, code, text);
        }

        /// <summary>The body as JSON, or <c>null</c> when it is not JSON.</summary>
        internal static JsonElement? ParseLoose(string text)
        {
            try
            {
                using (JsonDocument document = JsonDocument.Parse(text))
                {
                    return document.RootElement.Clone();
                }
            }
            catch (JsonException)
            {
                return null;
            }
        }

        private static bool Contains(string value, string part)
        {
            return value.IndexOf(part, StringComparison.OrdinalIgnoreCase) >= 0;
        }

        private static string? Text(JsonElement element)
        {
            return element.ValueKind == JsonValueKind.String ? element.GetString() : null;
        }

        private static string? Property(JsonElement element, string name)
        {
            return element.TryGetProperty(name, out JsonElement value) ? Text(value) : null;
        }
    }
}
