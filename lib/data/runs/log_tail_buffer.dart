/// Bounded tail buffer for CI logs (T09). Keeps only the last [maxBytes]
/// bytes (approximated in UTF-16 code units of the decoded text), trimming
/// at a line boundary when possible so the tail starts mid-log cleanly.
class LogTailBuffer {
  final int maxBytes;
  String _text = '';
  int _totalSeen = 0;

  LogTailBuffer({required this.maxBytes});

  int get totalBytesSeen => _totalSeen;
  bool get truncated => _totalSeen > _text.length;
  String get text => _text;

  void add(String chunk) {
    if (chunk.isEmpty) return;
    _totalSeen += chunk.length;
    _text += chunk;
    if (_text.length > maxBytes) {
      var cut = _text.length - maxBytes;
      // Prefer trimming at the first newline at/after the cut point so the
      // visible tail begins at a line start.
      final newline = _text.indexOf('\n', cut);
      if (newline >= 0 && newline < _text.length - 1) {
        cut = newline + 1;
      }
      _text = _text.substring(cut);
    }
  }

  void addAll(Iterable<String> chunks) {
    for (final chunk in chunks) {
      add(chunk);
    }
  }
}
