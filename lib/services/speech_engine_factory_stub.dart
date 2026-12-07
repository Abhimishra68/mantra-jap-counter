import 'package:speech_to_text/speech_to_text.dart';

import 'speech_engine.dart';

SpeechEngine createPlatformSpeechEngine([SpeechToText? speech]) {
  return DefaultSpeechEngine(speech);
}
