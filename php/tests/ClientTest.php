<?php

declare(strict_types=1);

namespace GenderRecognition\Tests;

use GenderRecognition\Exception\APIConnectionError;
use GenderRecognition\Exception\APIError;
use GenderRecognition\Exception\APITimeoutError;
use GenderRecognition\Exception\AuthenticationError;
use GenderRecognition\Exception\BadRequestError;
use GenderRecognition\Exception\GenderRecognitionError;
use GenderRecognition\Exception\InternalServerError;
use GenderRecognition\Exception\NotFoundError;
use GenderRecognition\Exception\QuotaExceededError;
use GenderRecognition\Exception\RateLimitError;
use GenderRecognition\FileInput;
use GenderRecognition\GenderRecognition;
use GenderRecognition\Internal\Core;
use PHPUnit\Framework\Attributes\DataProvider;
use PHPUnit\Framework\TestCase;

final class ClientTest extends TestCase
{
    private const KEY = 'test-key-123';
    private const NAME_OK = ['success' => true, 'name' => 'Alex Valen', 'gender' => 'Unisex', 'confidence' => 85, 'remainingRequests' => 2999];
    private const QUOTA = [
        'error' => [
            'code' => 'RATE_LIMIT_EXCEEDED',
            'message' => 'You have exceeded your free tier limit of 300 requests.',
            'detailedMessage' => 'Insufficient remaining requests. Required: 1, Available: 0',
            'details' => ['limit' => 300, 'used' => 300, 'reset_date' => '2026-07-01T00:00:00.000Z'],
            'suggested_action' => 'Please upgrade to a premium plan to continue using the API.',
        ],
    ];
    private const CSV = "firstName,lastName\nAlex,Valen\n";

    private static MockApi $api;

    /** @var list<string> */
    private array $tempFiles = [];

    public static function setUpBeforeClass(): void
    {
        self::$api = new MockApi();
    }

    public static function tearDownAfterClass(): void
    {
        self::$api->close();
    }

    protected function setUp(): void
    {
        self::$api->plan([['json' => self::NAME_OK]]);
    }

    protected function tearDown(): void
    {
        foreach ($this->tempFiles as $path) {
            @unlink($path);
            @rmdir(dirname($path));
        }
        $this->tempFiles = [];
    }

    private function client(mixed ...$options): GenderRecognition
    {
        return new GenderRecognition(...($options + ['apiKey' => self::KEY, 'baseUrl' => self::$api->baseUrl]));
    }

    private function tempFile(string $name, string $bytes): string
    {
        $dir = sys_get_temp_dir() . '/gvr-php-file-' . bin2hex(random_bytes(6));
        mkdir($dir);
        file_put_contents("{$dir}/{$name}", $bytes);

        return $this->tempFiles[] = "{$dir}/{$name}";
    }

    /**
     * Runs `$call`, which must throw, and returns what it threw.
     */
    private function thrownBy(callable $call): \Throwable
    {
        try {
            $call();
        } catch (\Throwable $error) {
            return $error;
        }
        self::fail('Nothing was thrown.');
    }

    /**
     * The file part of the last multipart request.
     *
     * @return array{name: string, filename: string|null, type: string|null, data: string}
     */
    private function lastFile(): array
    {
        return MockApi::form(self::$api->last())[0];
    }

    // The client ---------------------------------------------------------------

    public function testVersionMatchesTheChangelogAndTheUserAgent(): void
    {
        self::assertSame('1.1.0', GenderRecognition::VERSION);
        self::assertStringContainsString('## ' . GenderRecognition::VERSION . ' ', (string) file_get_contents(__DIR__ . '/../CHANGELOG.md'));
        self::assertSame('genderrecognition-php/' . GenderRecognition::VERSION, Core::USER_AGENT);
    }

    public function testTheClientNeedsAnApiKeyFromAnOptionOrTheEnvironment(): void
    {
        $name = GenderRecognition::API_KEY_ENV;
        $saved = getenv($name);
        putenv($name);
        unset($_ENV[$name], $_SERVER[$name]);
        try {
            $error = $this->thrownBy(static fn () => new GenderRecognition());
            self::assertSame(GenderRecognitionError::class, $error::class);
            self::assertStringContainsString('GENDERRECOGNITION_API_KEY', $error->getMessage());
            self::assertInstanceOf(GenderRecognitionError::class, $this->thrownBy(static fn () => new GenderRecognition(apiKey: '   ')));

            putenv("{$name}=from-env");
            (new GenderRecognition(baseUrl: self::$api->baseUrl))->genderByName('Alex');
            self::assertSame('from-env', self::$api->last()['headers']['apikey']);

            // A dotenv library may fill $_ENV without calling putenv().
            putenv($name);
            $_ENV[$name] = 'from-dotenv';
            (new GenderRecognition(baseUrl: self::$api->baseUrl))->genderByName('Alex');
            self::assertSame('from-dotenv', self::$api->last()['headers']['apikey']);

            // An option wins over the environment.
            $this->client()->genderByName('Alex');
            self::assertSame(self::KEY, self::$api->last()['headers']['apikey']);
        } finally {
            unset($_ENV[$name]);
            $saved === false ? putenv($name) : putenv("{$name}={$saved}");
        }
    }

