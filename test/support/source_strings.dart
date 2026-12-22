import 'dart:io';

/// One string literal of the source, with adjacent literals joined.
class SourceString {
  SourceString(
    this.file,
    this.line,
    this.text,
    this.call,
    this.before, {
    this.matched = false,
  });
  final String file;
  final int line;

  /// The text, with every interpolation written as `{}`.
  final String text;

  /// The innermost call or constructor around it, or the empty string.
  final String call;

  /// The code of the same argument, up to the literal.
  final String before;

  /// A value a `switch` compares with, not a text.
  final bool matched;

  bool get interpolated => text.contains('{}');
  @override
  String toString() => '$file:$line [$call] $text';
}

/// Reads the string literals of a Dart file. Not a parser: it knows comments,
/// strings, interpolation and brackets, which is all the language check needs.
List<SourceString> readStrings(File file) =>
    _Reader(file.path.replaceAll(r'\', '/'), file.readAsStringSync()).read();

class _Reader {
  _Reader(this.path, this.source);
  final String path, source;
  final found = <SourceString>[];
  var at = 0;

  List<SourceString> read() {
    code(null);
    return found;
  }

  int line(int offset) =>
      '\n'.allMatches(source.substring(0, offset)).length + 1;

  void space() {
    while (at < source.length) {
      if (source[at].trim().isEmpty) {
        at++;
      } else if (source.startsWith('//', at)) {
        final end = source.indexOf('\n', at);
        at = end < 0 ? source.length : end;
      } else if (source.startsWith('/*', at)) {
        final end = source.indexOf('*/', at);
        at = end < 0 ? source.length : end + 2;
      } else {
        return;
      }
    }
  }

  bool get quote {
    if (at >= source.length) return false;
    if (source[at] == "'" || source[at] == '"') return true;
    return source[at] == 'r' &&
        at + 1 < source.length &&
        (source[at + 1] == "'" || source[at + 1] == '"') &&
        (at == 0 || !RegExp(r'[\w$]').hasMatch(source[at - 1]));
  }

  /// Reads code up to [close] (or the end). Returns with [at] after it.
  void code(String? close, [String call = '']) {
    final before = StringBuffer();
    while (at < source.length) {
      final from = at;
      space();
      if (at > from) before.write(' ');
      if (at >= source.length) return;
      final char = source[at];
      if (quote) {
        final start = at;
        final text = StringBuffer();
        while (true) {
          text.write(literal());
          final end = at;
          space();
          if (!quote) {
            at = end;
            break;
          }
        }
        final end = at;
        space();
        final matched = source.startsWith('=>', at);
        at = end;
        found.add(
          SourceString(
            path,
            line(start),
            text.toString(),
            call,
            before.toString().trim(),
            matched: matched,
          ),
        );
        before.write('""');
        continue;
      }
      if (char == close) {
        at++;
        return;
      }
      if (char == '(' || char == '[' || char == '{') {
        final name =
            RegExp(r'([\w.$]+)(?:<[^()]*>)?$')
                .firstMatch(before.toString().trimRight())?[1] ??
            '';
        at++;
        code(
          char == '('
              ? ')'
              : char == '['
              ? ']'
              : '}',
          char == '(' && name.isNotEmpty ? name : call,
        );
        before.write(
          char == '('
              ? '()'
              : char == '['
              ? '[]'
              : '{}',
        );
        continue;
      }
      if (char == ',' || char == ';') {
        before.clear();
      } else {
        before.write(char);
      }
      at++;
    }
  }

  String literal() {
    final raw = source[at] == 'r';
    if (raw) at++;
    final one = source[at];
    final mark = source.startsWith(one * 3, at) ? one * 3 : one;
    at += mark.length;
    final text = StringBuffer();
    while (!source.startsWith(mark, at)) {
      final char = source[at];
      if (!raw && char == r'\') {
        final next = source[at + 1];
        text.write(next == 'n' ? '\n' : next);
        at += 2;
      } else if (!raw && char == r'$') {
        text.write('{}');
        at++;
        if (source[at] == '{') {
          at++;
          code('}', 'interpolation');
        } else {
          while (RegExp(r'\w').hasMatch(source[at])) {
            at++;
          }
        }
      } else {
        text.write(char);
        at++;
      }
    }
    at += mark.length;
    return text.toString();
  }
}
