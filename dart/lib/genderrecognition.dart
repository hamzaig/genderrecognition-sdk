/// The official Dart client for the GenderRecognition.com API.
///
/// ```dart
/// import 'package:genderrecognition/genderrecognition.dart';
///
/// final gvr = GenderRecognition(); // reads GENDERRECOGNITION_API_KEY
/// final result = await gvr.genderByName(firstName: 'Alex', lastName: 'Morgan');
/// print('${result.gender} ${result.confidence}');
/// gvr.close();
/// ```
///
/// Results are model estimates, not facts about a person.
library;

export 'src/client.dart'
    show GenderRecognition, VoiceModel, apiKeyEnv, defaultBaseUrl;
export 'src/core.dart' show RequestOptions;
export 'src/errors.dart';
export 'src/files.dart' show FileInput;
export 'src/types.dart';
export 'src/version.dart';
