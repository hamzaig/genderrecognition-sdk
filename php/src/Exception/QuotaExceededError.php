<?php

declare(strict_types=1);

namespace GenderRecognition\Exception;

/**
 * Not enough credits left on the key (HTTP 402, or 400 with `RATE_LIMIT_EXCEEDED`).
 */
class QuotaExceededError extends APIError
{
}
