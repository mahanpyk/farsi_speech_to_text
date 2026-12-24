import 'package:farsi_speech_to_text/src/tinyasr_events.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('replaces interim words and appends committed sentences', () {
    final transcript = TinyAsrEvents();
    transcript.add('''[{"type":"partial","open":[{"text":"سلام"}],
      "tail":[{"text":"دنیا"}]}]''');
    expect(transcript.text, 'سلام دنیا');

    transcript.add('[]');
    expect(transcript.text, 'سلام دنیا');
    transcript.add('''[{"type":"partial","open":[{"text":"سلام"}],
      "tail":[{"text":"دوست"}]}]''');
    expect(transcript.text, 'سلام دوست');
    transcript.add('''[{"type":"commit","words":[{"text":"سلام"},
      {"text":"دوست"},{"text":"!","join":true}]},
      {"type":"partial","open":[{"text":"خوبی"}],"tail":[]}]''');
    expect(transcript.text, 'سلام دوست! خوبی');
    transcript.add('''[{"type":"commit","words":[{"text":"خوبی؟"}]}]''');
    expect(transcript.text, 'سلام دوست! خوبی؟');
  });

  test('honors replacement events and leaves text on language events', () {
    final transcript = TinyAsrEvents();
    transcript.add('[{"type":"commit","words":[{"text":"سلام"}]}]');
    transcript.add('[{"type":"language","lang":"fa"}]');
    expect(transcript.text, 'سلام');
    transcript.add('[{"type":"replace","words":[{"text":"سلام!"}]}]');
    expect(transcript.text, 'سلام!');
  });
}
