<?php

declare(strict_types=1);

namespace GenderRecognition\Internal;

use GenderRecognition\FileInput;

/**
 * Reads file inputs and builds multipart bodies.
 *
 * @internal
 */
final class Files
{
    public const AUDIO = 'audio';
    public const IMAGE = 'image';
    public const CSV = 'csv';

    private const TYPE_BY_EXTENSION = [
        'wav' => 'audio/wav', 'wave' => 'audio/wav', 'mp3' => 'audio/mpeg', 'm4a' => 'audio/mp4', 'mp4' => 'audio/mp4',
        'aac' => 'audio/aac', 'flac' => 'audio/flac', 'ogg' => 'audio/ogg', 'oga' => 'audio/ogg', 'opus' => 'audio/opus',
        'webm' => 'audio/webm', 'weba' => 'audio/webm', 'wma' => 'audio/x-ms-wma', 'amr' => 'audio/amr', '3gp' => 'audio/3gpp',
        'aif' => 'audio/aiff', 'aiff' => 'audio/aiff', 'au' => 'audio/basic', 'mka' => 'audio/x-matroska',
        'jpg' => 'image/jpeg', 'jpeg' => 'image/jpeg', 'png' => 'image/png', 'webp' => 'image/webp', 'bmp' => 'image/bmp',
        'gif' => 'image/gif', 'csv' => 'text/csv',
    ];

    private const EXTENSION_BY_TYPE = [
        'audio/wav' => 'wav', 'audio/wave' => 'wav', 'audio/x-wav' => 'wav', 'audio/mpeg' => 'mp3', 'audio/mp3' => 'mp3',
        'audio/mp4' => 'm4a', 'audio/m4a' => 'm4a', 'audio/x-m4a' => 'm4a', 'audio/aac' => 'aac', 'audio/flac' => 'flac',
        'audio/x-flac' => 'flac', 'audio/ogg' => 'ogg', 'audio/opus' => 'opus', 'audio/webm' => 'webm',
        'audio/x-ms-wma' => 'wma', 'audio/amr' => 'amr', 'audio/3gpp' => '3gp', 'audio/aiff' => 'aiff',
        'audio/x-aiff' => 'aiff', 'audio/basic' => 'au', 'audio/x-matroska' => 'mka',
        'image/jpeg' => 'jpg', 'image/png' => 'png', 'image/webp' => 'webp', 'image/bmp' => 'bmp', 'image/gif' => 'gif',
        'text/csv' => 'csv',
    ];

    private const DEFAULT_NAME = [self::AUDIO => 'audio', self::IMAGE => 'image', self::CSV => 'names'];

    // Extensions the API accepts. Most voice endpoints check the extension itself,
    // whatever the MIME type says, so the name sent must end in one of these.
    private const ALLOWED_EXTENSIONS = [
        self::AUDIO => [
            'wav', 'mp3', 'm4a', 'flac', 'ogg', 'webm', 'aac', 'opus', 'wma', 'amr', '3gp', 'aiff', 'aif', 'au', 'wv', 'ra',
            'ram', 'ac3', 'mka', 'spx', 'mid', 'midi', 'ape', 'tta', 'shn', 'tak', 'dsd', 'dsf', 'dff', 'mp4',
        ],
        self::IMAGE => ['jpg', 'jpeg', 'png', 'webp', 'bmp', 'gif'],
        self::CSV => ['csv'],
    ];

