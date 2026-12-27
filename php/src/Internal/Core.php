<?php

declare(strict_types=1);

namespace GenderRecognition\Internal;

use GenderRecognition\Exception\APIConnectionError;
use GenderRecognition\Exception\APIError;
use GenderRecognition\Exception\APITimeoutError;
use GenderRecognition\GenderRecognition;

/**
 * Sends API requests with cURL, retrying where that can help.
 *
 * @internal
 */
final class Core
{
    public const USER_AGENT = 'genderrecognition-php/' . GenderRecognition::VERSION;

    // Statuses that can pass by themselves. The API refunds the credits of a failed
    // request, so a retry normally costs nothing extra; it is charged twice only
    // when the first attempt finished on the server after the connection broke.
    private const RETRY_STATUSES = [408, 429, 500, 502, 503, 504];

    // cURL errors that a second attempt cannot fix: unsupported protocol, malformed
    // URL, a certificate that does not verify, an unreadable CA file.
    private const FINAL_CURL_ERRORS = [1, 3, 60, 77];

    // The longest timeout, in seconds, that fits cURL's millisecond option everywhere.
    private const MAX_TIMEOUT = 2147483.0;

    private ?\CurlHandle $handle = null;

    /**
     * @param array<string, string> $headers Extra headers for every request.
     */
    public function __construct(
        #[\SensitiveParameter]
        private readonly string $apiKey,
        public readonly string $baseUrl,
        public readonly float $timeout,
        public readonly int $maxRetries,
        private readonly array $headers,
    ) {
    }

    /**
     * Keeps the key out of var_dump() and similar output.
     *
     * @return array<string, mixed>
     */
    public function __debugInfo(): array
    {
        return ['baseUrl' => $this->baseUrl, 'timeout' => $this->timeout, 'maxRetries' => $this->maxRetries];
    }

    public static function checkTimeout(float $value): float
    {
        if (!is_finite($value) || $value <= 0 || $value > self::MAX_TIMEOUT) {
            throw new \InvalidArgumentException('timeout must be a number of seconds above 0 and at most ' . (int) self::MAX_TIMEOUT . '.');
        }

        return $value;
    }

    public static function checkRetries(int $value): int
    {
        if ($value < 0) {
            throw new \InvalidArgumentException('maxRetries must be a whole number of 0 or more.');
        }

        return $value;
    }