    /**
     * @return iterable<string, array{array<string, mixed>}>
     */
    public static function badClientOptions(): iterable
    {
        yield 'timeout 0' => [['timeout' => 0.0]];
        yield 'negative timeout' => [['timeout' => -5.0]];
        yield 'infinite timeout' => [['timeout' => INF]];
        yield 'timeout that is not a number' => [['timeout' => NAN]];
        yield 'timeout too long' => [['timeout' => 2.0 ** 31]];
        yield 'negative retries' => [['maxRetries' => -1]];
        yield 'ftp base URL' => [['baseUrl' => 'ftp://example.com']];
        yield 'base URL without a host' => [['baseUrl' => 'https://']];
        yield 'key with a line break' => [['apiKey' => "bad\nkey"]];
        yield 'header name with a space' => [['headers' => ['X Trace' => 'abc']]];
        yield 'header value with a line break' => [['headers' => ['X-Trace' => "abc\r\napiKey: other"]]];
    }

    /**
     * @param array<string, mixed> $options
     */
    #[DataProvider('badClientOptions')]
    public function testBadClientOptionsAreRefused(array $options): void
    {
        $this->expectException(\InvalidArgumentException::class);
        $this->client(...$options);
    }

    public function testAnEmptyBaseUrlMeansTheDefault(): void
    {
        self::assertSame('https://api.genderrecognition.com', GenderRecognition::DEFAULT_BASE_URL);
        self::assertInstanceOf(GenderRecognition::class, new GenderRecognition(apiKey: self::KEY, baseUrl: ''));
    }

    public function testBadPerCallOptionsAreRefusedBeforeAnyRequest(): void
    {
        $gvr = $this->client();
        foreach ([0.0, -5.0, INF, NAN, 2.0 ** 31] as $timeout) {
            self::assertInstanceOf(\InvalidArgumentException::class, $this->thrownBy(static fn () => $gvr->genderByName('Alex', 'Valen', timeout: $timeout)), 'timeout ' . var_export($timeout, true));
            self::assertInstanceOf(\InvalidArgumentException::class, $this->thrownBy(static fn () => $gvr->voiceAge(FileInput::fromBytes(MockApi::wav()), timeout: $timeout)), 'timeout ' . var_export($timeout, true));
        }
        self::assertInstanceOf(\InvalidArgumentException::class, $this->thrownBy(static fn () => $gvr->genderByName('Alex', 'Valen', maxRetries: -1)));
        self::assertInstanceOf(\InvalidArgumentException::class, $this->thrownBy(static fn () => $gvr->voiceAge(FileInput::fromBytes(MockApi::wav()), maxRetries: -1)));
        self::assertSame([], self::$api->requests());
    }

    public function testTheKeyIsNotShownWhenTheClientIsDumped(): void
    {
        $gvr = $this->client();
        self::assertStringNotContainsString(self::KEY, print_r($gvr, true));
        ob_start();
        var_dump($gvr);
        self::assertStringNotContainsString(self::KEY, (string) ob_get_clean());
    }

    // Names ----------------------------------------------------------------------

    /**
     * @return iterable<string, array{string, string}>
     */
    public static function nameCalls(): iterable
    {
        yield 'genderByName' => ['genderByName', '/v1/voice-gender-recognition/api/name'];
        yield 'ageByName' => ['ageByName', '/v1/voice-gender-recognition/api/age'];
        yield 'ethnicityByName' => ['ethnicityByName', '/v1/voice-gender-recognition/api/ethnicity'];
        yield 'languageByName' => ['languageByName', '/v1/voice-gender-recognition/api/language'];
    }

    #[DataProvider('nameCalls')]
    public function testNameEndpointsPostJsonWithTheKeyAndReturnTheApisJson(string $method, string $path): void
    {
        $result = $this->client()->$method(' Alex ', 'Valen');

        self::assertSame(self::NAME_OK, $result);
        self::assertCount(1, self::$api->requests());
        $request = self::$api->last();
        self::assertSame('POST', $request['method']);
        self::assertSame($path, $request['path']);
        self::assertSame(self::KEY, $request['headers']['apikey']);
        self::assertSame('application/json', $request['headers']['content-type']);
        self::assertSame('application/json', $request['headers']['accept']);
        self::assertSame('genderrecognition-php/1.1.0', $request['headers']['user-agent']);
        self::assertSame('{"firstName":"Alex","lastName":"Valen"}', $request['body']);
        self::assertSame((string) strlen($request['body']), $request['headers']['content-length']);
        self::assertArrayNotHasKey('expect', $request['headers']);
    }

    public function testNamesAreSentAsUtf8(): void
    {
        $this->client()->ageByName('Zoë', "O'Néill/Ünal");
        self::assertSame('{"firstName":"Zoë","lastName":"O\'Néill/Ünal"}', self::$api->last()['body']);

        self::assertInstanceOf(\InvalidArgumentException::class, $this->thrownBy(fn () => $this->client()->ageByName("\xff", 'Valen')));
        self::assertCount(1, self::$api->requests());
    }

    public function testNamesAreCheckedBeforeAnyRequestIsSent(): void
    {
        $gvr = $this->client();
        foreach (['ageByName', 'ethnicityByName', 'languageByName'] as $method) {
            $error = $this->thrownBy(static fn () => $gvr->$method('Alex', '  '));
            self::assertInstanceOf(\InvalidArgumentException::class, $error);
            self::assertStringContainsString('lastName is required', $error->getMessage());
        }
        $error = $this->thrownBy(static fn () => $gvr->genderByName('', 'Valen'));
        self::assertInstanceOf(\InvalidArgumentException::class, $error);
        self::assertStringContainsString('firstName is required', $error->getMessage());
        self::assertSame([], self::$api->requests());
    }

    public function testGenderByNameWorksWithAFirstNameAlone(): void
    {
        $gvr = $this->client();
        self::assertSame(self::NAME_OK, $gvr->genderByName(' Maria '));
        self::assertSame('{"firstName":"Maria"}', self::$api->last()['body']);
        $gvr->genderByName('Maria', '  ');
        self::assertSame('{"firstName":"Maria"}', self::$api->last()['body']);
    }

