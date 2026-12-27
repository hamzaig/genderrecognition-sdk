# frozen_string_literal: true

require "json"
require "net/http"
require "openssl"
require "time"
require "uri"
require "zlib"

module GenderRecognition
  # @api private
  # Sends API requests, retrying where that can help.
  class Core
    USER_AGENT = "genderrecognition-ruby/#{VERSION}"

    # Statuses that can pass by themselves. The API refunds the quota of a failed
    # request, so a retry normally costs nothing extra; it is charged twice only
    # when the first attempt finished on the server after the connection broke.
    RETRY_STATUSES = [408, 429, 500, 502, 503, 504].freeze

    CONNECTION_ERRORS = [
      SystemCallError, SocketError, IOError, OpenSSL::SSL::SSLError,
      Net::ProtocolError, Net::HTTPBadResponse, Net::HTTPHeaderSyntaxError, Zlib::Error
    ].freeze

    attr_reader :base_url, :timeout, :max_retries
    # Called with the seconds to wait before a retry.
    attr_accessor :sleeper

    def initialize(api_key:, base_url:, timeout:, max_retries:, headers:)
      @api_key = api_key
      @base_url = base_url
      @timeout = timeout
      @max_retries = max_retries
      @headers = headers
      @sleeper = Kernel.method(:sleep)
    end

    def inspect # never show the key
      "#<#{self.class.name} base_url=#{@base_url.inspect}>"
    end

    # Posts the body. A nil body sends a GET without a body or content type.
    def send_request(path, body, content_type, accept: "application/json", as_text: false, timeout: nil, max_retries: nil)
      timeout ||= @timeout
      max_retries ||= @max_retries
      uri = URI.parse(@base_url + path)
      # Header names are case-insensitive: extra headers may replace Accept and
      # User-Agent, but never the key or the content type.
      headers = { "accept" => accept, "user-agent" => USER_AGENT }
      @headers.each { |name, value| headers[name.to_s.downcase] = value.to_s }
      headers["apikey"] = @api_key
      if body.nil?
        headers.delete("content-type")
      else
        headers["content-type"] = content_type
      end

      attempt = 0
      loop do
        begin
          response = perform(uri, headers, body, timeout)
        rescue Timeout::Error
          raise APITimeoutError, "No response within #{Core.number(timeout)} s."
        rescue *CONNECTION_ERRORS => error
          if attempt < max_retries
            @sleeper.call(Core.backoff(attempt))
            attempt += 1
            next
          end
          raise APIConnectionError, "Could not reach #{@base_url}: #{error.message} (#{error.class})"
        end

        status = response.code.to_i
        response_headers = {}
        response.each_header { |name, value| response_headers[name] = value }
        text = Core.decode(response.body, response_headers)

        return (as_text ? text : Core.parse_json(status, text, response_headers)) if status.between?(200, 299)

        if status.between?(300, 399)
          # Redirects are not followed: a redirected POST would lose its body.
          location = response_headers["location"] || "another address"
          raise APIError.new(status, "The API redirected to #{location}. Check base_url.", body: text, headers: response_headers)
        end
        if attempt < max_retries && RETRY_STATUSES.include?(status)
          @sleeper.call(Core.retry_delay(response_headers, attempt))
          attempt += 1
          next
        end
        raise Errors.from_response(status, Core.parse_loose(text), response_headers)
      end
    end

    def self.number(value)
      value.is_a?(Float) && value == value.to_i ? value.to_i : value
    end

    def self.decode(raw, headers)
      text = (raw || "").dup
      charset = headers["content-type"].to_s[/charset="?([^";\s]+)/i, 1]
      encoding = begin
        charset ? Encoding.find(charset) : Encoding::UTF_8
      rescue ArgumentError
        Encoding::UTF_8
      end
      text.force_encoding(encoding)
      text = text.encode(Encoding::UTF_8, invalid: :replace, undef: :replace) unless encoding == Encoding::UTF_8
      text = text.scrub
      text.delete_prefix("\uFEFF")
    rescue EncodingError
      (raw || "").dup.force_encoding(Encoding::UTF_8).scrub
    end

    def self.parse_json(status, text, headers)
      return {} if text.strip.empty?

      parsed = begin
        JSON.parse(text)
      rescue JSON::ParserError
        raise APIError.new(status, "The API returned a response that is not JSON.", body: text, headers: headers)
      end
      return parsed if parsed.is_a?(Hash)

      raise APIError.new(status, "The API returned a response that is not a JSON object.", body: parsed, headers: headers)
    end

    def self.parse_loose(text)
      JSON.parse(text)
    rescue JSON::ParserError
      text
    end

    def self.backoff(attempt)
      [8.0, 0.5 * (2**attempt)].min * (0.75 + (rand * 0.5))
    end

    # Seconds to wait before the next attempt: Retry-After (seconds or an HTTP
    # date) up to 60 seconds, or else the backoff.
    def self.retry_delay(headers, attempt)
      value = headers["retry-after"].to_s.strip
      unless value.empty?
        seconds = begin
          Float(value)
        rescue ArgumentError
          begin
            Time.httpdate(value) - Time.now
          rescue ArgumentError
            -1.0
          end
        end
        return [seconds, 60.0].min if seconds.finite? && seconds >= 0
      end
      backoff(attempt)
    end

    private

    def perform(uri, headers, body, timeout)
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      http = Net::HTTP.new(uri.hostname, uri.port)
      http.use_ssl = uri.scheme == "https"
      http.max_retries = 0 # retries are decided here, not by Net::HTTP
      http.open_timeout = timeout
      http.read_timeout = timeout
      http.write_timeout = timeout
      request = (body.nil? ? Net::HTTP::Get : Net::HTTP::Post).new(uri.request_uri)
      headers.each { |name, value| request[name] = value }
      request.body = body
      http.start do |connection|
        # The time spent connecting counts against the attempt's timeout.
        left = [timeout - (Process.clock_gettime(Process::CLOCK_MONOTONIC) - started), 0.001].max
        connection.read_timeout = left
        connection.write_timeout = left
        connection.request(request)
      end
    end
  end
end
