<?php

declare(strict_types=1);

namespace GenderRecognition\Internal;

/**
 * One file of a multipart request, ready to send.
 *
 * @internal
 */
final class Upload
{
    public function __construct(
        public readonly string $field,
        public readonly string $filename,
        public readonly string $contentType,
        public readonly string $data,
    ) {
    }
}
