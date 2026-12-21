import 'dart:convert';

/// Accumulates committed words and the current live hypothesis from TinyASR.
final class TinyAsrEvents {
  String _committed = '';
  List<dynamic> _partial = [];

  /// The complete text visible to the caller, including uncommitted words.
  String get text => _append(_committed, _partial).trim();

  /// Applies the events returned by a native session push or finish.
  void add(String json) {
    for (final event in jsonDecode(json) as List<dynamic>) {
      switch (event['type']) {
        case 'commit':
          _committed = _append(_committed, event['words'] as List<dynamic>);
          _partial = [];
        case 'replace':
          _committed = _append('', event['words'] as List<dynamic>);
          _partial = [];
        case 'partial':
          _partial = [...event['open'] as List, ...event['tail'] as List];
      }
    }
  }

  static String _append(String prefix, List<dynamic> words) {
    final buffer = StringBuffer(prefix);
    for (final word in words) {
      if (buffer.isNotEmpty && word['join'] != true) buffer.write(' ');
      buffer.write(word['text'] as String);
    }
    return buffer.toString();
  }
}
