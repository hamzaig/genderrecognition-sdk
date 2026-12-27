import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:genderrecognition/genderrecognition.dart';
import 'package:genderrecognition/src/core.dart' show backoff, retryDelay;
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

import 'support/mock_api.dart';

const key = 'test_key_123';
const nameOk = {
  'success': true,
  'name': 'Alex Valen',
  'gender': 'Unisex',
  'confidence': 85,
  'remainingRequests': 2999,
};
const quota = {
  'success': false,
  'error': {
    'code': 'RATE_LIMIT_EXCEEDED',
    'message': 'You have used all of your requests.',
    'detailedMessage': 'Required: 5, available: 0.',
    'details': {'limit': 300, 'used': 300, 'reset_date': '2027-01-01'},
    'suggested_action': 'Upgrade your plan.',
  },
};

/// Runs [body] against a stand-in API and a client that points at it.
Future<void> withApi(
  Handler? handler,
  Future<void> Function(GenderRecognition gvr, MockApi api) body, {
  int maxRetries = 2,
  Duration timeout = const Duration(seconds: 10),
  Map<String, String>? headers,
}) async {
  final api = await MockApi.start(handler);
  final gvr = GenderRecognition(
    apiKey: key,
    baseUrl: api.baseUrl,
    maxRetries: maxRetries,
    timeout: timeout,
    headers: headers,
  );
  try {
    await body(gvr, api);
  } finally {
    gvr.close();
    await api.close();
  }
}

FileInput wav([String? filename]) =>
    FileInput.bytes(wavBytes(), filename: filename);

FileInput csv(String text, [String? filename]) =>
    FileInput.bytes(utf8.encode(text), filename: filename);

Future<Directory> tempDir() async {
  final dir = await Directory.systemTemp.createTemp('genderrecognition-test-');
  addTearDown(() => dir.delete(recursive: true));
  return dir;
}

