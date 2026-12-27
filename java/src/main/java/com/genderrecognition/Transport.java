package com.genderrecognition;

import com.fasterxml.jackson.core.JsonProcessingException;
import java.io.IOException;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.net.http.HttpTimeoutException;
import java.nio.charset.StandardCharsets;
import java.time.Duration;
import java.time.ZonedDateTime;
import java.time.format.DateTimeFormatter;
import java.time.format.DateTimeParseException;
import java.util.Arrays;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.Set;
import java.util.TreeMap;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.ThreadLocalRandom;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.TimeoutException;
import java.util.regex.Pattern;

/** Sends one API request, retrying where that can help. */
final class Transport {
    static final String USER_AGENT = "genderrecognition-java/" + GenderRecognition.VERSION;
    // The same upper limit as the JavaScript client (about 24.8 days).
    static final long MAX_TIMEOUT_MS = 2_147_483_647L;

    // Statuses that can pass by themselves. The API refunds the credits of a failed
    // request, so a retry normally costs nothing extra; it is charged twice only
    // when the first attempt finished on the server after the connection broke.
    private static final Set<Integer> RETRY_STATUSES = new HashSet<>(Arrays.asList(408, 429, 500, 502, 503, 504));
    private static final Pattern SECONDS = Pattern.compile("^[+-]?(\\d+\\.?\\d*|\\.\\d+)([eE][+-]?\\d+)?$");

    /** Waits between retries. Replaced in tests. */
    interface Sleeper {
        void sleep(long milliseconds) throws InterruptedException;
    }

    final String apiKey;
    final String baseUrl;
    final Duration timeout;
    final int maxRetries;
    final HttpClient http;
    final Map<String, String> headers;
    Sleeper sleeper = Thread::sleep;

    Transport(String apiKey, String baseUrl, Duration timeout, int maxRetries, HttpClient http, Map<String, String> headers) {
        this.apiKey = apiKey;
        this.baseUrl = baseUrl;
        this.timeout = timeout;
        this.maxRetries = maxRetries;
        this.http = http;
        this.headers = headers;
        // Fails now, not at the first call, when the key or a header cannot be sent.
        request("/", new Uploads.Body("application/json", new byte[0]), false, timeout);
    }

    static Duration checkTimeout(Duration value) {
        if (value == null || value.isZero() || value.isNegative() || value.compareTo(Duration.ofMillis(MAX_TIMEOUT_MS)) > 0) {
            throw new IllegalArgumentException("timeout must be above 0 and at most " + MAX_TIMEOUT_MS + " milliseconds.");
        }
        return value;
    }

    static int checkRetries(int value) {
        if (value < 0) throw new IllegalArgumentException("maxRetries must be a whole number of 0 or more.");
        return value;
    }

    private HttpRequest request(String path, Uploads.Body body, boolean text, Duration wait) {
        // Header names are case-insensitive, so set them one by one: extra headers
        // may replace Accept and User-Agent, but never the key or the content type.
        Map<String, String> all = new TreeMap<>(String.CASE_INSENSITIVE_ORDER);
        all.put("Accept", text ? "text/csv, application/json" : "application/json");
        all.put("User-Agent", USER_AGENT);
        all.putAll(headers);
        all.remove("apiKey");
        all.remove("Content-Type");
        HttpRequest.Builder builder;
        try {
            builder = HttpRequest.newBuilder(URI.create(baseUrl + path)).timeout(wait);
        } catch (IllegalArgumentException error) {
            throw new IllegalArgumentException("baseUrl must be an http or https URL.", error);
        }
        try {
            builder.setHeader("apiKey", apiKey);
        } catch (IllegalArgumentException error) {
            throw new IllegalArgumentException("apiKey contains characters that cannot be sent in an HTTP header.");
        }
        for (Map.Entry<String, String> header : all.entrySet()) {
            try {
                builder.setHeader(header.getKey(), header.getValue());
            } catch (IllegalArgumentException | NullPointerException error) {
                throw new IllegalArgumentException("The header " + header.getKey() + " cannot be sent: " + error.getMessage(), error);
            }
        }
        if (body == null) return builder.GET().build();
        builder.setHeader("Content-Type", body.contentType);
        return builder.POST(HttpRequest.BodyPublishers.ofByteArray(body.bytes)).build();
    }

