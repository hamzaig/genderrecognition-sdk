# frozen_string_literal: true

module GenderRecognition
  # Base class of the errors this gem raises for a failed API call. Wrong
  # arguments (a missing name, an unsupported model) raise a plain
  # ArgumentError before any request; a file that can't be read raises Ruby's
  # own error, such as Errno::ENOENT.
  class Error < StandardError; end

  # The API answered with an HTTP error status.
  class APIError < Error
    # HTTP status code.
    attr_reader :status
    # Machine-readable code when the API sends one, for example "RATE_LIMIT_EXCEEDED".
    attr_reader :code
    # Extra explanation when the API sends one, for example the required and available credits.
    attr_reader :detailed_message
    # Structured details when the API sends them, for example { "limit" => ..., "used" => ..., "reset_date" => ... }.
    attr_reader :details
    # What the API suggests doing next, when it says.
    attr_reader :suggested_action
    # The response body: parsed JSON, or the raw text when it is not JSON.
    attr_reader :body
    # The response headers, as a Hash with lower-case names.
    attr_reader :headers

    def initialize(status, message, code: nil, detailed_message: nil, details: nil, suggested_action: nil, body: nil, headers: nil)
      super(message)
      @status = status
      @code = code
      @detailed_message = detailed_message
      @details = details
      @suggested_action = suggested_action
      @body = body
      @headers = headers
    end
  end

  # HTTP 400 and other 4xx: the request was not valid (missing name, unsupported file type...).
  class BadRequestError < APIError; end
  # HTTP 401: no API key or an invalid key. An older 404 "Invalid API key" answer is treated the same.
  class AuthenticationError < APIError; end
  # Not enough credits left on the key (HTTP 402, or 400 with RATE_LIMIT_EXCEEDED).
  class QuotaExceededError < APIError; end
  # HTTP 404: usually a wrong base_url.
  class NotFoundError < APIError; end
  # HTTP 429: too many requests in a short time.
  class RateLimitError < APIError; end
  # HTTP 5xx: the API could not process the request.
  class InternalServerError < APIError; end
  # The API could not be reached (DNS, refused or reset connection).
  class APIConnectionError < Error; end
  # No answer within the timeout.
  class APITimeoutError < APIConnectionError; end

  # @api private
  module Errors
    module_function

    # Picks the error class and message for an HTTP error response.
    def from_response(status, body, headers = nil)
      message, init = describe(status, body)
      init = init.merge(body: body, headers: headers)
      klass =
        if status == 401 || (status == 404 && message.match?(/invalid api key/i))
          AuthenticationError
        elsif status == 402 || init[:code] == "RATE_LIMIT_EXCEEDED" || message.match?(/insufficient remaining requests/i)
          QuotaExceededError
        elsif status == 429 then RateLimitError
        elsif status == 404 then NotFoundError
        elsif status >= 500 then InternalServerError
        elsif status >= 400 then BadRequestError
        else APIError
        end
      klass.new(status, message, **init)
    end

    # The API sends either { "error": "text", "code": "..." } (the code is not always there) or
    # { "error": { code, message, detailedMessage, details, suggested_action } }.
    def describe(status, body)
      message = "Request failed with HTTP #{status}"
      init = {}
      if body.is_a?(Hash)
        error = body["error"]
        top = body["message"]
        if error.is_a?(String) && !error.strip.empty?
          message = error
        elsif error.is_a?(Hash)
          if text?(error["message"]) then message = error["message"]
          elsif text?(error["code"]) then message = error["code"]
          end
          init[:code] = error["code"] if error["code"].is_a?(String)
          init[:detailed_message] = error["detailedMessage"] if error["detailedMessage"].is_a?(String)
          init[:details] = error["details"] if error["details"].is_a?(Hash)
          init[:suggested_action] = error["suggested_action"] if error["suggested_action"].is_a?(String)
        elsif top.is_a?(String) && !top.strip.empty?
          message = top
        end
        init[:code] ||= body["code"] if body["code"].is_a?(String)
      elsif body.is_a?(String)
        text = body.strip
        message = "#{message}: #{text}" if !text.empty? && text.length <= 300 && !text.start_with?("<")
      end
      [message, init]
    end

    def text?(value)
      value.is_a?(String) && !value.empty?
    end
  end
end
