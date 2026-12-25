<?php

declare(strict_types=1);

namespace GenderRecognition\Exception;

/**
 * HTTP 429: too many requests in a short time.
 */
class RateLimitError extends APIError
{
}