    public function testFieldsTheSdkDoesNotKnowAreKept(): void
    {
        $reply = self::NAME_OK + ['newField' => ['nested' => [1, 2, 3]], 'another' => null];
        self::$api->plan([['json' => $reply]]);
        self::assertSame($reply, $this->client()->genderByName('Alex', 'Valen'));
    }

    // Files ----------------------------------------------------------------------

    public function testTheVoiceModelPicksTheEndpoint(): void
    {
        $gvr = $this->client();
        $wav = FileInput::fromBytes(MockApi::wav());
        $gvr->genderByVoice($wav);
        $gvr->genderByVoice($wav, model: 'v1');
        $gvr->genderByVoice($wav, model: 'v2');
        $gvr->genderByVoice($wav, 'v3');
        self::assertSame(
            ['/v1/voice-gender-recognition/api', '/v1/voice-gender-recognition/api', '/v1/voice-gender-recognition/api/v2', '/v1/voice-gender-recognition/api/v3'],
            array_column(self::$api->requests(), 'path'),
        );

        self::assertInstanceOf(\InvalidArgumentException::class, $this->thrownBy(static fn () => $gvr->genderByVoice($wav, model: 'v4')));
        self::assertCount(4, self::$api->requests());
    }

    /**
     * @return iterable<string, array{string, string, string}>
     */
    public static function fileCalls(): iterable
    {
        yield 'genderByVoice' => ['genderByVoice', '/v1/voice-gender-recognition/api', 'audio'];
        yield 'voiceAge' => ['voiceAge', '/v1/voice-age/api', 'audio'];
        yield 'deepfakeVoiceDetection' => ['deepfakeVoiceDetection', '/v1/deep-voice-fake/api', 'audio'];
        yield 'speechEmotion' => ['speechEmotion', '/v1/speech-emotion/api', 'audio'];
        yield 'audioQuality' => ['audioQuality', '/v1/audio/quality/api', 'audio'];
        yield 'genderByImage' => ['genderByImage', '/v1/image-gender/api', 'image'];
        yield 'ageByImage' => ['ageByImage', '/v1/image-gender/api/age', 'image'];
        yield 'validateCsv' => ['validateCsv', '/v1/voice-gender-recognition/api/csv/validate', 'csv'];
        yield 'processCsv' => ['processCsv', '/v1/voice-gender-recognition/api/csv', 'csv'];
    }

    #[DataProvider('fileCalls')]
    public function testEveryFileEndpointUploadsToItsDocumentedPathAndField(string $method, string $path, string $kind): void
    {
        [$bytes, $name, $type] = match ($kind) {
            'audio' => [MockApi::wav(), 'audio.wav', 'audio/wav'],
            'image' => [MockApi::png(), 'image.png', 'image/png'],
            'csv' => [self::CSV, 'names.csv', 'text/csv'],
        };
        self::$api->plan([['json' => ['success' => true]]]);

        $result = $this->client()->$method(FileInput::fromBytes($bytes));

        self::assertSame(['success' => true], $result);
        $request = self::$api->last();
        self::assertSame('POST', $request['method']);
        self::assertSame($path, $request['path']);
        self::assertSame(self::KEY, $request['headers']['apikey']);
        self::assertSame('application/json', $request['headers']['accept']);
        self::assertSame('genderrecognition-php/1.1.0', $request['headers']['user-agent']);
        self::assertSame((string) strlen($request['body']), $request['headers']['content-length']);
        self::assertArrayNotHasKey('expect', $request['headers']);

        // The exact bytes of the body: one part, named "file".
        self::assertSame(1, preg_match('~^multipart/form-data; boundary=(----genderrecognition[0-9a-f]{32})$~', $request['headers']['content-type'], $match));
        $boundary = $match[1];
        self::assertSame(
            "--{$boundary}\r\n"
            . "Content-Disposition: form-data; name=\"file\"; filename=\"{$name}\"\r\n"
            . "Content-Type: {$type}\r\n\r\n"
            . $bytes . "\r\n"
            . "--{$boundary}--\r\n",
            $request['body'],
        );
    }

    public function testALargeUploadArrivesWhole(): void
    {
        $bytes = MockApi::wav() . random_bytes(2 * 1024 * 1024);
        $this->client()->voiceAge(FileInput::fromBytes($bytes, 'long.wav'));
        self::assertSame($bytes, $this->lastFile()['data']);
        self::assertArrayNotHasKey('expect', self::$api->last()['headers']);
    }

    public function testSpeakerVerificationSendsReferenceAndCandidateFiles(): void
    {
        $candidate = MockApi::wav() . 'candidate';
        $this->client()->speakerVerification(FileInput::fromBytes(MockApi::wav(), 'enrolled.wav'), $this->tempFile('caller.wav', $candidate));

        $request = self::$api->last();
        self::assertSame('/v1/speaker-verification/api', $request['path']);
        self::assertSame(
            [
                ['name' => 'reference', 'filename' => 'enrolled.wav', 'type' => 'audio/wav', 'data' => MockApi::wav()],
                ['name' => 'candidate', 'filename' => 'caller.wav', 'type' => 'audio/wav', 'data' => $candidate],
            ],
            MockApi::form($request),
        );
    }

