# frozen_string_literal: true

require "pathname"
require "securerandom"
require "uri"

module GenderRecognition
  # The bytes of a file (or an IO, or a path) with an explicit file name or
  # content type. A plain String passed to a file method is read as a path, so
  # wrap file contents in an Upload:
  #
  #   GenderRecognition::Upload.new(bytes, filename: "call.wav")
  class Upload
    attr_reader :data, :filename, :content_type

    # @param data [String, IO, Pathname] the bytes, an object with #read, or a Pathname
    # @param filename [String, nil] file name with extension, for example "call.wav"
    # @param content_type [String, nil] MIME type; worked out from the name or the bytes when left out
    def initialize(data, filename: nil, content_type: nil)
      @data = data
      @filename = filename
      @content_type = content_type
    end
  end

  # @api private
  module Files
    Part = Struct.new(:field, :filename, :content_type, :data)

    TYPE_BY_EXTENSION = {
      "wav" => "audio/wav", "wave" => "audio/wav", "mp3" => "audio/mpeg", "m4a" => "audio/mp4", "mp4" => "audio/mp4",
      "aac" => "audio/aac", "flac" => "audio/flac", "ogg" => "audio/ogg", "oga" => "audio/ogg", "opus" => "audio/opus",
      "webm" => "audio/webm", "weba" => "audio/webm", "wma" => "audio/x-ms-wma", "amr" => "audio/amr", "3gp" => "audio/3gpp",
      "aif" => "audio/aiff", "aiff" => "audio/aiff", "au" => "audio/basic", "mka" => "audio/x-matroska",
      "jpg" => "image/jpeg", "jpeg" => "image/jpeg", "png" => "image/png", "webp" => "image/webp", "bmp" => "image/bmp",
      "gif" => "image/gif", "csv" => "text/csv"
    }.freeze

    EXTENSION_BY_TYPE = {
      "audio/wav" => "wav", "audio/wave" => "wav", "audio/x-wav" => "wav", "audio/mpeg" => "mp3", "audio/mp3" => "mp3",
      "audio/mp4" => "m4a", "audio/m4a" => "m4a", "audio/x-m4a" => "m4a", "audio/aac" => "aac", "audio/flac" => "flac",
      "audio/x-flac" => "flac", "audio/ogg" => "ogg", "audio/opus" => "opus", "audio/webm" => "webm",
      "audio/x-ms-wma" => "wma", "audio/amr" => "amr", "audio/3gpp" => "3gp", "audio/aiff" => "aiff",
      "audio/x-aiff" => "aiff", "audio/basic" => "au", "audio/x-matroska" => "mka",
      "image/jpeg" => "jpg", "image/png" => "png", "image/webp" => "webp", "image/bmp" => "bmp", "image/gif" => "gif",
      "text/csv" => "csv"
    }.freeze

    DEFAULT_NAME = { audio: "audio", image: "image", csv: "names" }.freeze

    # Extensions the API accepts. Most voice endpoints check the extension itself,
    # whatever the MIME type says, so the name sent must end in one of these.
    ALLOWED_EXTENSIONS = {
      audio: %w[
        wav mp3 m4a flac ogg webm aac opus wma amr 3gp aiff aif au wv ra
        ram ac3 mka spx mid midi ape tta shn tak dsd dsf dff mp4
      ].freeze,
      image: %w[jpg jpeg png webp bmp gif].freeze,
      csv: %w[csv].freeze
    }.freeze

    module_function

    # Reads any file input into a Part with a name and content type the API accepts.
    def prepare(input, kind, field, filename = nil)
      content_type = nil
      data = input
      wrapped = false
      if input.is_a?(Upload)
        filename ||= input.filename
        content_type = input.content_type
        data = input.data
        wrapped = true
      end
      raise ArgumentError, "#{field}: the file name must be a String." unless filename.nil? || filename.is_a?(String)

      case data
      when Pathname
        bytes, name = read_path(data.to_s, field)
        filename ||= name
      when String
        if wrapped
          bytes = data.b
        else
          bytes, name = read_path(data, field)
          filename ||= name
        end
      when URI::Generic
        refuse_web_url(data.to_s, field)
        raise ArgumentError, "#{field} must be a local file path, not a URI."
      else
        unless data.respond_to?(:read)
          raise ArgumentError,
                "#{field} must be a file path (String or Pathname), an IO, or " \
                "GenderRecognition::Upload.new(bytes, filename: ...), not #{data.class}."
        end
        # File and Tempfile keep their path: use the file's name, as for a path.
        path = data.respond_to?(:path) ? data.path : nil
        filename ||= File.basename(path) if path.is_a?(String) && !path.empty?
        data.binmode if data.respond_to?(:binmode)
        read = data.read
        raise ArgumentError, "#{field}.read must return a String of bytes." unless read.nil? || read.is_a?(String)
        bytes = (read || "").b
      end

      content_type ||= type_from_name(filename) ||
                       (kind == :csv ? "text/csv" : sniff(bytes, kind)) ||
                       "application/octet-stream"
      base = filename.to_s.strip
      base = DEFAULT_NAME.fetch(kind) if base.empty?
      Part.new(field, with_extension(base, content_type, kind), content_type, bytes)
    end

    def read_path(path, field)
      if path.match?(/[\r\n\0]/)
        raise ArgumentError,
              "#{field} looks like file contents, but a String is read as a file path. " \
              "Pass the contents as GenderRecognition::Upload.new(bytes, filename: ...)."
      end
      refuse_web_url(path, field)
      [File.binread(path), File.basename(path)]
    end

    # File methods never download: the caller's server must not fetch an address a user typed.
    def refuse_web_url(text, field)
      return unless text.match?(%r{\Ahttps?://}i)

      raise ArgumentError,
            "#{field} is a web URL (#{text}). Pass a local file path, an IO or bytes. " \
            "For an audio link use gender_by_voice_url; for other files download them first."
    end

    def type_from_name(name)
      extension = name.to_s[/\.([a-z0-9]+)\z/i, 1]
      extension && TYPE_BY_EXTENSION[extension.downcase]
    end

    # A name that does not end in an extension the API accepts gets the one for
    # its type added: "voice" and "voice.wave" become "voice.wav" and "voice.wave.wav".
    def with_extension(name, type, kind)
      allowed = ALLOWED_EXTENSIONS.fetch(kind)
      current = name[/\.([a-z0-9]+)\z/i, 1]
      return name if current && allowed.include?(current.downcase)

      extension = EXTENSION_BY_TYPE[type] || (kind == :csv ? "csv" : nil)
      extension && allowed.include?(extension) ? "#{name}.#{extension}" : name
    end

    # Recognises common audio and image formats from their first bytes.
    def sniff(bytes, kind)
      head = bytes.byteslice(0, 16).b
      return nil if head.bytesize < 4

      b0, b1, b2, b3 = head.bytes
      tag = head.byteslice(0, 4)
      if tag == "RIFF"
        form = head.byteslice(8, 4)
        return "audio/wav" if form == "WAVE"
        return "image/webp" if form == "WEBP"
        return nil
      end
      return "audio/flac" if tag == "fLaC"
      return "audio/ogg" if tag == "OggS"
      return "audio/aiff" if tag == "FORM" && head.byteslice(8, 3) == "AIF"
      return "audio/amr" if head.byteslice(0, 5) == "#!AMR"
      return "audio/mpeg" if head.byteslice(0, 3) == "ID3"
      return "audio/webm" if b0 == 0x1a && b1 == 0x45 && b2 == 0xdf && b3 == 0xa3
      return (kind == :audio ? "audio/x-ms-wma" : nil) if b0 == 0x30 && b1 == 0x26 && b2 == 0xb2 && b3 == 0x75
      return (kind == :audio ? "audio/mp4" : nil) if head.byteslice(4, 4) == "ftyp"
      return "image/jpeg" if b0 == 0xff && b1 == 0xd8 && b2 == 0xff
      return "image/png" if b0 == 0x89 && head.byteslice(1, 3) == "PNG"
      return "image/gif" if tag == "GIF8"
      return "audio/aac" if b0 == 0xff && (b1 & 0xf6) == 0xf0
      return "audio/mpeg" if b0 == 0xff && (b1 & 0xe0) == 0xe0 && (b1 & 0x06) != 0
      return "image/bmp" if kind == :image && b0 == 0x42 && b1 == 0x4d

      nil
    end

    # Builds a multipart/form-data body. Returns [body, content_type].
    def encode_multipart(parts, fields = {})
      boundary = "----GenderRecognition#{SecureRandom.hex(16)}"
      body = String.new(encoding: Encoding::BINARY)
      parts.each do |part|
        body << "--#{boundary}\r\n".b
        body << "Content-Disposition: form-data; name=\"#{quote(part.field)}\"; filename=\"#{quote(part.filename)}\"\r\n".b
        body << "Content-Type: #{part.content_type.to_s.gsub(/[\r\n]/, " ")}\r\n\r\n".b
        body << part.data.b
        body << "\r\n".b
      end
      fields.each do |name, value|
        body << "--#{boundary}\r\n".b
        body << "Content-Disposition: form-data; name=\"#{quote(name)}\"\r\n\r\n".b
        body << value.to_s.b
        body << "\r\n".b
      end
      body << "--#{boundary}--\r\n".b
      [body, "multipart/form-data; boundary=#{boundary}"]
    end

    # Escapes a field or file name the way browsers do.
    def quote(value)
      value.to_s.gsub("\r", "%0D").gsub("\n", "%0A").gsub('"', "%22")
    end
  end
end
