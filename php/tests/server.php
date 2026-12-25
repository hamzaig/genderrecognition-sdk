<?php

declare(strict_types=1);

// A local stand-in for the API, started by MockApi as a separate process:
//
//     php server.php <directory>
//
// It listens on a free port of 127.0.0.1 and writes the port to <directory>/port.
// Every request is saved, bytes untouched, as <directory>/requests/<n>.json. The
// answer to request n is entry n of the list in <directory>/plan.json (the last
// entry repeats): {status, headers, json | text, delay (ms), drop}.
//
// One loop serves all connections, so a delayed answer never holds up the
// requests that follow it.

$dir = $argv[1] ?? '';
if ($dir === '' || !is_dir($dir)) {
    fwrite(STDERR, "usage: php server.php <directory>\n");
    exit(2);
}

$server = stream_socket_server('tcp://127.0.0.1:0', $errno, $error);
if ($server === false) {
    fwrite(STDERR, "could not listen: {$error}\n");
    exit(1);
}
@mkdir("{$dir}/requests");
$port = (int) substr((string) strrchr((string) stream_socket_get_name($server, false), ':'), 1);
file_put_contents("{$dir}/port.tmp", (string) $port);
rename("{$dir}/port.tmp", "{$dir}/port");

/** @var array<int, array{socket: resource, buffer: string, replyAt: float|null, response: string|null}> $connections */
$connections = [];

while (true) {
    $read = [$server];
    $wait = 1.0;
    foreach ($connections as $connection) {
        if ($connection['replyAt'] === null) {
            $read[] = $connection['socket'];
        } else {
            $wait = max(0.0, min($wait, $connection['replyAt'] - microtime(true)));
        }
    }
    $write = $except = null;
    $ready = @stream_select($read, $write, $except, (int) $wait, (int) (($wait - (int) $wait) * 1_000_000));
    if ($ready === 0 && $connections === [] && !is_dir($dir)) {
        exit(0); // the test run is over, or it crashed
    }

    foreach ($ready ? $read : [] as $socket) {
        if ($socket === $server) {
            $client = @stream_socket_accept($server, 0);
            if ($client !== false) {
                stream_set_blocking($client, false);
                $connections[get_resource_id($client)] = ['socket' => $client, 'buffer' => '', 'replyAt' => null, 'response' => null];
            }
            continue;
        }

        $id = get_resource_id($socket);
        $chunk = fread($socket, 1 << 20);
        if ($chunk === false || ($chunk === '' && feof($socket))) {
            fclose($socket);
            unset($connections[$id]);
            continue;
        }
        $connections[$id]['buffer'] .= $chunk;
        $buffer = $connections[$id]['buffer'];
        if (!str_contains($buffer, "\r\n\r\n")) {
            continue;
        }
        [$head, $body] = explode("\r\n\r\n", $buffer, 2);
        $lines = explode("\r\n", $head);
        [$method, $path] = explode(' ', (string) array_shift($lines));
        $headers = [];
        foreach ($lines as $line) {
            [$name, $value] = explode(':', $line, 2);
            $headers[strtolower(trim($name))] = trim($value);
        }
        if (strlen($body) < (int) ($headers['content-length'] ?? 0)) {
            continue;
        }

        $count = count(glob("{$dir}/requests/*.json") ?: []) + 1;
        $record = ['method' => $method, 'path' => $path, 'headers' => $headers, 'head' => $head, 'body' => base64_encode($body)];
        file_put_contents("{$dir}/requests/{$count}.tmp", json_encode($record));
        rename("{$dir}/requests/{$count}.tmp", "{$dir}/requests/{$count}.json");

        $plan = json_decode((string) @file_get_contents("{$dir}/plan.json"), true) ?: [[]];
        $reply = $plan[$count - 1] ?? $plan[count($plan) - 1];
        $response = null;
        if (empty($reply['drop'])) {
            $isJson = array_key_exists('json', $reply);
            $content = $isJson ? (string) json_encode($reply['json']) : (string) ($reply['text'] ?? '');
            $out = ['content-type' => $isJson ? 'application/json' : 'text/plain'];
            foreach ($reply['headers'] ?? [] as $name => $value) {
                $out[strtolower((string) $name)] = (string) $value;
            }
            $out['content-length'] = (string) strlen($content);
            $out['connection'] = 'close';
            $response = 'HTTP/1.1 ' . ($reply['status'] ?? 200) . " Reply\r\n";
            foreach ($out as $name => $value) {
                $response .= "{$name}: {$value}\r\n";
            }
            $response .= "\r\n" . $content;
        }
        $connections[$id]['replyAt'] = microtime(true) + ((int) ($reply['delay'] ?? 0)) / 1000;
        $connections[$id]['response'] = $response;
    }

    foreach ($connections as $id => $connection) {
        if ($connection['replyAt'] !== null && $connection['replyAt'] <= microtime(true)) {
            if ($connection['response'] !== null) {
                stream_set_blocking($connection['socket'], true);
                @fwrite($connection['socket'], $connection['response']);
            }
            @fclose($connection['socket']);
            unset($connections[$id]);
        }
    }
}