    public function testALocalPathIsReadAndKeepsItsName(): void
    {
        $gvr = $this->client();
        $path = $this->tempFile('my call.mp3', "ID3\x04binary\0data");

        foreach ([$path, new \SplFileInfo($path), 'file://' . str_replace(' ', '%20', $path), FileInput::fromPath($path)] as $input) {
            $gvr->voiceAge($input);
            self::assertSame(['name' => 'file', 'filename' => 'my call.mp3', 'type' => 'audio/mpeg', 'data' => "ID3\x04binary\0data"], $this->lastFile());
        }

        $gvr->voiceAge($path, filename: 'renamed.mp3');
        self::assertSame('renamed.mp3', $this->lastFile()['filename']);
        $gvr->voiceAge(FileInput::fromPath($path, 'upload.wav', 'audio/x-wav'));
        self::assertSame(['upload.wav', 'audio/x-wav'], [$this->lastFile()['filename'], $this->lastFile()['type']]);
    }

    public function testBytesGetAFileNameAndTypeFromTheirFirstBytes(): void
    {
        $gvr = $this->client();
        $gvr->voiceAge(FileInput::fromBytes(MockApi::wav()));
        self::assertSame(['audio.wav', 'audio/wav'], [$this->lastFile()['filename'], $this->lastFile()['type']]);
        $gvr->genderByImage(FileInput::fromBytes(MockApi::png()));
        self::assertSame(['image.png', 'image/png'], [$this->lastFile()['filename'], $this->lastFile()['type']]);
        $gvr->ageByImage(FileInput::fromBytes(MockApi::jpeg()));
        self::assertSame(['image.jpg', 'image/jpeg'], [$this->lastFile()['filename'], $this->lastFile()['type']]);
        $gvr->validateCsv(FileInput::fromBytes(self::CSV));
        self::assertSame(['names.csv', 'text/csv'], [$this->lastFile()['filename'], $this->lastFile()['type']]);

        // Bytes that are not recognised are sent as they are, under the default name.
        $gvr->voiceAge(FileInput::fromBytes('not audio'));
        self::assertSame(['audio', 'application/octet-stream', 'not audio'], [$this->lastFile()['filename'], $this->lastFile()['type'], $this->lastFile()['data']]);
        // A content type you give is used as it is.
        $gvr->voiceAge(FileInput::fromBytes(MockApi::wav(), contentType: 'video/mp4'));
        self::assertSame(['audio', 'video/mp4'], [$this->lastFile()['filename'], $this->lastFile()['type']]);
    }

    public function testStreamInputs(): void
    {
        $gvr = $this->client();
        $wav = MockApi::wav();

        // A stream on a local file keeps the file's name.
        $stream = fopen($this->tempFile('recording.wav', $wav), 'rb');
        self::assertIsResource($stream);
        $gvr->voiceAge($stream);
        self::assertSame(['name' => 'file', 'filename' => 'recording.wav', 'type' => 'audio/wav', 'data' => $wav], $this->lastFile());
        self::assertIsResource($stream, 'the stream is left open');
        fclose($stream);

        // A stream in memory has no name: one is given, or worked out from the bytes.
        $memory = fopen('php://memory', 'w+b');
        self::assertIsResource($memory);
        fwrite($memory, $wav);
        rewind($memory);
        $gvr->voiceAge(FileInput::fromStream($memory, 'upload.flac'));
        self::assertSame(['upload.flac', 'audio/flac', $wav], [$this->lastFile()['filename'], $this->lastFile()['type'], $this->lastFile()['data']]);
        rewind($memory);
        $gvr->voiceAge($memory);
        self::assertSame(['audio.wav', 'audio/wav'], [$this->lastFile()['filename'], $this->lastFile()['type']]);
        rewind($memory);
        $gvr->voiceAge($memory, filename: 'named.wav');
        self::assertSame('named.wav', $this->lastFile()['filename']);

        // It is read from its current position.
        fseek($memory, 4);
        $gvr->voiceAge(FileInput::fromStream($memory, 'tail.wav'));
        self::assertSame(substr($wav, 4), $this->lastFile()['data']);
        fclose($memory);

        self::assertInstanceOf(\InvalidArgumentException::class, $this->thrownBy(static fn () => FileInput::fromStream('call.wav')));
    }

    public function testInputsThatAreNotLocalFilesAreRefusedBeforeAnyRequest(): void
    {
        $gvr = $this->client();

        $error = $this->thrownBy(static fn () => $gvr->voiceAge('https://example.com/voice.wav'));
        self::assertInstanceOf(\InvalidArgumentException::class, $error);
        self::assertStringContainsString('genderByVoiceUrl()', $error->getMessage());
        self::assertInstanceOf(\InvalidArgumentException::class, $this->thrownBy(static fn () => $gvr->genderByImage('HTTP://example.com/a.png')));

        // Other schemes never reach PHP's stream wrappers.
        foreach (['ftp://example.com/a.wav', 'php://stdin', 'phar://archive.phar/a.wav', 'data://text/plain;base64,QQ==', 'data:text/plain,abc'] as $url) {
            $error = $this->thrownBy(static fn () => $gvr->voiceAge($url));
            self::assertInstanceOf(\InvalidArgumentException::class, $error, $url);
            self::assertStringContainsString('local file path', $error->getMessage());
        }

        // File contents passed as a string are refused with a hint.
        foreach ([self::CSV, MockApi::wav()] as $contents) {
            $error = $this->thrownBy(static fn () => $gvr->validateCsv($contents));
            self::assertInstanceOf(\InvalidArgumentException::class, $error);
            self::assertStringContainsString('FileInput::fromBytes', $error->getMessage());
        }

        foreach ([null, 42, ['call.wav'], new \stdClass()] as $input) {
            self::assertInstanceOf(\InvalidArgumentException::class, $this->thrownBy(static fn () => $gvr->voiceAge($input)));
        }
        self::assertInstanceOf(\InvalidArgumentException::class, $this->thrownBy(static fn () => $gvr->voiceAge(FileInput::fromBytes('x', 'a.wav', "audio/wav\r\nX: y"))));

        // A file that is not there, and a directory.
        foreach ([sys_get_temp_dir() . '/gvr-php-no-such-file.wav', sys_get_temp_dir()] as $path) {
            $error = $this->thrownBy(static fn () => $gvr->voiceAge($path));
            self::assertSame(\RuntimeException::class, $error::class);
            self::assertStringContainsString('Could not read file', $error->getMessage());
        }

        self::assertSame([], self::$api->requests());
    }

