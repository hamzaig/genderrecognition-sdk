import 'package:genderrecognition/genderrecognition.dart';

// Run by the tests in a process of its own, to check that the client reads
// the key from the environment.
void main() {
  try {
    GenderRecognition().close();
    print('ok');
  } on GenderRecognitionException catch (error) {
    print('missing: ${error.message}');
  }
}
