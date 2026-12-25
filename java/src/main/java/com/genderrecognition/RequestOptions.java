package com.genderrecognition;

import java.time.Duration;

/**
 * Settings for one call. They replace the client's own settings for that call.
 *
 * <pre>{@code
 * RequestOptions options = RequestOptions.builder().timeout(Duration.ofMinutes(2)).maxRetries(0).build();
 * }</pre>
 */
public final class RequestOptions {
    private final Duration timeout;
    private final Integer maxRetries;

    private RequestOptions(Duration timeout, Integer maxRetries) {
        this.timeout = timeout;
        this.maxRetries = maxRetries;
    }

    /**
     * Starts a set of options.
     *
     * @return a new builder
     */
    public static Builder builder() {
        return new Builder();
    }

    /**
     * How long to wait for each attempt.
     *
     * @return the timeout, or {@code null} to use the client's
     */
    public Duration getTimeout() {
        return timeout;
    }

    /**
     * Retries after a connection error or HTTP 408, 429, 500, 502, 503 or 504.
     *
     * @return the number of retries, or {@code null} to use the client's
     */
    public Integer getMaxRetries() {
        return maxRetries;
    }

    /** Builds {@link RequestOptions}. */
    public static final class Builder {
        private Duration timeout;
        private Integer maxRetries;

        private Builder() {}

        /**
         * How long to wait for each attempt.
         *
         * @param timeout more than zero
         * @return this builder
         */
        public Builder timeout(Duration timeout) {
            this.timeout = Transport.checkTimeout(timeout);
            return this;
        }

        /**
         * Retries after a connection error or HTTP 408, 429, 500, 502, 503 or 504.
         *
         * @param maxRetries 0 or more
         * @return this builder
         */
        public Builder maxRetries(int maxRetries) {
            this.maxRetries = Transport.checkRetries(maxRetries);
            return this;
        }

        /**
         * Builds the options.
         *
         * @return the options
         */
        public RequestOptions build() {
            return new RequestOptions(timeout, maxRetries);
        }
    }
}