    /**
     * Reads any file input into bytes with a name and content type the API accepts.
     *
     * @param mixed $input A path, an `\SplFileInfo`, a stream resource or a FileInput.
     * @param string|null $filename Replaces the input's own name.
     */
    public static function toUpload(mixed $input, string $kind, string $field, ?string $filename = null): Upload
    {
        if (is_string($input) || $input instanceof \SplFileInfo) {
            $input = FileInput::fromPath($input);
        } elseif (is_resource($input) && get_resource_type($input) === 'stream') {
            $input = FileInput::fromStream($input);
        } elseif (!$input instanceof FileInput) {
            throw new \InvalidArgumentException(
                "{$field} must be a file path, an SplFileInfo, an open stream or a FileInput, not " . get_debug_type($input) . '. '
                . 'For a string of bytes use FileInput::fromBytes($bytes, $filename).'
            );
        }

        $name = self::clean($filename) ?? self::clean($input->filename);
        $contentType = self::clean($input->contentType);
        if ($contentType !== null && preg_match('/[\x00-\x1f\x7f]/', $contentType) === 1) {
            throw new \InvalidArgumentException("{$field}: the content type must not contain control characters.");
        }

        if ($input->source === FileInput::PATH) {
            [$data, $ownName] = self::readPath($input->data, $field);
            $name ??= self::clean($ownName);
        } elseif ($input->source === FileInput::STREAM) {
            [$data, $ownName] = self::readStream($input->data, $field);
            $name ??= self::clean($ownName);
        } else {
            $data = $input->data;
        }

        $contentType ??= self::typeFromName($name)
            ?? ($kind === self::CSV ? 'text/csv' : self::sniff(substr($data, 0, 16), $kind))
            ?? 'application/octet-stream';

        return new Upload($field, self::withExtension($name ?? self::DEFAULT_NAME[$kind], $contentType, $kind), $contentType, $data);
    }

    /**
     * Builds a multipart/form-data body.
     *
     * @param list<Upload> $uploads
     * @param array<string, string> $fields
     * @return array{0: string, 1: string} The body and its Content-Type header.
     */
    public static function encodeMultipart(array $uploads, array $fields = []): array
    {
        $boundary = '----genderrecognition' . bin2hex(random_bytes(16));
        $body = '';
        foreach ($uploads as $upload) {
            $body .= "--{$boundary}\r\n"
                . 'Content-Disposition: form-data; name="' . self::quote($upload->field) . '"; filename="' . self::quote($upload->filename) . "\"\r\n"
                . "Content-Type: {$upload->contentType}\r\n\r\n"
                . $upload->data . "\r\n";
        }
        foreach ($fields as $key => $value) {
            $body .= "--{$boundary}\r\n"
                . 'Content-Disposition: form-data; name="' . self::quote((string) $key) . "\"\r\n\r\n"
                . $value . "\r\n";
        }
        $body .= "--{$boundary}--\r\n";

        return [$body, "multipart/form-data; boundary={$boundary}"];
    }

    /**
     * Recognises common audio and image formats from their first bytes.
     */
    public static function sniff(string $head, string $kind): ?string
    {
        if (strlen($head) < 4) {
            return null;
        }
        $b0 = ord($head[0]);
        $b1 = ord($head[1]);
        $b2 = ord($head[2]);
        $tag = substr($head, 0, 4);
        if ($tag === 'RIFF') {
            $form = substr($head, 8, 4);
            if ($form === 'WAVE') {
                return 'audio/wav';
            }
            return $form === 'WEBP' ? 'image/webp' : null;
        }
        if ($tag === 'fLaC') {
            return 'audio/flac';
        }
        if ($tag === 'OggS') {
            return 'audio/ogg';
        }
        if ($tag === 'FORM' && substr($head, 8, 3) === 'AIF') {
            return 'audio/aiff';
        }
        if (str_starts_with($head, '#!AMR')) {
            return 'audio/amr';
        }
        if (str_starts_with($head, 'ID3')) {
            return 'audio/mpeg';
        }
        if ($tag === "\x1a\x45\xdf\xa3") {
            return 'audio/webm';
        }
        if ($tag === "\x30\x26\xb2\x75") { // ASF: WMA
            return $kind === self::AUDIO ? 'audio/x-ms-wma' : null;
        }
        if (substr($head, 4, 4) === 'ftyp') {
            return $kind === self::AUDIO ? 'audio/mp4' : null;
        }
        if ($b0 === 0xFF && $b1 === 0xD8 && $b2 === 0xFF) {
            return 'image/jpeg';
        }
        if ($tag === "\x89PNG") {
            return 'image/png';
        }
        if ($tag === 'GIF8') {
            return 'image/gif';
        }
        if ($b0 === 0xFF && ($b1 & 0xF6) === 0xF0) {
            return 'audio/aac';
        }
        if ($b0 === 0xFF && ($b1 & 0xE0) === 0xE0 && ($b1 & 0x06) !== 0) {
            return 'audio/mpeg';
        }
        if ($kind === self::IMAGE && $b0 === 0x42 && $b1 === 0x4D) {
            return 'image/bmp';
        }

        return null;
    }

