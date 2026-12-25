<?php

declare(strict_types=1);

namespace GenderRecognition\Exception;

/**
 * HTTP 400 and other 4xx: the request was not valid (a missing name, an unsupported file type and so on).
 */
class BadRequestError extends APIError
{
}
