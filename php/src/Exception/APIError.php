<?php

declare(strict_types=1);

namespace GenderRecognition\Exception;

/**
 * The API answered with an HTTP error status.
 *
 * `getMessage()` is the API's error message and `getCode()` is the HTTP status.
 */
class APIError extends GenderRecognitionError
{
    /**
     * @param int $status HTTP status code.
     * @param string|null $errorCode Machine-readable code when the API sends one, for example `RATE_LIMIT_EXCEEDED`.
     * @param string|null $detailedMessage Extra explanation when the API sends one, for example the required and available credits.
     * @param array<string, mixed>|null $details Structured details when the API sends them, for example `limit`, `used` and `reset_date`.
     * @param string|null $suggestedAction What the API suggests doing next, when it says.
     * @param mixed $body The response body: decoded JSON (objects as arrays), or the raw text when it is not JSON.
     * @param array<string, string> $headers The response headers, with lower-case names.
     */
    public function __construct(
        public readonly int $status,
        string $message,
        public readonly ?string $errorCode = null,
        public readonly ?string $detailedMessage = null,
        public readonly ?array $details = null,
        public readonly ?string $suggestedAction = null,
        public readonly mixed $body = null,
        public readonly array $headers = [],
    ) {
        parent::__construct($message, $status);
    }

    /**
     * Picks the exception class and message for an HTTP error response.
     *
     * @internal
     *
     * @param mixed $body Decoded JSON, or the raw text.
     * @param array<string, string> $headers
     */
    public static function fromResponse(int $status, mixed $body, array $headers = []): self
    {
        [$message, $errorCode, $detailedMessage, $details, $suggestedAction] = self::describe($status, $body);

        if ($status === 401 || ($status === 404 && preg_match('/invalid api key/i', $message) === 1)) {
            $class = AuthenticationError::class;
        } elseif (
            $status === 402
            || $errorCode === 'RATE_LIMIT_EXCEEDED'
            || preg_match('/insufficient remaining requests/i', $message) === 1
        ) {
            $class = QuotaExceededError::class;
        } elseif ($status === 429) {
            $class = RateLimitError::class;
        } elseif ($status === 404) {
            $class = NotFoundError::class;
        } elseif ($status >= 500) {
            $class = InternalServerError::class;
        } elseif ($status >= 400) {
            $class = BadRequestError::class;
        } else {
            $class = self::class;
        }

        return new $class($status, $message, $errorCode, $detailedMessage, $details, $suggestedAction, $body, $headers);
    }

    /**
     * The API sends either `{"error": "text", "code": "…"}` (the code is not always there) or
     * `{"error": {code, message, detailedMessage, details, suggested_action}}`.
     *
     * @return array{0: string, 1: string|null, 2: string|null, 3: array<string, mixed>|null, 4: string|null}
     */
    private static function describe(int $status, mixed $body): array
    {
        $message = "Request failed with HTTP {$status}";
        $errorCode = $detailedMessage = $details = $suggestedAction = null;

        if (is_array($body)) {
            $error = $body['error'] ?? null;
            $topMessage = $body['message'] ?? null;
            if (is_string($error) && trim($error) !== '') {
                $message = $error;
            } elseif (is_array($error)) {
                if (is_string($error['message'] ?? null) && $error['message'] !== '') {
                    $message = $error['message'];
                } elseif (is_string($error['code'] ?? null) && $error['code'] !== '') {
                    $message = $error['code'];
                }
                if (is_string($error['code'] ?? null)) {
                    $errorCode = $error['code'];
                }
                if (is_string($error['detailedMessage'] ?? null)) {
                    $detailedMessage = $error['detailedMessage'];
                }
                if (is_array($error['details'] ?? null)) {
                    $details = $error['details'];
                }
                if (is_string($error['suggested_action'] ?? null)) {
                    $suggestedAction = $error['suggested_action'];
                }
            } elseif (is_string($topMessage) && trim($topMessage) !== '') {
                $message = $topMessage;
            }
            if ($errorCode === null && is_string($body['code'] ?? null)) {
                $errorCode = $body['code'];
            }
        } elseif (is_string($body)) {
            $text = trim($body);
            if ($text !== '' && strlen($text) <= 300 && !str_starts_with($text, '<')) {
                $message = "{$message}: {$text}";
            }
        }

        return [$message, $errorCode, $detailedMessage, $details, $suggestedAction];
    }
}