    private static function clean(?string $value): ?string
    {
        $value = $value === null ? '' : trim($value);

        return $value === '' ? null : $value;
    }

    /**
     * @return array{0: string, 1: string} The bytes and the file's name.
     */
    private static function readPath(string $path, string $field): array
    {
        if (preg_match('/[\r\n\0]/', $path) === 1) {
            throw new \InvalidArgumentException(
                "{$field} looks like file contents, but a string is read as a file path. "
                . 'Pass the contents with FileInput::fromBytes($bytes, $filename).'
            );
        }
        if (preg_match('~^https?://~i', $path) === 1) {
            throw new \InvalidArgumentException(
                "{$field} is a web URL ({$path}). Pass a local file path, a stream or bytes. "
                . 'For an audio link use genderByVoiceUrl(); for other files download them first '
                . 'and pass the contents with FileInput::fromBytes().'
            );
        }
        if (preg_match('~^file:~i', $path) === 1) {
            $local = parse_url($path, PHP_URL_PATH);
            if (!is_string($local) || $local === '') {
                throw new \InvalidArgumentException("{$field} is not a valid file: URL.");
            }
            $path = rawurldecode($local);
            if (preg_match('~^/[A-Za-z]:~', $path) === 1) { // file:///C:/folder/file
                $path = substr($path, 1);
            }
        } elseif (preg_match('~^(?:[a-z][a-z0-9+.\-]*://|data:)~i', $path) === 1) {
            // Never hand another scheme (ftp://, php://, phar://, data:...) to PHP's stream wrappers.
            throw new \InvalidArgumentException("{$field} must be a local file path or a file: URL.");
        }
        if ($path === '') {
            throw new \InvalidArgumentException("{$field} is an empty file path.");
        }

        $data = is_dir($path) ? false : @file_get_contents($path);
        if ($data === false) {
            $reason = is_dir($path) ? 'it is a directory' : (is_file($path) ? 'it is not readable' : 'no such file');
            throw new \RuntimeException("Could not read {$field} from {$path}: {$reason}.");
        }

        return [$data, self::baseName($path)];
    }

    /**
     * @param resource $stream
     * @return array{0: string, 1: string|null} The bytes and, for a stream on a local file, the file's name.
     */
    private static function readStream(mixed $stream, string $field): array
    {
        if (!is_resource($stream)) {
            throw new \InvalidArgumentException("{$field}: the stream is closed.");
        }
        $data = @stream_get_contents($stream);
        if ($data === false) {
            throw new \RuntimeException("Could not read the {$field} stream.");
        }
        // fopen() on a local file keeps its path: use the file's name, as for a path.
        $meta = stream_get_meta_data($stream);
        $uri = $meta['uri'] ?? null;
        $name = ($meta['wrapper_type'] ?? '') === 'plainfile' && is_string($uri) && $uri !== '' ? self::baseName($uri) : null;

        return [$data, $name];
    }

    private static function baseName(string $path): string
    {
        $pieces = preg_split('~[\\\\/]~', $path);

        return $pieces === false ? $path : (string) end($pieces);
    }

    private static function extension(?string $name): ?string
    {
        return preg_match('/\.([a-z0-9]+)$/i', $name ?? '', $match) === 1 ? strtolower($match[1]) : null;
    }

    private static function typeFromName(?string $name): ?string
    {
        return self::TYPE_BY_EXTENSION[self::extension($name) ?? ''] ?? null;
    }

    // A name that does not end in an extension the API accepts gets the one for
    // its type added: "voice" and "voice.wave" become "voice.wav" and "voice.wave.wav".
    private static function withExtension(string $name, string $contentType, string $kind): string
    {
        $current = self::extension($name);
        if ($current !== null && in_array($current, self::ALLOWED_EXTENSIONS[$kind], true)) {
            return $name;
        }
        $extension = self::EXTENSION_BY_TYPE[$contentType] ?? ($kind === self::CSV ? 'csv' : null);

        return $extension !== null && in_array($extension, self::ALLOWED_EXTENSIONS[$kind], true) ? "{$name}.{$extension}" : $name;
    }

    // Same escaping browsers use for form-data names.
    private static function quote(string $value): string
    {
        return str_replace(["\r", "\n", '"'], ['%0D', '%0A', '%22'], $value);
    }
}
