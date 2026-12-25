// Run this on a server or on your own computer, never inside an app you ship:
//
//   GENDERRECOGNITION_API_KEY=your_api_key dart run example/genderrecognition_example.dart
import 'package:genderrecognition/genderrecognition.dart';

Future<void> main() async {
  final gvr = GenderRecognition(); // reads GENDERRECOGNITION_API_KEY
  try {
    final result = await gvr.genderByName(
      firstName: 'Alex',
      lastName: 'Morgan',
    );
    print('${result.gender} ${result.confidence} '
        '(${result.remainingRequests} credits left)');
  } on QuotaExceededException catch (error) {
    print('Out of credits: ${error.message}');
  } on GenderRecognitionException catch (error) {
    print(error);
  } finally {
    gvr.close();
  }
}