    public function testTheNameSentAlwaysEndsInAnExtensionTheApiAccepts(): void
    {
        $gvr = $this->client();
        $wav = MockApi::wav();
        $sent = [];
        $keep = function () use (&$sent): void {
            $sent[] = [$this->lastFile()['filename'], $this->lastFile()['type']];
        };

        $gvr->voiceAge(FileInput::fromBytes($wav), filename: 'voice.wave');
        $keep();
        $gvr->voiceAge(FileInput::fromBytes($wav, 'upload.bin'));
        $keep();
        $gvr->voiceAge(FileInput::fromBytes("OggS\0\0\0\0", 'clip.oga'));
        $keep();
        $gvr->voiceAge($this->tempFile('call.2024', $wav));
        $keep();
        $gvr->voiceAge($this->tempFile('video.MP4', "\0\0\0\x20ftypisom"));
        $keep();
        $gvr->genderByImage(FileInput::fromBytes(MockApi::jpeg(), 'photo.jfif'));
        $keep();
        $gvr->validateCsv(FileInput::fromBytes("ID3,lastName\nAlex,Valen\n"));
        $keep();
        $gvr->validateCsv(FileInput::fromBytes("firstName,lastName\n"), filename: 'people.txt');
        $keep();
        $gvr->voiceAge(FileInput::fromBytes($wav, 'a "quoted".wav'));
        $keep();

        self::assertSame(
            [
                ['voice.wave.wav', 'audio/wav'],
                ['upload.bin.wav', 'audio/wav'],
                ['clip.oga.ogg', 'audio/ogg'],
                ['call.2024.wav', 'audio/wav'],
                ['video.MP4', 'audio/mp4'],
                ['photo.jfif.jpg', 'image/jpeg'],
                ['names.csv', 'text/csv'],
                ['people.txt.csv', 'text/csv'],
                ['a %22quoted%22.wav', 'audio/wav'],
            ],
            $sent,
        );
    }

    public function testGenderByVoiceUrlSendsTheUrlAsJson(): void
    {
        $reply = ['success' => true, 'gender' => 'female', 'remainingRequests' => 10];
        self::$api->plan([['json' => $reply]]);
        $gvr = $this->client();

        self::assertSame($reply, $gvr->genderByVoiceUrl(' https://example.com/audio/voice.wav?x=1&y=2 '));
        $request = self::$api->last();
        self::assertSame('/v1/voice-gender-recognition/api/url', $request['path']);
        self::assertSame('application/json', $request['headers']['content-type']);
        self::assertSame('{"url":"https://example.com/audio/voice.wav?x=1&y=2"}', $request['body']);

        foreach (['', 'voice.wav', 'ftp://example.com/voice.wav', 'https://example.com/a b.wav'] as $url) {
            self::assertInstanceOf(\InvalidArgumentException::class, $this->thrownBy(static fn () => $gvr->genderByVoiceUrl($url)), $url);
        }
        self::assertCount(1, self::$api->requests());
    }

    // CSV ------------------------------------------------------------------------

    public function testProcessCsvReturnsJsonByDefaultAndCsvTextOnRequest(): void
    {
        $json = ['success' => true, 'data' => [], 'summary' => ['totalRows' => 0, 'processedRows' => 0, 'remainingRequests' => 5]];
        $csvOut = "firstName,lastName,gender\nAlex,Valen,Unisex\n";
        self::$api->plan([['json' => $json], ['text' => $csvOut, 'headers' => ['content-type' => 'text/csv']]]);
        $gvr = $this->client();

        self::assertSame($json, $gvr->processCsv(FileInput::fromBytes(self::CSV)));
        self::assertSame($csvOut, $gvr->processCsv(FileInput::fromBytes(self::CSV), responseFormat: 'csv'));

        [$first, $second] = self::$api->requests();
        self::assertSame('/v1/voice-gender-recognition/api/csv', $second['path']);
        self::assertSame('application/json', $first['headers']['accept']);
        self::assertSame('text/csv, application/json', $second['headers']['accept']);
        self::assertSame([['name' => 'file', 'filename' => 'names.csv', 'type' => 'text/csv', 'data' => self::CSV]], MockApi::form($first));
        self::assertSame(
            [
                ['name' => 'file', 'filename' => 'names.csv', 'type' => 'text/csv', 'data' => self::CSV],
                ['name' => 'responseFormat', 'filename' => null, 'type' => null, 'data' => 'csv'],
            ],
            MockApi::form($second),
        );

        self::assertInstanceOf(\InvalidArgumentException::class, $this->thrownBy(static fn () => $gvr->processCsv(FileInput::fromBytes('a'), responseFormat: 'xml')));
        self::assertCount(2, self::$api->requests());
    }

    public function testCsvTextLosesItsByteOrderMark(): void
    {
        self::$api->plan([['text' => "\xEF\xBB\xBFfirstName,lastName\n", 'headers' => ['content-type' => 'text/csv; charset=utf-8']]]);
        self::assertSame("firstName,lastName\n", $this->client()->processCsv(FileInput::fromBytes(self::CSV), 'csv'));
    }

