<?php

declare(strict_types=1);

namespace GenderRecognition\Exception;

/**
 * HTTP 404 for anything other than an invalid key: usually a wrong `baseUrl`.
 */
class NotFoundError extends APIError
{
}