void main() {
  test('version matches pubspec.yaml', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(pubspec, contains('\nversion: $version\n'));
  });

  group('the client', () {
    test('needs an API key', () {
      expect(
        () => GenderRecognition(apiKey: '  '),
        throwsA(isA<GenderRecognitionException>().having(
          (e) => e.message,
          'message',
          allOf(contains('GENDERRECOGNITION_API_KEY'), contains('/key')),
        )),
      );
    });

    test('reads the key from the environment', () async {
      Future<String> run(String value) async {
        final result = await Process.run(
          Platform.resolvedExecutable,
          ['run', 'test/support/env_key.dart'],
          environment: {apiKeyEnv: value},
        );
        return (result.stdout as String).trim();
      }

      expect(await run('from_env'), 'ok');
      expect(await run(''), startsWith('missing: Missing API key.'));
    }, timeout: const Timeout(Duration(minutes: 2)));

    test('refuses bad options', () {
      expect(
        () => GenderRecognition(apiKey: key, baseUrl: 'ftp://example.com'),
        throwsArgumentError,
      );
      expect(
        () => GenderRecognition(apiKey: key, baseUrl: 'example.com'),
        throwsArgumentError,
      );
      expect(
        () => GenderRecognition(apiKey: key, timeout: Duration.zero),
        throwsArgumentError,
      );
      expect(
        () => GenderRecognition(apiKey: key, maxRetries: -1),
        throwsArgumentError,
      );
      expect(
        () => GenderRecognition(apiKey: 'line\nbreak'),
        throwsArgumentError,
      );
    });

    test('refuses bad per-call options before any request', () async {
      await withApi(null, (gvr, api) async {
        expect(
          gvr.genderByName(
            firstName: 'Alex',
            options: const RequestOptions(timeout: Duration.zero),
          ),
          throwsArgumentError,
        );
        expect(
          gvr.voiceAge(wav(), options: const RequestOptions(maxRetries: -1)),
          throwsArgumentError,
        );
        await pumpEventQueue();
        expect(api.requests, isEmpty);
      });
    });

    test('leaves a client it was given open', () async {
      var closed = false;
      final inner = _ClosingClient(() => closed = true);
      GenderRecognition(apiKey: key, client: inner).close();
      expect(closed, isFalse);
    });
  });

  group('name calls', () {
    test('post JSON with the key and return typed results', () async {
      await withApi((request, _) {
        return Reply(json: {
          ...nameOk,
          'age': 34,
          'ethnicity': 'Example',
          'language': 'English',
          'newField': {'nested': true},
        });
      }, (gvr, api) async {
        final gender =
            await gvr.genderByName(firstName: ' Alex ', lastName: 'Valen');
        final age = await gvr.ageByName(firstName: 'Alex', lastName: 'Valen');
        final ethnicity =
            await gvr.ethnicityByName(firstName: 'Alex', lastName: 'Valen');
        final language =
            await gvr.languageByName(firstName: 'Alex', lastName: 'Valen');

        expect(api.requests.map((r) => r.path), [
          '/v1/voice-gender-recognition/api/name',
          '/v1/voice-gender-recognition/api/age',
          '/v1/voice-gender-recognition/api/ethnicity',
          '/v1/voice-gender-recognition/api/language',
        ]);
        for (final request in api.requests) {
          expect(request.method, 'POST');
          expect(request.headers['apikey'], key);
          expect(request.headers['content-type'], 'application/json');
          expect(request.headers['accept'], 'application/json');
          expect(
            request.headers['user-agent'],
            'genderrecognition-dart/$version',
          );
          expect(request.json, {'firstName': 'Alex', 'lastName': 'Valen'});
        }

        expect(gender.success, isTrue);
        expect(gender.name, 'Alex Valen');
        expect(gender.gender, 'Unisex');
        expect(gender.confidence, 85);
        expect(gender.remainingRequests, 2999);
        expect(gender.raw['newField'], {'nested': true});
        expect(age.age, 34);
        expect(ethnicity.ethnicity, 'Example');
        expect(language.language, 'English');
      });
    });

    test('are checked before any request is sent', () async {
      await withApi(null, (gvr, api) async {
        expect(gvr.genderByName(firstName: '  '), throwsArgumentError);
        expect(
          gvr.ageByName(firstName: 'Alex', lastName: ' '),
          throwsArgumentError,
        );
        expect(
          gvr.ethnicityByName(firstName: '', lastName: 'Valen'),
          throwsArgumentError,
        );
        expect(
          gvr.languageByName(firstName: 'Alex', lastName: ''),
          throwsArgumentError,
        );
        await pumpEventQueue();
        expect(api.requests, isEmpty);
      });
    });

    test('gender by name works with a first name alone', () async {
      await withApi((_, __) => const Reply(json: nameOk), (gvr, api) async {
        await gvr.genderByName(firstName: 'Alex');
        await gvr.genderByName(firstName: 'Alex', lastName: '  ');
        expect(api.requests[0].json, {'firstName': 'Alex'});
        expect(api.requests[1].json, {'firstName': 'Alex'});
      });
    });
  });

  group('file calls', () {
    test('the voice model picks the endpoint', () async {
      await withApi(
        (_, __) => const Reply(
          json: {'success': true, 'gender': 'female', 'confidence': 97.5},
        ),
        (gvr, api) async {
          final result = await gvr.genderByVoice(wav('a.wav'));
          await gvr.genderByVoice(wav('a.wav'), model: VoiceModel.v1);
          await gvr.genderByVoice(wav('a.wav'), model: VoiceModel.v2);
          await gvr.genderByVoice(wav('a.wav'), model: VoiceModel.v3);
          expect(result.gender, 'female');
          expect(result.confidence, 97.5);
          expect(api.requests.map((r) => r.path), [
            '/v1/voice-gender-recognition/api',
            '/v1/voice-gender-recognition/api',
            '/v1/voice-gender-recognition/api/v2',
            '/v1/voice-gender-recognition/api/v3',
          ]);
        },
      );
    });

    test('upload to the documented path and field', () async {
      await withApi(null, (gvr, api) async {
        await gvr.genderByVoice(wav('a.wav'));
        await gvr.voiceAge(wav('a.wav'));
        await gvr.deepfakeVoiceDetection(wav('a.wav'));
        await gvr.speechEmotion(wav('a.wav'));
        await gvr.audioQuality(wav('a.wav'));
        await gvr.genderByImage(FileInput.bytes(png, filename: 'p.png'));
        await gvr.ageByImage(FileInput.bytes(jpeg, filename: 'p.jpg'));
        await gvr.validateCsv(csv('firstName,lastName\nAlex,Valen\n', 'n.csv'));

        expect(api.requests.map((r) => r.path), [
          '/v1/voice-gender-recognition/api',
          '/v1/voice-age/api',
          '/v1/deep-voice-fake/api',
          '/v1/speech-emotion/api',
          '/v1/audio/quality/api',
          '/v1/image-gender/api',
          '/v1/image-gender/api/age',
          '/v1/voice-gender-recognition/api/csv/validate',
        ]);
        final expected = [
          for (var i = 0; i < 5; i += 1) ['a.wav', 'audio/wav'],
          ['p.png', 'image/png'],
          ['p.jpg', 'image/jpeg'],
          ['n.csv', 'text/csv'],
        ];
        for (var i = 0; i < api.requests.length; i += 1) {
          final request = api.requests[i];
          expect(request.method, 'POST');
          expect(request.headers['apikey'], key);
          expect(request.headers['accept'], 'application/json');
          expect(
            request.headers['content-type'],
            startsWith('multipart/form-data; boundary='),
          );
          expect(
            request.headers['content-length'],
            '${request.body.length}',
          );
          final parts = request.form;
          expect(parts, hasLength(1));
          expect(parts.single.name, 'file');
          expect(
              [parts.single.filename, parts.single.contentType], expected[i]);
        }
        expect(api.requests[0].form.single.bytes, wavBytes());
        expect(api.requests[5].form.single.bytes, png);
      });
    });

    test('a local path is read and keeps its name', () async {
      final dir = await tempDir();
      final file = File('${dir.path}/call one.wav')
        ..writeAsBytesSync(wavBytes());
      await withApi(null, (gvr, api) async {
        await gvr.voiceAge(FileInput.path(file.path));
        await gvr.voiceAge(FileInput.path(file.uri.toString()));
        await gvr.voiceAge(FileInput.path(file.path, filename: 'other.wav'));
        expect(
          api.requests.map((r) => r.form.single.filename),
          ['call one.wav', 'call one.wav', 'other.wav'],
        );
        expect(api.requests[1].form.single.bytes, wavBytes());
        await expectLater(
          gvr.voiceAge(FileInput.path('${dir.path}/missing.wav')),
          throwsA(isA<FileSystemException>()),
        );
      });
    });

    test('bytes get a name and type from their first bytes', () async {
      await withApi(null, (gvr, api) async {
        await gvr.voiceAge(FileInput.bytes(wavBytes()));
        await gvr.genderByImage(FileInput.bytes(png));
        await gvr.ageByImage(FileInput.bytes(jpeg));
        await gvr.voiceAge(FileInput.bytes(utf8.encode('ID3\x03rest')));
        await gvr.voiceAge(FileInput.bytes([1, 2, 3, 4, 5]));
        await gvr.voiceAge(
          FileInput.bytes([1, 2, 3, 4], contentType: 'audio/flac'),
        );
        expect(
          api.requests.map(
            (r) => [r.form.single.filename, r.form.single.contentType],
          ),
          [
            ['audio.wav', 'audio/wav'],
            ['image.png', 'image/png'],
            ['image.jpg', 'image/jpeg'],
            ['audio.mp3', 'audio/mpeg'],
            ['audio', 'application/octet-stream'],
            ['audio.flac', 'audio/flac'],
          ],
        );
      });
    });

    test('a stream is read, and its length is checked', () async {
      await withApi(null, (gvr, api) async {
        final bytes = wavBytes();
        Stream<List<int>> chunks() => Stream.fromIterable([
              bytes.sublist(0, 10),
              bytes.sublist(10),
            ]);
        await gvr.voiceAge(FileInput.stream(
          chunks(),
          filename: 'stream.wav',
          length: bytes.length,
        ));
        await gvr.voiceAge(FileInput.stream(chunks()));
        expect(api.requests[0].form.single.filename, 'stream.wav');
        expect(api.requests[0].form.single.bytes, bytes);
        expect(api.requests[1].form.single.filename, 'audio.wav');
        await expectLater(
          gvr.voiceAge(FileInput.stream(chunks(), length: 5)),
          throwsArgumentError,
        );
        expect(api.requests, hasLength(2));
      });
    });

    test('a stream is sent again on a retry', () async {
      await withApi(
        (_, count) => count == 1
            ? const Reply(status: 503, headers: {'retry-after': '0'})
            : const Reply(json: {'success': true}),
        (gvr, api) async {
          await gvr.voiceAge(FileInput.stream(
            Stream.value(wavBytes()),
            filename: 'a.wav',
          ));
          expect(api.requests, hasLength(2));
          expect(api.requests[1].form.single.bytes, wavBytes());
        },
      );
    });

    test('web URLs and file contents are not taken as paths', () async {
      await withApi(null, (gvr, api) async {
        await expectLater(
          gvr.genderByImage(FileInput.path('https://example.com/photo.jpg')),
          throwsA(isA<ArgumentError>().having(
            (e) => '${e.message}',
            'message',
            contains('genderByVoiceUrl'),
          )),
        );
        await expectLater(
          gvr.validateCsv(FileInput.path('firstName,lastName\nAlex,Valen\n')),
          throwsA(isA<ArgumentError>().having(
            (e) => '${e.message}',
            'message',
            contains('file contents'),
          )),
        );
        expect(api.requests, isEmpty);
      });
    });

    test('the name sent always ends in an extension the API accepts', () async {
      final dir = await tempDir();
      String temp(String name, List<int> bytes) {
        File('${dir.path}/$name').writeAsBytesSync(bytes);
        return '${dir.path}/$name';
      }

      await withApi(null, (gvr, api) async {
        await gvr.voiceAge(wav('voice.wave'));
        await gvr.voiceAge(wav('upload.bin'));
        await gvr.voiceAge(
          FileInput.bytes(utf8.encode('OggS\x00\x00\x00\x00'),
              filename: 'clip.oga'),
        );
        await gvr.voiceAge(FileInput.path(temp('call.2024', wavBytes())));
        await gvr.voiceAge(FileInput.path(
          temp('video.MP4', [0, 0, 0, 0x20, ...utf8.encode('ftypisom')]),
        ));
        await gvr.genderByImage(
          FileInput.bytes(jpeg, filename: 'photo.jfif'),
        );
        await gvr.validateCsv(csv('ID3,lastName\nAlex,Valen\n'));
        await gvr.validateCsv(csv('firstName,lastName\n', 'people.txt'));
        await gvr.voiceAge(wav('  '));
        expect(
          api.requests.map(
            (r) => [r.form.single.filename, r.form.single.contentType],
          ),
          [
            ['voice.wave.wav', 'audio/wav'],
            ['upload.bin.wav', 'audio/wav'],
            ['clip.oga.ogg', 'audio/ogg'],
            ['call.2024.wav', 'audio/wav'],
            ['video.MP4', 'audio/mp4'],
            ['photo.jfif.jpg', 'image/jpeg'],
            ['names.csv', 'text/csv'],
            ['people.txt.csv', 'text/csv'],
            ['audio.wav', 'audio/wav'],
          ],
        );
      });
    });

    test('a file name with a quote is escaped', () async {
      await withApi(null, (gvr, api) async {
        await gvr.voiceAge(wav('my "best" call.wav'));
        expect(
          api.requests.single.form.single.filename,
          'my %22best%22 call.wav',
        );
      });
    });

    test('genderByVoiceUrl sends the URL as JSON', () async {
      await withApi(
        (_, __) => const Reply(json: {'success': true, 'gender': 'male'}),
        (gvr, api) async {
          final result =
              await gvr.genderByVoiceUrl(' https://example.com/a.wav ');
          expect(result.gender, 'male');
          expect(result.confidence, isNull);
          final request = api.requests.single;
          expect(request.path, '/v1/voice-gender-recognition/api/url');
          expect(request.headers['content-type'], 'application/json');
          expect(request.json, {'url': 'https://example.com/a.wav'});
          expect(gvr.genderByVoiceUrl('a.wav'), throwsArgumentError);
          expect(gvr.genderByVoiceUrl('ftp://x/a.wav'), throwsArgumentError);
          await pumpEventQueue();
          expect(api.requests, hasLength(1));
        },
      );
    });

    test('speakerVerification sends reference and candidate files', () async {
      await withApi(
        (_, __) => const Reply(json: {
          'success': true,
          'same_speaker': true,
          'similarity': 81.2,
          'threshold': 50,
          'reference_audio': {'duration': 3.1, 'sample_rate': 16000},
          'candidate_audio': {'duration': 2, 'sample_rate': 8000, 'x': 1},
        }),
        (gvr, api) async {
          final result = await gvr.speakerVerification(
            wav('enrolled.wav'),
            FileInput.bytes(wavBytes()),
          );
          final request = api.requests.single;
          expect(request.path, '/v1/speaker-verification/api');
          expect(
            request.form.map((p) => [p.name, p.filename, p.contentType]),
            [
              ['reference', 'enrolled.wav', 'audio/wav'],
              ['candidate', 'audio.wav', 'audio/wav'],
            ],
          );
          expect(result.sameSpeaker, isTrue);
          expect(result.similarity, 81.2);
          expect(result.threshold, 50);
          expect(result.referenceAudio.duration, 3.1);
          expect(result.candidateAudio.sampleRate, 8000);
          expect(result.candidateAudio.raw['x'], 1);
        },
      );
    });
  });

  group('CSV', () {
    const input = 'firstName,lastName\nAlex,Valen\n';

    test('processCsv returns an object and sends no format field', () async {
      await withApi(
        (_, __) => const Reply(json: {
          'success': true,
          'data': [
            {
              'firstName': 'Alex',
              'lastName': 'Valen',
              'team': 'blue',
              'gender': 'Unisex',
              'genderProbability': 85,
              'age': 34,
              'ageProbability': 60,
              'ethnicity': null,
              'ethnicityProbability': 0,
              'language': 'English',
              'languageProbability': 70,
            },
            {'first_name': 'Sam', 'last_name': 'Doe', 'error': 'failed'},
          ],
          'summary': {
            'totalRows': 2,
            'processedRows': 1,
            'remainingRequests': 298,
          },
        }),
        (gvr, api) async {
          final result = await gvr.processCsv(csv(input, 'names.csv'));
          final request = api.requests.single;
          expect(request.path, '/v1/voice-gender-recognition/api/csv');
          expect(request.headers['accept'], 'application/json');
          expect(request.form, hasLength(1));
          expect(request.form.single.name, 'file');
          expect(request.form.single.filename, 'names.csv');
          expect(request.form.single.text, input);
          expect(result.data, hasLength(2));
          expect(result.data[0].gender, 'Unisex');
          expect(result.data[0].age, 34);
          expect(result.data[0].ethnicity, isNull);
          expect(result.data[0].raw['team'], 'blue');
          expect(result.data[1].firstName, 'Sam');
          expect(result.data[1].error, 'failed');
          expect(result.summary.totalRows, 2);
          expect(result.summary.processedRows, 1);
          expect(result.summary.remainingRequests, 298);
        },
      );
    });

    test('processCsvAsText returns the CSV text', () async {
      const output = 'firstName,lastName,gender\nAlex,Valen,Unisex\n';
      await withApi(
        (_, __) =>
            const Reply(text: output, headers: {'content-type': 'text/csv'}),
        (gvr, api) async {
          final text = await gvr.processCsvAsText(csv(input));
          expect(text, output);
          final request = api.requests.single;
          expect(request.path, '/v1/voice-gender-recognition/api/csv');
          expect(request.headers['accept'], 'text/csv, application/json');
          final parts = request.form;
          expect(parts.map((p) => p.name), ['file', 'responseFormat']);
          expect(parts[0].filename, 'names.csv');
          expect(parts[1].filename, isNull);
          expect(parts[1].text, 'csv');
        },
      );
    });

    test('validateCsv returns the row count and headers', () async {
      await withApi(
        (_, __) => const Reply(json: {
          'success': true,
          'csvInfo': {
            'rowCount': 1,
            'headers': ['firstName', 'lastName'],
            'sampleData': [
              {'firstName': 'Alex', 'lastName': 'Valen'},
            ],
          },
          'userInfo': {'remainingRequests': 300, 'canProcess': true},
        }),
        (gvr, api) async {
          final result = await gvr.validateCsv(csv(input));
          expect(result.csvInfo.rowCount, 1);
          expect(result.csvInfo.headers, ['firstName', 'lastName']);
          expect(result.csvInfo.sampleData.single['firstName'], 'Alex');
          expect(result.userInfo.remainingRequests, 300);
          expect(result.userInfo.canProcess, isTrue);
        },
      );
    });

    test('processCsv does not retry unless asked', () async {
      await withApi(
        (_, __) => const Reply(
          status: 503,
          json: {'error': 'busy'},
          headers: {'retry-after': '0'},
        ),
        (gvr, api) async {
          await expectLater(
            gvr.processCsv(csv(input)),
            throwsA(isA<InternalServerException>()),
          );
          expect(api.requests, hasLength(1));
          await expectLater(
            gvr.processCsvAsText(csv(input)),
            throwsA(isA<InternalServerException>()),
          );
          expect(api.requests, hasLength(2));
          await expectLater(
            gvr.processCsv(
              csv(input),
              options: const RequestOptions(maxRetries: 2),
            ),
            throwsA(isA<InternalServerException>()),
          );
          expect(api.requests, hasLength(5));
        },
      );
    });
  });

  group('errors', () {
    test('HTTP errors become typed exceptions with the API details', () async {
      final cases = <(int, Object, TypeMatcher<ApiException>, String)>[
        (
          401,
          {'error': 'API key is required'},
          isA<AuthenticationException>(),
          'API key is required'
        ),
        (
          404,
          {'error': 'Invalid API key'},
          isA<AuthenticationException>(),
          'Invalid API key'
        ),
        (
          404,
          {'error': 'Route not found'},
          isA<NotFoundException>(),
          'Route not found'
        ),
        (
          400,
          quota,
          isA<QuotaExceededException>(),
          'You have used all of your requests.'
        ),
        (
          400,
          {'error': 'Insufficient remaining requests'},
          isA<QuotaExceededException>(),
          'Insufficient remaining requests'
        ),
        (
          402,
          <String, dynamic>{},
          isA<QuotaExceededException>(),
          'Request failed with HTTP 402'
        ),
        (
          400,
          {'error': 'First name is required'},
          isA<BadRequestException>(),
          'First name is required'
        ),
        (
          403,
          {'message': 'Forbidden by the proxy'},
          isA<BadRequestException>(),
          'Forbidden by the proxy'
        ),
        (
          415,
          'Unsupported',
          isA<BadRequestException>(),
          'Request failed with HTTP 415: Unsupported'
        ),
        (
          429,
          {'error': 'Too many requests from this IP', 'status': 429},
          isA<RateLimitException>(),
          'Too many requests from this IP'
        ),
        (
          500,
          {'error': 'Internal server error'},
          isA<InternalServerException>(),
          'Internal server error'
        ),
        (
          502,
          '<html><body>Bad gateway</body></html>',
          isA<InternalServerException>(),
          'Request failed with HTTP 502'
        ),
      ];
      for (final (status, body, matcher, message) in cases) {
        final reply = body is String
            ? Reply(status: status, text: body)
            : Reply(status: status, json: body);
        await withApi((_, __) => reply, (gvr, api) async {
          Object? caught;
          try {
            await gvr.genderByName(firstName: 'Alex', lastName: 'Valen');
          } catch (error) {
            caught = error;
          }
          expect(caught, matcher, reason: 'HTTP $status');
          expect(caught, isA<GenderRecognitionException>());
          final error = caught as ApiException;
          expect(error.status, status);
          expect(error.message, message);
          expect(error.body, body);
          expect(error.toString(), contains('(HTTP $status): $message'));
        }, maxRetries: 0);
      }
    });

    test('carry the code, details and headers the API sends', () async {
      await withApi((_, __) => const Reply(status: 400, json: quota),
          (gvr, api) async {
        try {
          await gvr.voiceAge(wav());
          fail('no exception');
        } on QuotaExceededException catch (error) {
          expect(error.code, 'RATE_LIMIT_EXCEEDED');
          expect(error.detailedMessage, 'Required: 5, available: 0.');
          expect(error.details,
              {'limit': 300, 'used': 300, 'reset_date': '2027-01-01'});
          expect(error.suggestedAction, 'Upgrade your plan.');
          expect(
              error.headers!['content-type'], startsWith('application/json'));
        }
      });
    });

    test('a success that is not JSON is an ApiException; an empty one is {}',
        () async {
      await withApi(
        (_, count) => Reply(text: count == 1 ? 'not json' : ''),
        (gvr, api) async {
          await expectLater(
            gvr.genderByName(firstName: 'Alex'),
            throwsA(isA<ApiException>()
                .having((e) => e.status, 'status', 200)
                .having((e) => e.body, 'body', 'not json')
                .having((e) => e.message, 'message', contains('not JSON'))),
          );
          final empty = await gvr.genderByName(firstName: 'Alex');
          expect(empty.raw, isEmpty);
          expect(empty.success, isFalse);
          expect(empty.gender, isNull);
        },
      );
    });

    test('redirects are not followed', () async {
      await withApi(
        (_, __) => const Reply(
          status: 308,
          text: '',
          headers: {'location': 'https://elsewhere.example/v1'},
        ),
        (gvr, api) async {
          await expectLater(
            gvr.genderByName(firstName: 'Alex'),
            throwsA(isA<ApiException>()
                .having((e) => e.status, 'status', 308)
                .having(
                  (e) => e.message,
                  'message',
                  'The API redirected to https://elsewhere.example/v1. '
                      'Check baseUrl.',
                )),
          );
          expect(api.requests, hasLength(1));
        },
      );
    });
  });

  group('account', () {
    test('is a GET with the key and no body', () async {
      await withApi(
        (_, __) =>
            const Reply(json: {'success': true, 'remainingRequests': 135}),
        (gvr, api) async {
          final result = await gvr.account();
          expect(result.success, isTrue);
          expect(result.remainingRequests, 135);

          final request = api.requests.single;
          expect(request.method, 'GET');
          expect(request.path, '/v1/account');
          expect(request.headers['apikey'], key);
          expect(
            request.headers['user-agent'],
            'genderrecognition-dart/$version',
          );
          expect(request.body, isEmpty);
          expect(request.headers, isNot(contains('content-type')));
        },
        headers: {'content-type': 'text/plain'},
      );
    });

    test('a bad key is an AuthenticationException', () async {
      await withApi(
        (_, __) => const Reply(
          status: 401,
          json: {'error': 'Invalid API key', 'code': 'INVALID_API_KEY'},
        ),
        (gvr, api) async {
          await expectLater(
            gvr.account(),
            throwsA(isA<AuthenticationException>()
                .having((e) => e.status, 'status', 401)
                .having((e) => e.code, 'code', 'INVALID_API_KEY')
                .having((e) => e.message, 'message', 'Invalid API key')),
          );
          expect(api.requests, hasLength(1));
        },
      );
    });
  });

  group('retries and timeouts', () {
    test('retries 503 and 429, honouring Retry-After, then succeeds', () async {
      await withApi(
        (_, count) => count < 3
            ? Reply(
                status: count == 1 ? 503 : 429,
                json: const {'error': 'busy'},
                headers: const {'retry-after': '0'},
              )
            : const Reply(json: nameOk),
        (gvr, api) async {
          final result =
              await gvr.genderByName(firstName: 'Alex', lastName: 'Valen');
          expect(result.raw, nameOk);
          expect(api.requests, hasLength(3));
        },
      );
    });

    test('waits as long as Retry-After says', () async {
      await withApi(
        (_, count) => count == 1
            ? const Reply(status: 429, headers: {'retry-after': '1'})
            : const Reply(json: nameOk),
        (gvr, api) async {
          final watch = Stopwatch()..start();
          await gvr.genderByName(firstName: 'Alex');
          expect(watch.elapsedMilliseconds, greaterThanOrEqualTo(950));
          expect(watch.elapsedMilliseconds, lessThan(5000));
          expect(api.requests, hasLength(2));
        },
      );
    });

    test('no retry for a 400, and maxRetries 0 turns retries off', () async {
      await withApi(
        (_, __) =>
            const Reply(status: 400, json: {'error': 'Last name is required'}),
        (gvr, api) async {
          await expectLater(
            gvr.genderByName(firstName: 'Alex'),
            throwsA(isA<BadRequestException>()),
          );
          expect(api.requests, hasLength(1));
        },
      );
      await withApi(
        (_, __) => const Reply(
          status: 503,
          json: {'error': 'busy'},
          headers: {'retry-after': '0'},
        ),
        (gvr, api) async {
          await expectLater(
            gvr.genderByName(
              firstName: 'Alex',
              options: const RequestOptions(maxRetries: 0),
            ),
            throwsA(isA<InternalServerException>()),
          );
          expect(api.requests, hasLength(1));
          await expectLater(
            gvr.genderByName(
              firstName: 'Alex',
              options: const RequestOptions(maxRetries: 1),
            ),
            throwsA(isA<InternalServerException>()),
          );
          expect(api.requests, hasLength(3));
        },
      );
    });

    test('every retried status is retried, others are not', () async {
      for (final status in [408, 429, 500, 502, 503, 504]) {
        await withApi(
          (_, __) => Reply(status: status, headers: const {'retry-after': '0'}),
          (gvr, api) async {
            await expectLater(
              gvr.genderByName(firstName: 'Alex'),
              throwsA(isA<ApiException>()),
            );
            expect(api.requests, hasLength(2), reason: 'HTTP $status');
          },
          maxRetries: 1,
        );
      }
      for (final status in [400, 401, 402, 403, 404, 501]) {
        await withApi(
          (_, __) => Reply(status: status, headers: const {'retry-after': '0'}),
          (gvr, api) async {
            await expectLater(
              gvr.genderByName(firstName: 'Alex'),
              throwsA(isA<ApiException>()),
            );
            expect(api.requests, hasLength(1), reason: 'HTTP $status');
          },
          maxRetries: 1,
        );
      }
    });

    test('a failed connection is retried, then succeeds', () async {
      var calls = 0;
      final client = MockClient((request) async {
        calls += 1;
        if (calls == 1) throw http.ClientException('Connection reset');
        return http.Response(jsonEncode(nameOk), 200);
      });
      final gvr = GenderRecognition(apiKey: key, client: client);
      final result = await gvr.genderByName(firstName: 'Alex');
      expect(result.gender, 'Unisex');
      expect(calls, 2);
    });

    test('a refused connection becomes ApiConnectionException', () async {
      final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final port = socket.port;
      await socket.close();
      final gvr = GenderRecognition(
        apiKey: key,
        baseUrl: 'http://127.0.0.1:$port',
        maxRetries: 1,
      );
      addTearDown(gvr.close);
      await expectLater(
        gvr.genderByName(firstName: 'Alex'),
        throwsA(isA<ApiConnectionException>()
            .having((e) => e, 'type', isNot(isA<ApiTimeoutException>()))
            .having((e) => e.message, 'message',
                startsWith('Could not reach http://127.0.0.1:$port: '))
            .having((e) => e.cause, 'cause', isA<http.ClientException>())),
      );
    });

    test('a connection error is tried once more per retry', () async {
      var calls = 0;
      final client = MockClient((request) async {
        calls += 1;
        throw http.ClientException('Connection reset');
      });
      final gvr = GenderRecognition(apiKey: key, client: client);
      await expectLater(
        gvr.genderByName(
          firstName: 'Alex',
          options: const RequestOptions(maxRetries: 1),
        ),
        throwsA(isA<ApiConnectionException>()),
      );
      expect(calls, 2);
    });

    test('a slow answer times out without a retry', () async {
      await withApi(
        (_, __) => const Reply(
          json: nameOk,
          delay: Duration(milliseconds: 1500),
        ),
        (gvr, api) async {
          final watch = Stopwatch()..start();
          await expectLater(
            gvr.genderByName(
              firstName: 'Alex',
              options:
                  const RequestOptions(timeout: Duration(milliseconds: 150)),
            ),
            throwsA(isA<ApiTimeoutException>()
                .having((e) => e, 'type', isA<ApiConnectionException>())
                .having(
                    (e) => e.message, 'message', 'No response within 150 ms.')),
          );
          expect(watch.elapsedMilliseconds, lessThan(1200));
          await Future<void>.delayed(const Duration(milliseconds: 300));
          expect(api.requests, hasLength(1));
        },
      );
    });

    test('the client timeout applies when a call sets none', () async {
      await withApi(
        (_, __) => const Reply(
          json: nameOk,
          delay: Duration(milliseconds: 1500),
        ),
        (gvr, api) async {
          await expectLater(
            gvr.voiceAge(wav()),
            throwsA(isA<ApiTimeoutException>()),
          );
          expect(api.requests, hasLength(1));
        },
        timeout: const Duration(milliseconds: 150),
      );
    });

    test('abortTrigger cancels the request', () async {
      await withApi(
        (_, __) => const Reply(
          json: nameOk,
          delay: Duration(milliseconds: 1500),
        ),
        (gvr, api) async {
          final watch = Stopwatch()..start();
          await expectLater(
            gvr.genderByName(
              firstName: 'Alex',
              options: RequestOptions(
                abortTrigger: Future<void>.delayed(
                  const Duration(milliseconds: 100),
                ),
              ),
            ),
            throwsA(isA<http.RequestAbortedException>()),
          );
          expect(watch.elapsedMilliseconds, lessThan(1200));
        },
      );
    });

    test('abortTrigger cancels the wait before a retry', () async {
      await withApi(
        (_, __) => const Reply(status: 503, headers: {'retry-after': '30'}),
        (gvr, api) async {
          final watch = Stopwatch()..start();
          await expectLater(
            gvr.genderByName(
              firstName: 'Alex',
              options: RequestOptions(
                abortTrigger: Future<void>.delayed(
                  const Duration(milliseconds: 200),
                ),
              ),
            ),
            throwsA(isA<http.RequestAbortedException>()),
          );
          expect(watch.elapsedMilliseconds, lessThan(5000));
          expect(api.requests, hasLength(1));
        },
      );
    });

    test('Retry-After is read as seconds or a date, up to 60 seconds', () {
      expect(retryDelay({'retry-after': '2'}, 0), const Duration(seconds: 2));
      expect(retryDelay({'retry-after': '0.5'}, 0),
          const Duration(milliseconds: 500));
      expect(retryDelay({'retry-after': '0'}, 3), Duration.zero);
      expect(
          retryDelay({'retry-after': '3600'}, 0), const Duration(seconds: 60));
      final now = DateTime.utc(2015, 10, 21, 7, 27, 50);
      expect(
        retryDelay(
          {'retry-after': 'Wed, 21 Oct 2015 07:28:00 GMT'},
          0,
          now: now,
        ),
        const Duration(seconds: 10),
      );
      // A date in the past, a negative number and nonsense fall back to
      // backoff.
      for (final value in [
        'Wed, 21 Oct 2015 07:00:00 GMT',
        '-5',
        'soon',
        '',
      ]) {
        final delay = retryDelay({'retry-after': value}, 0, now: now);
        expect(delay.inMilliseconds, inInclusiveRange(375, 625), reason: value);
      }
      expect(retryDelay({}, 1).inMilliseconds, inInclusiveRange(750, 1250));
    });

    test('backoff doubles from half a second up to eight seconds', () {
      const bases = [500, 1000, 2000, 4000, 8000, 8000, 8000];
      for (var attempt = 0; attempt < bases.length; attempt += 1) {
        for (var i = 0; i < 50; i += 1) {
          expect(
            backoff(attempt).inMicroseconds / 1000,
            inInclusiveRange(bases[attempt] * 0.75, bases[attempt] * 1.25),
          );
        }
      }
    });
  });

  group('headers and address', () {
    test('extra headers are sent but never replace the key', () async {
      final api = await MockApi.start();
      addTearDown(api.close);
      final gvr = GenderRecognition(
        apiKey: key,
        baseUrl: '${api.baseUrl}//',
        headers: {
          'X-Trace': 'abc',
          'APIKEY': 'other',
          'user-agent': 'my-app/1.0',
          'content-type': 'text/plain',
        },
      );
      addTearDown(gvr.close);
      await gvr.genderByName(firstName: 'Alex');
      await gvr.voiceAge(wav());
      final request = api.requests.first;
      expect(request.path, '/v1/voice-gender-recognition/api/name');
      expect(request.headers['x-trace'], 'abc');
      expect(request.headers['apikey'], key);
      expect(request.headers['user-agent'], 'my-app/1.0');
      expect(request.headers['content-type'], 'application/json');
      expect(api.requests[1].headers['content-type'],
          startsWith('multipart/form-data; boundary='));
    });

    test('the default address is the public API', () async {
      late http.BaseRequest seen;
      final client = MockClient.streaming((request, body) async {
        seen = request;
        final bytes = await body.toBytes();
        final part =
            parseMultipart(request.headers['content-type']!, bytes).single;
        expect(part.name, 'file');
        expect(part.filename, 'audio.wav');
        expect(part.contentType, 'audio/wav');
        expect(part.bytes, wavBytes());
        return http.StreamedResponse(
          Stream.value(utf8.encode('{"success":true,"prediction":"real"}')),
          200,
        );
      });
      final gvr = GenderRecognition(apiKey: key, client: client);
      final result = await gvr.deepfakeVoiceDetection(wav());
      expect(result.prediction, 'real');
      expect(defaultBaseUrl, 'https://api.genderrecognition.com');
      expect(
        seen.url.toString(),
        'https://api.genderrecognition.com/v1/deep-voice-fake/api',
      );
      expect(seen.method, 'POST');
      expect(seen.headers['apiKey'], key);
      expect(seen.followRedirects, isFalse);
    });
  });

  group('results', () {
    test('ignore unknown fields and fields of another type', () {
      final voice = VoiceAgeResult.fromJson({
        'success': true,
        'estimated_age_years': 31.4,
        'confidence': '90',
        'probabilities': {'male': 10, 'female': 85.5, 'child': 4.5, 'x': 'y'},
        'future': [1, 2, 3],
      });
      expect(voice.estimatedAgeYears, 31.4);
      expect(voice.confidence, isNull);
      expect(voice.probabilities, {'male': 10, 'female': 85.5, 'child': 4.5});
      expect(voice.raw['future'], [1, 2, 3]);
      expect(() => voice.raw['a'] = 1, throwsUnsupportedError);

      final quality = AudioQualityResult.fromJson({
        'success': true,
        'quality_score': null,
        'quality_label': null,
        'mos_score': 3.2,
        'speech': {'detected': false, 'duration': 0, 'ratio': null},
        'noise': 'unexpected',
        'volume': {'too_quiet': true, 'rms_dbfs': -41.5},
        'clipping': {'detected': false, 'ratio': 0},
        'audio': {'duration': 2.5, 'sample_rate': 16000, 'channels': 1},
      });
      expect(quality.qualityScore, isNull);
      expect(quality.mosScore, 3.2);
      expect(quality.speech.detected, isFalse);
      expect(quality.speech.ratio, isNull);
      expect(quality.noise.level, isNull);
      expect(quality.volume.tooQuiet, isTrue);
      expect(quality.volume.rmsDbfs, -41.5);
      expect(quality.clipping.detected, isFalse);
      expect(quality.audio.channels, 1);

      final images = GenderByImageResult.fromJson({
        'success': true,
        'detections': [
          {'category': 'face', 'gender': 'female', 'probability': 98, 'b': 1},
          'not an object',
        ],
      });
      expect(images.detections, hasLength(1));
      expect(images.detections.single.category, 'face');
      expect(images.detections.single.gender, 'female');
      expect(images.detections.single.probability, 98);
      expect(images.detections.single.raw['b'], 1);

      final ages = AgeByImageResult.fromJson({
        'detections': [
          {'age': 27, 'probability': 91.5},
        ],
      });
      expect(ages.success, isFalse);
      expect(ages.detections.single.age, 27);

      final emotion = SpeechEmotionResult.fromJson({
        'success': true,
        'predicted_emotion': 'happy',
        'confidence': 77,
        'expressions': {'happy': 77, 'sad': 3},
        'message': 'note',
      });
      expect(emotion.predictedEmotion, 'happy');
      expect(emotion.expressions['sad'], 3);
      expect(emotion.message, 'note');

      final fake = DeepfakeVoiceResult.fromJson({
        'prediction': 'fake',
        'probabilities': {'real': 12, 'fake': 88},
      });
      expect(fake.prediction, 'fake');
      expect(fake.confidence, isNull);
      expect(fake.probabilities['fake'], 88);

      expect(CsvValidationResult.fromJson({}).csvInfo.headers, isEmpty);
      expect(CsvProcessResult.fromJson({'data': 'x'}).data, isEmpty);
    });
  });
}

class _ClosingClient extends http.BaseClient {
  _ClosingClient(this.onClose);
  final void Function() onClose;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) =>
      throw UnimplementedError();

  @override
  void close() => onClose();
}

/// Lets queued asynchronous work run.
Future<void> pumpEventQueue() =>
    Future<void>.delayed(const Duration(milliseconds: 50));
