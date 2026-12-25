<?php

declare(strict_types=1);

namespace GenderRecognition\Exception;

/**
 * Base class of the exceptions this package throws for a failed API call.
 *
 * Wrong arguments (a missing name, an unsupported model) throw an
 * `\InvalidArgumentException` before any request is sent. A file that cannot
 * be read throws a `\RuntimeException`.
 */
class GenderRecognitionError extends \RuntimeException
{
}
