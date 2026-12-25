<?php

declare(strict_types=1);

namespace GenderRecognition\Exception;

/**
 * No complete answer within the timeout.
 */
class APITimeoutError extends APIConnectionError
{
}