    /**
     * Sends the request and returns the parsed JSON, or the response text when {@code text} is set.
     *
     * @param body the body to POST, or {@code null} to send a GET
     * @param defaultRetries the retries to use when the options give none, or {@code null} for the client's
     */
    Object send(String path, Uploads.Body body, RequestOptions options, Integer defaultRetries, boolean text) {
        Duration wait = options != null && options.getTimeout() != null ? options.getTimeout() : timeout;
        int retries = options != null && options.getMaxRetries() != null
                ? options.getMaxRetries()
                : defaultRetries != null ? defaultRetries : maxRetries;
        HttpRequest request = request(path, body, text, wait);

        for (int attempt = 0; ; attempt += 1) {
            HttpResponse<byte[]> response;
            // The deadline covers the whole attempt, the response body included.
            CompletableFuture<HttpResponse<byte[]>> pending = http.sendAsync(request, HttpResponse.BodyHandlers.ofByteArray());
            try {
                response = pending.get(wait.toMillis(), TimeUnit.MILLISECONDS);
            } catch (TimeoutException error) {
                pending.cancel(true);
                throw new ApiTimeoutException("No response within " + wait.toMillis() + " ms.", error);
            } catch (InterruptedException error) {
                pending.cancel(true);
                throw interrupted(error);
            } catch (ExecutionException error) {
                Throwable cause = error.getCause() == null ? error : error.getCause();
                if (cause instanceof HttpTimeoutException) {
                    throw new ApiTimeoutException("No response within " + wait.toMillis() + " ms.", cause);
                }
                if (!(cause instanceof IOException)) {
                    throw new ApiConnectionException("Could not reach " + baseUrl + ": " + describe(cause), cause);
                }
                if (attempt < retries) {
                    pause(backoff(attempt));
                    continue;
                }
                throw new ApiConnectionException("Could not reach " + baseUrl + ": " + describe(cause), cause);
            }

            int status = response.statusCode();
            String content = new String(response.body(), StandardCharsets.UTF_8);
            Map<String, List<String>> responseHeaders = response.headers().map();
            if (status >= 200 && status < 300) return text ? content : parseJson(status, content, responseHeaders);
            if (status >= 300 && status < 400) {
                // Redirects are not followed: a redirected POST would be resent as a GET without its body.
                String location = response.headers().firstValue("location").orElse("another address");
                ApiException.ErrorInfo info = new ApiException.ErrorInfo();
                info.body = content;
                info.headers = responseHeaders;
                throw new ApiException(status, "The API redirected to " + location + ". Check baseUrl.", info);
            }
            if (attempt < retries && RETRY_STATUSES.contains(status)) {
                pause(retryDelay(response.headers().firstValue("retry-after"), attempt));
                continue;
            }
            throw Errors.fromResponse(status, parseLoose(content), responseHeaders);
        }
    }

    private static Object parseJson(int status, String content, Map<String, List<String>> headers) {
        if (content.trim().isEmpty()) return Map.of();
        Object parsed = null;
        try {
            parsed = Json.parse(content);
        } catch (JsonProcessingException error) {
            // Reported below.
        }
        if (parsed instanceof Map) return parsed;
        ApiException.ErrorInfo info = new ApiException.ErrorInfo();
        info.body = content;
        info.headers = headers;
        throw new ApiException(status, "The API returned a response that is not a JSON object.", info);
    }

    private static Object parseLoose(String content) {
        try {
            return Json.parse(content);
        } catch (JsonProcessingException error) {
            return content;
        }
    }

    private static String describe(Throwable error) {
        String message = error.getMessage();
        return message == null || message.isEmpty() ? error.getClass().getSimpleName() : message;
    }

    private static GenderRecognitionException interrupted(InterruptedException error) {
        Thread.currentThread().interrupt();
        return new GenderRecognitionException("The call was interrupted.", error);
    }

    private void pause(long milliseconds) {
        try {
            sleeper.sleep(milliseconds);
        } catch (InterruptedException error) {
            throw interrupted(error);
        }
    }

    static long backoff(int attempt) {
        double base = Math.min(8000, 500 * Math.pow(2, attempt));
        return Math.round(base * (0.75 + ThreadLocalRandom.current().nextDouble() * 0.5));
    }

    static long retryDelay(Optional<String> retryAfter, int attempt) {
        String value = retryAfter.orElse("").trim();
        if (!value.isEmpty()) {
            double ms = Double.NaN;
            if (SECONDS.matcher(value).matches()) {
                ms = Double.parseDouble(value) * 1000;
            } else {
                try {
                    ms = Duration.between(ZonedDateTime.now(), ZonedDateTime.parse(value, DateTimeFormatter.RFC_1123_DATE_TIME)).toMillis();
                } catch (DateTimeParseException error) {
                    // Not a date either: use the backoff.
                }
            }
            if (!Double.isNaN(ms) && !Double.isInfinite(ms) && ms >= 0) return Math.round(Math.min(ms, 60_000));
        }
        return backoff(attempt);
    }
}
