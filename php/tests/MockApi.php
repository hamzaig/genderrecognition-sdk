<?php

declare(strict_types=1);

namespace GenderRecognition\Tests;

/**
 * Starts tests/server.php on a free local port and reads back what it received.
 */
final class MockApi
{
    public readonly string $baseUrl;

    private string $dir;

    /** @var resource */
    private $process;

    public function __construct()
    {
        $this->dir = sys_get_temp_dir() . '/gvr-php-sdk-' . bin2hex(random_bytes(6));
        mkdir($this->dir);
        $this->plan([['json' => ['success' => true]]]);

        $process = proc_open(
            [PHP_BINARY, __DIR__ . '/server.php', $this->dir],
            [0 => ['file', '/dev/null', 'r'], 1 => ['file', '/dev/null', 'w'], 2 => STDERR],
            $pipes,
        );
        if (!is_resource($process)) {
            throw new \RuntimeException('Could not start the test server.');
        }
        $this->process = $process;

        $deadline = microtime(true) + 10;
        while (!is_file("{$this->dir}/port")) {
            if (microtime(true) > $deadline) {
                $this->close();
                throw new \RuntimeException('The test server did not start.');
            }
            usleep(10_000);
        }
        $this->baseUrl = 'http://127.0.0.1:' . file_get_contents("{$this->dir}/port");
    }

    /**
     * Sets the answers for the next requests and forgets the requests seen so far.
     * Each reply is `{status, headers, json | text, delay (ms), drop}`; the last one repeats.
     *
     * @param list<array<string, mixed>> $replies
     */
    public function plan(array $replies): void
    {
        foreach (glob("{$this->dir}/requests/*.json") ?: [] as $file) {
            unlink($file);
        }
        file_put_contents("{$this->dir}/plan.tmp", json_encode($replies, JSON_THROW_ON_ERROR));
        rename("{$this->dir}/plan.tmp", "{$this->dir}/plan.json");
    }

    /**
     * The requests received since the last plan(), in order.
     *
     * @return list<array{method: string, path: string, headers: array<string, string>, head: string, body: string}>
     */
    public function requests(): array
    {
        $requests = [];
        for ($n = 1; is_file("{$this->dir}/requests/{$n}.json"); $n++) {
            $record = json_decode((string) file_get_contents("{$this->dir}/requests/{$n}.json"), true, 512, JSON_THROW_ON_ERROR);
            $record['body'] = base64_decode($record['body'], true);
            $requests[] = $record;
        }

        return $requests;
    }

    /**
     * @return array{method: string, path: string, headers: array<string, string>, head: string, body: string}
     */
    public function last(): array
    {
        $requests = $this->requests();
        if ($requests === []) {
            throw new \RuntimeException('The test server received no request.');
        }

        return $requests[count($requests) - 1];
    }

    public function close(): void
    {
        if (is_resource($this->process)) {
            proc_terminate($this->process);
            proc_close($this->process);
        }
        foreach (array_merge(glob("{$this->dir}/requests/*") ?: [], glob("{$this->dir}/*") ?: []) as $file) {
            is_dir($file) ? @rmdir($file) : @unlink($file);
        }
        @rmdir($this->dir);
    }

    /**
     * Parses a multipart/form-data request into its parts, in order.
     *
     * @param array{headers: array<string, string>, body: string} $request
     * @return list<array{name: string, filename: string|null, type: string|null, data: string}>
     */
    public static function form(array $request): array
    {
        if (preg_match('~^multipart/form-data; boundary=(\S+)$~', $request['headers']['content-type'] ?? '', $match) !== 1) {
            throw new \RuntimeException('Not a multipart request: ' . ($request['headers']['content-type'] ?? 'no content type'));
        }
        $boundary = $match[1];
        $body = $request['body'];
        $end = "--{$boundary}--\r\n";
        if (!str_starts_with($body, "--{$boundary}\r\n") || !str_ends_with($body, "\r\n{$end}")) {
            throw new \RuntimeException('The multipart body does not start and end with its boundary.');
        }
        $inner = substr($body, strlen("--{$boundary}\r\n"), -strlen("\r\n{$end}"));

        $parts = [];
        foreach (explode("\r\n--{$boundary}\r\n", $inner) as $piece) {
            [$head, $data] = explode("\r\n\r\n", $piece, 2);
            $part = ['name' => '', 'filename' => null, 'type' => null, 'data' => $data];
            foreach (explode("\r\n", $head) as $line) {
                if (preg_match('~^Content-Disposition: form-data; name="([^"]*)"(?:; filename="([^"]*)")?$~', $line, $found) === 1) {
                    $part['name'] = $found[1];
                    $part['filename'] = $found[2] ?? null;
                } elseif (preg_match('~^Content-Type: (.+)$~', $line, $found) === 1) {
                    $part['type'] = $found[1];
                } else {
                    throw new \RuntimeException("Unexpected multipart header: {$line}");
                }
            }
            $parts[] = $part;
        }

        return $parts;
    }

    /** A valid 16 kHz mono WAV file with a few silent samples. */
    public static function wav(): string
    {
        return 'RIFF' . pack('V', 44) . 'WAVE' . 'fmt ' . pack('VvvVVvv', 16, 1, 1, 16000, 32000, 2, 16) . 'data' . pack('V', 8) . str_repeat("\0", 8);
    }

    public static function png(): string
    {
        return (string) hex2bin('89504e470d0a1a0a0000000d49484452');
    }

    public static function jpeg(): string
    {
        return (string) hex2bin('ffd8ffe000104a46494600010100');
    }
}