    public function testProcessCsvDoesNotRetryUnlessAsked(): void
    {
        self::$api->plan([['status' => 503, 'json' => ['error' => 'busy'], 'headers' => ['retry-after' => '0']]]);
        $gvr = $this->client();

        self::assertInstanceOf(InternalServerError::class, $this->thrownBy(static fn () => $gvr->processCsv(FileInput::fromBytes(self::CSV))));
        self::assertCount(1, self::$api->requests());

        self::$api->plan([['status' => 503, 'json' => ['error' => 'busy'], 'headers' => ['retry-after' => '0']]]);
        self::assertInstanceOf(InternalServerError::class, $this->thrownBy(static fn () => $gvr->processCsv(FileInput::fromBytes(self::CSV), maxRetries: 2)));
        self::assertCount(3, self::$api->requests());

        // validateCsv retries like every other call.
        self::$api->plan([['status' => 503, 'json' => ['error' => 'busy'], 'headers' => ['retry-after' => '0']], ['json' => ['success' => true]]]);
        self::assertSame(['success' => true], $gvr->validateCsv(FileInput::fromBytes(self::CSV)));
        self::assertCount(2, self::$api->requests());
    }

    // Errors ---------------------------------------------------------------------

    /**
     * @return iterable<string, array{int, mixed, class-string<APIError>, string}>
     */
    public static function httpErrors(): iterable
    {
        yield '401' => [401, ['error' => 'API key is required'], AuthenticationError::class, 'API key is required'];
        yield '404 invalid key' => [404, ['error' => 'Invalid API key'], AuthenticationError::class, 'Invalid API key'];
        yield '404 route' => [404, ['error' => 'Route not found'], NotFoundError::class, 'Route not found'];
        yield '400 quota code' => [400, self::QUOTA, QuotaExceededError::class, self::QUOTA['error']['message']];
        yield '400 quota text' => [400, ['error' => 'Insufficient remaining requests'], QuotaExceededError::class, 'Insufficient remaining requests'];
        yield '402' => [402, [], QuotaExceededError::class, 'Request failed with HTTP 402'];
        yield '402 with a code' => [402, ['error' => ['code' => 'QUOTA_EXCEEDED']], QuotaExceededError::class, 'QUOTA_EXCEEDED'];
        yield '400' => [400, ['error' => 'First name is required'], BadRequestError::class, 'First name is required'];
        yield '400 top-level message' => [400, ['message' => 'File too large'], BadRequestError::class, 'File too large'];
        yield '403 from a proxy' => [403, 'Forbidden', BadRequestError::class, 'Request failed with HTTP 403: Forbidden'];
        yield '415 text' => [415, 'Unsupported', BadRequestError::class, 'Request failed with HTTP 415: Unsupported'];
        yield '429' => [429, ['error' => 'Too many requests from this IP, please try again after some time', 'status' => 429], RateLimitError::class, 'Too many requests from this IP, please try again after some time'];
        yield '500' => [500, ['error' => 'Internal server error'], InternalServerError::class, 'Internal server error'];
        yield '502 html' => [502, '<html><body>Bad gateway</body></html>', InternalServerError::class, 'Request failed with HTTP 502'];
    }

    /**
     * @param class-string<APIError> $class
     */
    #[DataProvider('httpErrors')]
    public function testHttpErrorsBecomeTypedErrorsWithTheApisDetails(int $status, mixed $body, string $class, string $message): void
    {
        self::$api->plan([is_string($body) ? ['status' => $status, 'text' => $body] : ['status' => $status, 'json' => $body]]);

        $error = $this->thrownBy(fn () => $this->client(maxRetries: 0)->genderByName('Alex', 'Valen'));

        self::assertSame($class, $error::class);
        self::assertInstanceOf(APIError::class, $error);
        self::assertInstanceOf(GenderRecognitionError::class, $error);
        self::assertSame($status, $error->status);
        self::assertSame($status, $error->getCode());
        self::assertSame($message, $error->getMessage());
        self::assertSame($body, $error->body);
        self::assertCount(1, self::$api->requests());
    }

    public function testAnApiErrorCarriesTheCodeDetailsAndHeaders(): void
    {
        self::$api->plan([['status' => 400, 'json' => self::QUOTA, 'headers' => ['X-Request-Id' => 'abc123']]]);

        $error = $this->thrownBy(fn () => $this->client()->voiceAge(FileInput::fromBytes(MockApi::wav())));

        self::assertInstanceOf(QuotaExceededError::class, $error);
        self::assertSame('RATE_LIMIT_EXCEEDED', $error->errorCode);
        self::assertSame(self::QUOTA['error']['detailedMessage'], $error->detailedMessage);
        self::assertSame(self::QUOTA['error']['details'], $error->details);
        self::assertSame(self::QUOTA['error']['suggested_action'], $error->suggestedAction);
        self::assertSame(self::QUOTA, $error->body);
        self::assertSame('application/json', $error->headers['content-type']);
        self::assertSame('abc123', $error->headers['x-request-id']);
    }

    public function testASuccessResponseThatIsNotJsonIsAnApiErrorAndAnEmptyOneIsAnEmptyArray(): void
    {
        self::$api->plan([['text' => '<html>ok</html>']]);
        $error = $this->thrownBy(fn () => $this->client()->genderByName('Alex', 'Valen'));
        self::assertSame(APIError::class, $error::class);
        self::assertSame(200, $error->status);
        self::assertSame('<html>ok</html>', $error->body);

        self::$api->plan([['text' => '']]);
        self::assertSame([], $this->client()->genderByName('Alex', 'Valen'));
    }

    public function testRedirectsAreNotFollowed(): void
    {
        self::$api->plan([['status' => 308, 'text' => '', 'headers' => ['location' => 'https://elsewhere.example/v1']]]);

        $error = $this->thrownBy(fn () => $this->client()->genderByName('Alex', 'Valen'));

        self::assertSame(APIError::class, $error::class);
        self::assertSame(308, $error->status);
        self::assertSame('The API redirected to https://elsewhere.example/v1. Check baseUrl.', $error->getMessage());
        self::assertCount(1, self::$api->requests());
    }

