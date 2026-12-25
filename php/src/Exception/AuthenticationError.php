<?php

declare(strict_types=1);

namespace GenderRecognition\Exception;

/**
 * HTTP 401: no API key or an invalid key. An older 404 "Invalid API key" answer is treated the same.
 */
class AuthenticationError extends APIError
{
}
