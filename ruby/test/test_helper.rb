# frozen_string_literal: true

$LOAD_PATH.unshift(File.expand_path("../lib", __dir__))

require "json"
require "minitest/autorun"
require "socket"
require "genderrecognition"

# A local stand-in for the API, on a plain TCP socket so the tests see the exact
# bytes the client sends. The handler gets (request, count) and returns
# { status:, json: | text:, headers:, delay:, drop: } for each request.
class MockApi
  Request = Struct.new(:method, :path, :header_lines, :headers, :body)

  attr_reader :requests, :base_url

  def initialize(&handler)
    @handler = handler || ->(_request, _count) { { json: { "success" => true } } }
    @server = TCPServer.new("127.0.0.1", 0)
    @base_url = "http://127.0.0.1:#{@server.addr[1]}"
    @requests = []
    @mutex = Mutex.new
    @workers = []
    @acceptor = Thread.new do
      loop do
        socket = @server.accept
        @mutex.synchronize { @workers << Thread.new(socket) { |client| serve(client) } }
      end
    rescue IOError, SystemCallError
      nil
    end
  end

  def close
    @server.close
    @acceptor.join(1)
    @mutex.synchronize { @workers.dup }.each(&:kill)
  end

  private

  def serve(socket)
    request_line = socket.gets("\r\n") or return
    method, path, = request_line.split(" ")
    header_lines = []
    headers = {}
    while (line = socket.gets("\r\n")) && line != "\r\n"
      name, value = line.chomp.split(":", 2)
      header_lines << [name, value.strip]
      headers[name.downcase] = value.strip
    end
    body = socket.read(headers["content-length"].to_i) || "".b
    record = Request.new(method, path, header_lines, headers, body.b)
    count = @mutex.synchronize do
      @requests << record
      @requests.size
    end
    reply = @handler.call(record, count) || {}
    return if reply[:drop] # close without answering

    sleep(reply[:delay]) if reply[:delay]
    is_json = reply.key?(:json)
    payload = (is_json ? JSON.generate(reply[:json]) : reply[:text].to_s).b
    out = { "content-type" => is_json ? "application/json" : "text/plain" }
    (reply[:headers] || {}).each { |name, value| out[name.downcase] = value }
    out["content-length"] = payload.bytesize.to_s
    out["connection"] = "close"
    head = "HTTP/1.1 #{reply[:status] || 200} Status\r\n" + out.map { |name, value| "#{name}: #{value}\r\n" }.join + "\r\n"
    socket.write(head.b + payload)
  rescue IOError, SystemCallError
    nil
  ensure
    socket.close unless socket.closed?
  end
end

module TestHelpers
  KEY = "test-key-123"

  def with_api(handler = nil, **client_options)
    api = MockApi.new(&handler)
    client = GenderRecognition::Client.new(api_key: KEY, base_url: api.base_url, **client_options)
    yield client, api
  ensure
    api&.close
  end

  # Replaces the wait between retries and returns the list the waits are recorded in.
  def record_sleeps(client)
    sleeps = []
    client.instance_variable_get(:@core).sleeper = ->(seconds) { sleeps << seconds }
    sleeps
  end

  def json_of(request)
    JSON.parse(request.body.dup.force_encoding("UTF-8"))
  end

  # Parses a multipart/form-data body by hand: { field name => { filename:, content_type:, data: } }.
  def form_of(request)
    boundary = request.headers.fetch("content-type")[/\Amultipart\/form-data; boundary=(\S+)\z/, 1]
    refute_nil boundary, "a multipart content type with a boundary"
    delimiter = "--#{boundary}".b
    pieces = request.body.split(delimiter, -1)
    assert_equal "".b, pieces.first
    assert_equal "--\r\n".b, pieces.last
    pieces[1..-2].to_h do |piece|
      assert piece.start_with?("\r\n") && piece.end_with?("\r\n")
      head, data = piece[2..-3].split("\r\n\r\n", 2)
      lines = head.split("\r\n")
      disposition = lines.find { |line| line.start_with?("Content-Disposition:") }
      type = lines.find { |line| line.start_with?("Content-Type:") }
      [
        disposition[/; name="([^"]*)"/, 1],
        { filename: disposition[/; filename="([^"]*)"/, 1]&.force_encoding("UTF-8"), content_type: type&.split(": ", 2)&.last, data: data || "".b }
      ]
    end
  end

  # A valid 16 kHz mono WAV file with a few silent samples (52 bytes).
  def wav_bytes
    ["RIFF", 44, "WAVE", "fmt ", 16, 1, 1, 16_000, 32_000, 2, 16, "data", 8].pack("a4Va4a4VvvVVvva4V") + ("\0".b * 8)
  end

  PNG = ["89504e470d0a1a0a0000000d49484452"].pack("H*").freeze
  JPEG = ["ffd8ffe000104a46494600010100"].pack("H*").freeze

  def bytes(data, **options)
    GenderRecognition::Upload.new(data, **options)
  end
end