    // Account --------------------------------------------------------------------

    public function testAccountIsAGetWithTheKeyAndNoBody(): void
    {
        $account = ['success' => true, 'remainingRequests' => 135];
        self::$api->plan([['json' => $account]]);

        $result = $this->client(headers: ['content-type' => 'text/plain'])->account();

        self::assertSame($account, $result);
        self::assertCount(1, self::$api->requests());
        $request = self::$api->last();
        self::assertSame('GET', $request['method']);
        self::assertSame('/v1/account', $request['path']);
        self::assertSame(self::KEY, $request['headers']['apikey']);
        self::assertSame('genderrecognition-php/1.1.0', $request['headers']['user-agent']);
        self::assertSame('', $request['body']);
        self::assertArrayNotHasKey('content-type', $request['headers']);
        self::assertArrayNotHasKey('content-length', $request['headers']);
    }

    public function testAccountWithABadKeyIsAnAuthenticationError(): void
    {
        self::$api->plan([['status' => 401, 'json' => ['error' => 'Invalid API key', 'code' => 'INVALID_API_KEY']]]);

        $error = $this->thrownBy(fn () => $this->client()->account());

        self::assertSame(AuthenticationError::class, $error::class);
        self::assertSame(401, $error->status);
        self::assertSame('INVALID_API_KEY', $error->errorCode);
        self::assertSame('Invalid API key', $error->getMessage());
        self::assertCount(1, self::$api->requests());
    }

    // Retries and timeouts -------------------------------------------------------

    public function testRetries503And429ThenSucceeds(): void
    {
        self::$api->plan([
            ['status' => 503, 'json' => ['error' => 'busy'], 'headers' => ['retry-after' => '0']],
            ['status' => 429, 'json' => ['error' => 'slow down'], 'headers' => ['retry-after' => '0']],
            ['json' => self::NAME_OK],
        ]);

        self::assertSame(self::NAME_OK, $this->client()->genderByName('Alex', 'Valen'));

        $requests = self::$api->requests();
        self::assertCount(3, $requests);
        // Every attempt sends the same request.
        self::assertSame([$requests[0]['body'], $requests[0]['body']], [$requests[1]['body'], $requests[2]['body']]);
        self::assertSame(self::KEY, $requests[2]['headers']['apikey']);
    }

    /**
     * @return iterable<string, array{int}>
     */
    public static function retryStatuses(): iterable
    {
        foreach ([408, 429, 500, 502, 503, 504] as $status) {
            yield (string) $status => [$status];
        }
    }

    #[DataProvider('retryStatuses')]
    public function testEveryRetryStatusIsRetriedForFileCallsToo(int $status): void
    {
        self::$api->plan([['status' => $status, 'json' => ['error' => 'again'], 'headers' => ['retry-after' => '0']], ['json' => ['success' => true]]]);

        self::assertSame(['success' => true], $this->client()->voiceAge(FileInput::fromBytes(MockApi::wav())));

        $requests = self::$api->requests();
        self::assertCount(2, $requests);
        self::assertSame(MockApi::form($requests[0])[0]['data'], MockApi::form($requests[1])[0]['data']);
    }

    public function testRetryAfterSetsTheWait(): void
    {
        self::$api->plan([['status' => 429, 'json' => ['error' => 'slow down'], 'headers' => ['Retry-After' => '1']], ['json' => self::NAME_OK]]);

        $start = microtime(true);
        self::assertSame(self::NAME_OK, $this->client()->genderByName('Alex', 'Valen'));
        $waited = microtime(true) - $start;

        // The backoff before a first retry is at most 0.625 s, so a full second is the header's.
        self::assertGreaterThanOrEqual(1.0, $waited);
        self::assertLessThan(3.0, $waited);
        self::assertCount(2, self::$api->requests());
    }

    public function testTheWaitRule(): void
    {
        self::assertSame(0.0, Core::retryDelay(['retry-after' => '0'], 0));
        self::assertSame(7.0, Core::retryDelay(['retry-after' => '7'], 0));
        self::assertSame(1.5, Core::retryDelay(['retry-after' => ' 1.5 '], 3));
        self::assertSame(60.0, Core::retryDelay(['retry-after' => '3600'], 0), 'never more than a minute');

        $date = Core::retryDelay(['retry-after' => gmdate('D, d M Y H:i:s', time() + 30) . ' GMT'], 0);
        self::assertGreaterThanOrEqual(28.0, $date);
        self::assertLessThanOrEqual(30.0, $date);
        self::assertSame(60.0, Core::retryDelay(['retry-after' => gmdate('D, d M Y H:i:s', time() + 7200) . ' GMT'], 0));

        // Without a usable Retry-After: 0.5 s doubling up to 8 s, give or take a quarter.
        $bounds = [[0.375, 0.625], [0.75, 1.25], [1.5, 2.5], [3.0, 5.0], [6.0, 10.0], [6.0, 10.0], [6.0, 10.0]];
        foreach ($bounds as $attempt => [$low, $high]) {
            foreach ([[], ['retry-after' => ''], ['retry-after' => '-5'], ['retry-after' => 'soon'], ['retry-after' => 'Wed, 21 Oct 2015 07:28:00 GMT']] as $headers) {
                for ($i = 0; $i < 20; $i++) {
                    $delay = Core::retryDelay($headers, $attempt);
                    self::assertGreaterThanOrEqual($low, $delay);
                    self::assertLessThanOrEqual($high, $delay);
                }
            }
            $delay = Core::backoff($attempt);
            self::assertGreaterThanOrEqual($low, $delay);
            self::assertLessThanOrEqual($high, $delay);
        }
    }