    /**
     * Sends one request and returns the decoded JSON, or the text when `$asText` is set.
     * It is a POST of `$body`, or a GET when `$body` is `null`.
     *
     * @return ($asText is true ? string : array<mixed>)
     */
    public function send(
        string $path,
        ?string $body,
        ?string $contentType,
        ?float $timeout = null,
        ?int $maxRetries = null,
        bool $asText = false,
    ): array|string {
        $timeout = $timeout === null ? $this->timeout : self::checkTimeout($timeout);
        $maxRetries = $maxRetries === null ? $this->maxRetries : self::checkRetries($maxRetries);

        // Header names are case-insensitive, so they are keyed in lower case: extra
        // headers may replace Accept and User-Agent, but never the key or the content type.
        $headers = [
            'accept' => 'Accept: ' . ($asText ? 'text/csv, application/json' : 'application/json'),
            'user-agent' => 'User-Agent: ' . self::USER_AGENT,
        ];
        foreach ($this->headers as $name => $value) {
            $headers[strtolower($name)] = "{$name}: {$value}";
        }
        $headers['apikey'] = "apiKey: {$this->apiKey}";
        if ($body === null) {
            unset($headers['content-type']); // a GET has no body to describe
        } else {
            $headers['content-type'] = "Content-Type: {$contentType}";
        }
        // Send the body at once: no "Expect: 100-continue" round trip for large uploads.
        $headers['expect'] = 'Expect:';

        for ($attempt = 0; ; $attempt++) {
            $responseHeaders = [];
            $handle = $this->handle ??= curl_init();
            curl_reset($handle);
            curl_setopt_array($handle, [
                CURLOPT_URL => $this->baseUrl . $path,
                CURLOPT_HTTPHEADER => array_values($headers),
                CURLOPT_RETURNTRANSFER => true,
                // Redirects are not followed: a redirected POST would be resent as a GET without its body.
                CURLOPT_FOLLOWLOCATION => false,
                CURLOPT_CONNECTTIMEOUT_MS => (int) ceil($timeout * 1000),
                CURLOPT_TIMEOUT_MS => (int) ceil($timeout * 1000),
                CURLOPT_NOSIGNAL => true,
                CURLOPT_HEADERFUNCTION => static function (\CurlHandle $handle, string $line) use (&$responseHeaders): int {
                    if (str_starts_with($line, 'HTTP/')) {
                        $responseHeaders = []; // a new response, for example after "100 Continue"
                    } elseif (str_contains($line, ':')) {
                        [$name, $value] = explode(':', $line, 2);
                        $responseHeaders[strtolower(trim($name))] = trim($value);
                    }

                    return strlen($line);
                },
            ]);
            if ($body !== null) {
                curl_setopt_array($handle, [CURLOPT_POST => true, CURLOPT_POSTFIELDS => $body]);
            }

            $text = curl_exec($handle);
            if (!is_string($text)) {
                $errno = curl_errno($handle);
                $reason = curl_error($handle) ?: curl_strerror($errno) ?: "cURL error {$errno}";
                if ($errno === CURLE_OPERATION_TIMEDOUT) {
                    throw new APITimeoutError(sprintf('No response within %s s.', self::number($timeout)));
                }
                if ($attempt < $maxRetries && !in_array($errno, self::FINAL_CURL_ERRORS, true)) {
                    self::sleep(self::backoff($attempt));
                    continue;
                }
                throw new APIConnectionError("Could not reach {$this->baseUrl}: {$reason}");
            }

            $status = (int) curl_getinfo($handle, CURLINFO_RESPONSE_CODE);
            if (str_starts_with($text, "\xEF\xBB\xBF")) {
                $text = substr($text, 3);
            }

            if ($status >= 200 && $status < 300) {
                return $asText ? $text : self::parseJson($status, $text, $responseHeaders);
            }
            if ($status >= 300 && $status < 400) {
                $location = $responseHeaders['location'] ?? 'another address';
                throw new APIError($status, "The API redirected to {$location}. Check baseUrl.", body: $text, headers: $responseHeaders);
            }
            if ($attempt < $maxRetries && in_array($status, self::RETRY_STATUSES, true)) {
                self::sleep(self::retryDelay($responseHeaders, $attempt));
                continue;
            }
            throw APIError::fromResponse($status, self::parseLoose($text), $responseHeaders);
        }
    }

    /**
     * Seconds to wait before retry number `$attempt + 1` after a connection error.
     */
    public static function backoff(int $attempt): float
    {
        return min(8.0, 0.5 * 2 ** $attempt) * (0.75 + (mt_rand() / mt_getrandmax()) * 0.5);
    }

    /**
     * Seconds to wait before retrying an HTTP error: the response's Retry-After
     * (seconds or an HTTP date) up to 60 seconds, or else the backoff.
     *
     * @param array<string, string> $headers Response headers with lower-case names.
     */
    public static function retryDelay(array $headers, int $attempt): float
    {
        $value = trim($headers['retry-after'] ?? '');
        if ($value !== '') {
            if (is_numeric($value)) {
                $seconds = (float) $value;
            } else {
                $time = strtotime($value);
                $seconds = $time === false ? -1.0 : (float) ($time - time());
            }
            if (is_finite($seconds) && $seconds >= 0) {
                return min($seconds, 60.0);
            }
        }

        return self::backoff($attempt);
    }

    private static function sleep(float $seconds): void
    {
        if ($seconds > 0) {
            usleep((int) round($seconds * 1_000_000));
        }
    }

    /**
     * @param array<string, string> $headers
     * @return array<mixed>
     */
    private static function parseJson(int $status, string $text, array $headers): array
    {
        if (trim($text) === '') {
            return [];
        }
        $data = json_decode($text, true);
        if (!is_array($data)) {
            throw new APIError($status, 'The API returned a response that is not JSON.', body: $text, headers: $headers);
        }

        return $data;
    }

    private static function parseLoose(string $text): mixed
    {
        $data = json_decode($text, true);

        return $data === null && json_last_error() !== JSON_ERROR_NONE ? $text : $data;
    }

    private static function number(float $value): string
    {
        return rtrim(rtrim(sprintf('%.3F', $value), '0'), '.');
    }
}
