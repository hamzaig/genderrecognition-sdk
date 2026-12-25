<?php

declare(strict_types=1);

namespace GenderRecognition\Exception;

/**
 * HTTP 401 (no API key) or 404 with "Invalid API key".
 */
class AuthenticationError extends APIError
{
}