    public function testNoRetryForA400AndMaxRetries0TurnsRetriesOff(): void
    {
        self::$api->plan([['status' => 400, 'json' => ['error' => 'First name is required']]]);
        self::assertInstanceOf(BadRequestError::class, $this->thrownBy(fn () => $this->client()->genderByName('Alex', 'Valen')));
        self::assertCount(1, self::$api->requests());

        $busy = [['status' => 503, 'json' => ['error' => 'busy'], 'headers' => ['retry-after' => '0']]];
        self::$api->plan($busy);
        self::assertInstanceOf(InternalServerError::class, $this->thrownBy(fn () => $this->client(maxRetries: 0)->genderByName('Alex', 'Valen')));
        self::assertCount(1, self::$api->requests());

        // The default is 2 retries: 3 attempts.
        self::$api->plan($busy);
        self::assertInstanceOf(InternalServerError::class, $this->thrownBy(fn () => $this->client()->genderByName('Alex', 'Valen')));
        self::assertCount(3, self::$api->requests());

        // A per-call setting replaces the client's.
        self::$api->plan($busy);
        self::assertInstanceOf(InternalServerError::class, $this->thrownBy(fn () => $this->client(maxRetries: 0)->genderByName('Alex', 'Valen', maxRetries: 4)));
        self::assertCount(5, self::$api->requests());
        self::$api->plan($busy);
        self::assertInstanceOf(InternalServerError::class, $this->thrownBy(fn () => $this->client()->genderByName('Alex', 'Valen', maxRetries: 0)));
        self::assertCount(1, self::$api->requests());
    }

    public function testADroppedConnectionIsRetriedThenReportedAsApiConnectionError(): void
    {
        self::$api->plan([['drop' => true], ['json' => self::NAME_OK]]);
        self::assertSame(self::NAME_OK, $this->client()->genderByName('Alex', 'Valen'));
        self::assertCount(2, self::$api->requests());

        self::$api->plan([['drop' => true]]);
        $error = $this->thrownBy(fn () => $this->client(maxRetries: 1)->genderByName('Alex', 'Valen'));
        self::assertSame(APIConnectionError::class, $error::class);
        self::assertInstanceOf(GenderRecognitionError::class, $error);
        self::assertStringStartsWith('Could not reach ' . self::$api->baseUrl . ': ', $error->getMessage());
        self::assertCount(2, self::$api->requests());
    }

    public function testAnAddressNothingListensOnIsAnApiConnectionError(): void
    {
        $error = $this->thrownBy(static fn () => (new GenderRecognition(apiKey: self::KEY, baseUrl: 'http://127.0.0.1:9', maxRetries: 0))->genderByName('Alex', 'Valen'));
        self::assertSame(APIConnectionError::class, $error::class);
        self::assertStringStartsWith('Could not reach http://127.0.0.1:9: ', $error->getMessage());
        self::assertStringNotContainsString(self::KEY, $error->getMessage() . $error->getTraceAsString());
    }

    public function testASlowAnswerTimesOutWithoutARetry(): void
    {
        self::$api->plan([['delay' => 700, 'json' => self::NAME_OK]]);
        $error = $this->thrownBy(fn () => $this->client(timeout: 0.2)->genderByName('Alex', 'Valen'));

        self::assertSame(APITimeoutError::class, $error::class);
        self::assertInstanceOf(APIConnectionError::class, $error);
        self::assertSame('No response within 0.2 s.', $error->getMessage());
        self::assertCount(1, self::$api->requests());

        // A per-call timeout replaces the client's.
        self::$api->plan([['delay' => 700, 'json' => ['success' => true]]]);
        $error = $this->thrownBy(fn () => $this->client()->voiceAge(FileInput::fromBytes(MockApi::wav()), timeout: 0.2));
        self::assertSame(APITimeoutError::class, $error::class);
        self::assertCount(1, self::$api->requests());

        self::$api->plan([['delay' => 300, 'json' => self::NAME_OK]]);
        self::assertSame(self::NAME_OK, $this->client(timeout: 0.1)->genderByName('Alex', 'Valen', timeout: 5));
    }

    // Headers --------------------------------------------------------------------

    public function testExtraHeadersAreSentButNeverReplaceTheKeyAndBaseUrlMayEndWithASlash(): void
    {
        $gvr = new GenderRecognition(
            apiKey: self::KEY,
            baseUrl: self::$api->baseUrl . '/',
            headers: ['X-Trace' => 'abc', 'APIKEY' => 'other', 'content-type' => 'text/plain', 'user-agent' => 'my-app/2'],
        );
        $gvr->genderByName('Alex', 'Valen');
        $gvr->voiceAge(FileInput::fromBytes(MockApi::wav()));

        [$first, $second] = self::$api->requests();
        self::assertSame('/v1/voice-gender-recognition/api/name', $first['path']);
        foreach ([$first, $second] as $request) {
            self::assertSame(self::KEY, $request['headers']['apikey']);
            self::assertSame('abc', $request['headers']['x-trace']);
            self::assertSame('my-app/2', $request['headers']['user-agent']);
            // Each of these headers is sent once.
            foreach (['apikey', 'content-type', 'user-agent', 'accept'] as $name) {
                self::assertSame(1, preg_match_all("/^{$name}:/im", $request['head']), $name);
            }
        }
        self::assertSame('application/json', $first['headers']['content-type']);
        self::assertStringStartsWith('multipart/form-data; boundary=', $second['headers']['content-type']);
        self::assertSame('file', MockApi::form($second)[0]['name']);
    }
}
