<?php

declare(strict_types=1);

namespace GenderRecognition;

/**
 * A file to upload, with an explicit file name or content type.
 *
 * File methods also take a local path (`string` or `\SplFileInfo`) or an open
 * stream resource directly. Use this class when the file is a string of bytes,
 * or when you want to set the name or the content type:
 *
 * ```php
 * FileInput::fromBytes($bytes, 'call.wav');
 * FileInput::fromStream($stream, 'call.wav');
 * FileInput::fromPath('/tmp/upload_x7', 'call.wav');
 * ```
 *
 * Web URLs are not downloaded: use `genderByVoiceUrl()` for audio links, or
 * download the file yourself.
 */
final class FileInput
{
    /** @internal */
    public const PATH = 'path';
    /** @internal */
    public const BYTES = 'bytes';
    /** @internal */
    public const STREAM = 'stream';

    /**
     * @param mixed $data A path, a string of bytes or a stream resource, as `$source` says.
     */
    private function __construct(
        /** @internal */
        public readonly string $source,
        /** @internal */
        public readonly mixed $data,
        /** File name with extension, for example `call.wav`. */
        public readonly ?string $filename,
        /** MIME type, for example `audio/wav`. */
        public readonly ?string $contentType,
    ) {
    }

    /**
     * A local file.
     *
     * @param string|\SplFileInfo $path A local path or a `file:` URL.
     * @param string|null $filename Name to send in place of the file's own, for example `call.wav`.
     * @param string|null $contentType MIME type. Worked out from the name or the first bytes when left out.
     */
    public static function fromPath(string|\SplFileInfo $path, ?string $filename = null, ?string $contentType = null): self
    {
        return new self(self::PATH, $path instanceof \SplFileInfo ? $path->getPathname() : $path, $filename, $contentType);
    }

    /**
     * The contents of a file, as a string of bytes.
     *
     * @param string $bytes The file's contents.
     * @param string|null $filename File name with extension, for example `call.wav`. The API checks the
     *     type by extension, so pass it when you know it. Without one, common formats are recognised
     *     from the first bytes.
     * @param string|null $contentType MIME type. Worked out from the name or the first bytes when left out.
     */
    public static function fromBytes(string $bytes, ?string $filename = null, ?string $contentType = null): self
    {
        return new self(self::BYTES, $bytes, $filename, $contentType);
    }

    /**
     * An open stream, for example from `fopen()`. It is read from its current
     * position to its end and left open.
     *
     * @param resource $stream A readable stream resource.
     * @param string|null $filename File name with extension, for example `call.wav`. A stream opened
     *     on a local file uses that file's name when this is left out.
     * @param string|null $contentType MIME type. Worked out from the name or the first bytes when left out.
     */
    public static function fromStream(mixed $stream, ?string $filename = null, ?string $contentType = null): self
    {
        if (!is_resource($stream) || get_resource_type($stream) !== 'stream') {
            throw new \InvalidArgumentException('FileInput::fromStream() needs an open stream resource, for example from fopen().');
        }

        return new self(self::STREAM, $stream, $filename, $contentType);
    }

    /**
     * The same file with another name.
     *
     * @internal
     */
    public function named(string $filename): self
    {
        return new self($this->source, $this->data, $filename, $this->contentType);
    }
}
